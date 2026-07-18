`timescale 1ns / 1ps

module top_async #(
  parameter int           FS           = 360,
  parameter int           REFRACT_SAMP = 72,
  parameter int           RR_INIT      = 360,
  parameter int           WARMUP_SAMP  = 756,
  parameter int           WIN_SIZE     = 54,
  parameter signed [15:0] SQ_THRESH    = 16'sd100,
  parameter int           T_BRADY      = 360,
  parameter int           T_TACHY      = 216
)(
  // -- Clocks ---------------------------------------------------------------
  input  logic        i_fast_clk,      // 50 MHz FCLK_CLK0 from PS7
  input  logic        i_slow_clk,      // 1 MHz from clk_div_50
  input  logic        i_arst_n,        // active-low global reset

  // -- AXI4-Lite slave interface --------------------------------------------
  input  logic [5:0]  i_awaddr,
  input  logic        i_awvalid,
  output logic        o_awready,

  input  logic [31:0] i_wdata,
  input  logic        i_wvalid,
  output logic        o_wready,

  output logic [1:0]  o_bresp,
  output logic        o_bvalid,
  input  logic        i_bready,

  input  logic [5:0]  i_araddr,
  input  logic        i_arvalid,
  output logic        o_arready,

  output logic [31:0] o_rdata,
  output logic [1:0]  o_rresp,
  output logic        o_rvalid,
  input  logic        i_rready,

  // -- Checkpoint NVM handshake (to external SPI master) --------------------
  output logic        o_nvm_cs_n,
  output logic        o_nvm_is_8bit,
  output logic        o_nvm_req,
  input  logic        i_nvm_ready,
  output logic [15:0] o_nvm_data,
  input  logic        i_nvm_rvalid,
  input  logic [15:0] i_nvm_rdata,

  // -- Status ---------------------------------------------------------------
  output logic        o_restore_done,
  output logic        o_crc_ok,
  output logic        o_checkpoint_busy,

  // -- Voltage monitor (XADC alarm, fast domain) ----------------------------
  input  logic        i_v_low,

  // -- Display subsystem ports ----------------------------------------------
  output logic [7:0]  o_disp_cmd_data,   // ST7789 init command byte (DC=0)
  output logic        o_disp_cmd_valid,  // one-cycle strobe
  input  logic        i_disp_cmd_busy,   // from spi_cmd_mux
  output logic        o_disp_enable,     // ? spi_framebuffer_reader.i_enable
  output logic        o_disp_rst_n       // ? ST7789 RES pin (active-low)
);

  // ?? Reset generation ??????????????????????????????????????????????????????
  logic fast_rst;
  assign fast_rst = ~i_arst_n;

  logic slow_sync1, slow_sync2;
  always_ff @(posedge i_slow_clk or negedge i_arst_n) begin
    if (!i_arst_n) begin
      slow_sync1 <= 1'b0; slow_sync2 <= 1'b0;
    end else begin
      slow_sync1 <= 1'b1; slow_sync2 <= slow_sync1;
    end
  end
  logic slow_rst;
  assign slow_rst = ~slow_sync2;

  // ?? Internal wires ????????????????????????????????????????????????????????
  logic [15:0] axi_sample_data;
  logic        axi_sample_we;
  logic        axi_pipe_rst;

  logic [15:0] fifo_rdata;
  logic        fifo_r_valid;
  logic        fifo_full;
  logic        fifo_empty;

  // Sync axi_pipe_rst (fast) ? slow domain
  logic pipe_rst_s1, pipe_rst_s2;
  always_ff @(posedge i_slow_clk or posedge slow_rst) begin
    if (slow_rst) begin pipe_rst_s1 <= 1'b0; pipe_rst_s2 <= 1'b0; end
    else          begin pipe_rst_s1 <= axi_pipe_rst; pipe_rst_s2 <= pipe_rst_s1; end
  end
  logic ecg_rst;
  assign ecg_rst = slow_rst | pipe_rst_s2;

  // ECG pipeline outputs (slow domain)
  logic [15:0] ecg_bpf_out, ecg_rr_interval;
  logic [15:0] ecg_der_out, ecg_sq_out;
  logic [20:0] ecg_int_out;
  logic        ecg_qrs_det, ecg_class_valid;
  logic [1:0]  ecg_rhythm_class;

  // CDC outputs (fast domain)
  logic [15:0] cdc_bpf_out, cdc_rr_interval;
  logic        cdc_qrs_det, cdc_class_valid;
  logic [1:0]  cdc_rhythm_class;

  // ?? Checkpoint state wires (93 words) ?????????????????????????????????????
  logic [15:0] lpf1_y1_out, lpf2_y1_out, hpf1_y1_out, hpf1_x1_out;
  logic [15:0] hpf2_y1_out, hpf2_x1_out;
  logic [15:0] der_x1_out, der_x2_out, der_x3_out, der_x4_out;
  logic [15:0] int_buffer_out [0:53];
  logic [20:0] int_acc_out;
  logic [22:0] spki_out, npki_out;
  logic [15:0] rr_buf_out [0:7];
  logic [2:0]  rr_ptr_out;
  logic [19:0] rr_sum_out;
  logic [9:0]  warmup_cnt_out;
  logic [6:0]  refract_cnt_out;
  logic [15:0] rr_queue_out [0:7];
  logic [3:0]  fill_cnt_out;

  logic [15:0] lpf1_y1_in, lpf2_y1_in, hpf1_y1_in, hpf1_x1_in;
  logic [15:0] hpf2_y1_in, hpf2_x1_in;
  logic [15:0] der_x1_in, der_x2_in, der_x3_in, der_x4_in;
  logic [15:0] int_buffer_in [0:53];
  logic [20:0] int_acc_in;
  logic [22:0] spki_in, npki_in;
  logic [15:0] rr_buf_in [0:7];
  logic [2:0]  rr_ptr_in;
  logic [19:0] rr_sum_in;
  logic [9:0]  warmup_cnt_in;
  logic [6:0]  refract_cnt_in;
  logic [15:0] rr_queue_in [0:7];
  logic [3:0]  fill_cnt_in;

  logic w_restore_done;
  assign o_restore_done = w_restore_done;

  // Sync i_v_low (fast/async) ? slow clock domain (2-FF CDC)
  logic v_low_s1, v_low_s2;
  always_ff @(posedge i_slow_clk or posedge slow_rst) begin
    if (slow_rst) begin v_low_s1 <= 1'b0; v_low_s2 <= 1'b0; end
    else          begin v_low_s1 <= i_v_low; v_low_s2 <= v_low_s1; end
  end

  // ?? 1. Async FIFO ?????????????????????????????????????????????????????????
  async_fifo #(.WIDTH(16), .DEPTH(8)) u_fifo (
    .w_clk   (i_fast_clk),
    .r_clk   (i_slow_clk),
    .w_rst   (fast_rst),
    .r_rst   (slow_rst),
    .w_data  (axi_sample_data),
    .w_en    (axi_sample_we),
    .r_en    (1'b1),
    .r_data  (fifo_rdata),
    .r_valid (fifo_r_valid),
    .full    (fifo_full),
    .empty   (fifo_empty)
  );

  // ?? 2. ECG Top ????????????????????????????????????????????????????????????
  ecg_top #(
    .FS(FS), .REFRACT_SAMP(REFRACT_SAMP), .RR_INIT(RR_INIT),
    .WARMUP_SAMP(WARMUP_SAMP), .WIN_SIZE(WIN_SIZE),
    .SQ_THRESH(SQ_THRESH), .T_BRADY(T_BRADY), .T_TACHY(T_TACHY)
  ) u_ecg (
    .i_clk         (i_slow_clk),
    .i_rst         (ecg_rst),
    .i_en          (fifo_r_valid),
    .i_restore     (w_restore_done),
    .i_ecg_in      (fifo_rdata),
    .o_bpf_out     (ecg_bpf_out),
    .o_der_out     (ecg_der_out),
    .o_sq_out      (ecg_sq_out),
    .o_int_out     (ecg_int_out),
    .o_qrs_det     (ecg_qrs_det),
    .o_rr_interval (ecg_rr_interval),
    .o_rhythm_class(ecg_rhythm_class),
    .o_class_valid (ecg_class_valid),
    .o_lpf1_y1(lpf1_y1_out), .o_lpf2_y1(lpf2_y1_out),
    .o_hpf1_y1(hpf1_y1_out), .o_hpf1_x1(hpf1_x1_out),
    .o_hpf2_y1(hpf2_y1_out), .o_hpf2_x1(hpf2_x1_out),
    .o_der_x1(der_x1_out), .o_der_x2(der_x2_out),
    .o_der_x3(der_x3_out), .o_der_x4(der_x4_out),
    .o_int_buffer(int_buffer_out), .o_int_acc(int_acc_out),
    .o_spki(spki_out), .o_npki(npki_out),
    .o_rr_buf(rr_buf_out), .o_rr_ptr(rr_ptr_out), .o_rr_sum(rr_sum_out),
    .o_warmup_cnt(warmup_cnt_out), .o_refract_cnt(refract_cnt_out),
    .o_rr_queue(rr_queue_out), .o_fill_cnt(fill_cnt_out),
    .i_lpf1_y1(lpf1_y1_in), .i_lpf2_y1(lpf2_y1_in),
    .i_hpf1_y1(hpf1_y1_in), .i_hpf1_x1(hpf1_x1_in),
    .i_hpf2_y1(hpf2_y1_in), .i_hpf2_x1(hpf2_x1_in),
    .i_der_x1(der_x1_in), .i_der_x2(der_x2_in),
    .i_der_x3(der_x3_in), .i_der_x4(der_x4_in),
    .i_int_buffer(int_buffer_in), .i_int_acc(int_acc_in),
    .i_spki(spki_in), .i_npki(npki_in),
    .i_rr_buf(rr_buf_in), .i_rr_ptr(rr_ptr_in), .i_rr_sum(rr_sum_in),
    .i_warmup_cnt(warmup_cnt_in), .i_refract_cnt(refract_cnt_in),
    .i_rr_queue(rr_queue_in), .i_fill_cnt(fill_cnt_in)
  );

  // ?? 3. CDC Output Synchronizer (slow ? fast) ??????????????????????????????
  ecg_output u_cdc (
    .i_s_clk       (i_slow_clk),
    .i_s_rst       (slow_rst),
    .i_f_clk       (i_fast_clk),
    .i_f_rst       (fast_rst),
    .i_bpf_out     (ecg_bpf_out),
    .i_qrs_detect  (ecg_qrs_det),
    .i_rr_interval (ecg_rr_interval),
    .i_class_valid (ecg_class_valid),
    .i_rhythm_class(ecg_rhythm_class),
    .o_bpf_out     (cdc_bpf_out),
    .o_qrs_detect  (cdc_qrs_det),
    .o_rr_interval (cdc_rr_interval),
    .o_class_valid (cdc_class_valid),
    .o_rhythm_class(cdc_rhythm_class)
  );

  // ?? 4. AXI4-Lite Slave (fast domain) ??????????????????????????????????????
  axi4_lite #(.ADDR_WIDTH(6), .DATA_WIDTH(32)) u_axi (
    .i_f_clk          (i_fast_clk),
    .i_f_rst_n        (i_arst_n),
    .i_awaddr         (i_awaddr),
    .i_awvalid        (i_awvalid),
    .o_awready        (o_awready),
    .i_wdata          (i_wdata),
    .i_wvalid         (i_wvalid),
    .o_wready         (o_wready),
    .o_bresp          (o_bresp),
    .o_bvalid         (o_bvalid),
    .i_bready         (i_bready),
    .i_araddr         (i_araddr),
    .i_arvalid        (i_arvalid),
    .o_arready        (o_arready),
    .o_rdata          (o_rdata),
    .o_rresp          (o_rresp),
    .o_rvalid         (o_rvalid),
    .i_rready         (i_rready),
    .o_sample_data    (axi_sample_data),
    .o_sample_we      (axi_sample_we),
    .o_pipe_rst       (axi_pipe_rst),
    .i_bpf_out        (cdc_bpf_out),
    .i_qrs_det        (cdc_qrs_det),
    .i_rr_interval    (cdc_rr_interval),
    .i_class_valid    (cdc_class_valid),
    .i_rhythm_class   (cdc_rhythm_class),
    .i_fifo_full      (fifo_full),
    .o_disp_cmd_data  (o_disp_cmd_data),
    .o_disp_cmd_valid (o_disp_cmd_valid),
    .i_disp_cmd_busy  (i_disp_cmd_busy),
    .o_disp_enable    (o_disp_enable),
    .o_disp_rst_n     (o_disp_rst_n)     // NEW - ST7789 hardware reset
  );

  // ?? 5. Checkpoint Controller (slow domain) ????????????????????????????????
  checkpoint_ctrl #(.NUM_WORDS(93)) u_ckpt (
    .i_clk            (i_slow_clk),
    .i_rst            (slow_rst),
    .i_v_low          (v_low_s2),
    .i_v_ok           (1'b1),
    .i_lpf1_y1(lpf1_y1_out), .i_lpf2_y1(lpf2_y1_out),
    .i_hpf1_y1(hpf1_y1_out), .i_hpf1_x1(hpf1_x1_out),
    .i_hpf2_y1(hpf2_y1_out), .i_hpf2_x1(hpf2_x1_out),
    .i_der_x1(der_x1_out), .i_der_x2(der_x2_out),
    .i_der_x3(der_x3_out), .i_der_x4(der_x4_out),
    .i_int_buffer(int_buffer_out), .i_int_acc(int_acc_out),
    .i_spki(spki_out), .i_npki(npki_out),
    .i_rr_buf(rr_buf_out), .i_rr_ptr(rr_ptr_out), .i_rr_sum(rr_sum_out),
    .i_warmup_cnt(warmup_cnt_out), .i_refract_cnt(refract_cnt_out),
    .i_rr_queue(rr_queue_out), .i_fill_cnt(fill_cnt_out),
    .o_lpf1_y1(lpf1_y1_in), .o_lpf2_y1(lpf2_y1_in),
    .o_hpf1_y1(hpf1_y1_in), .o_hpf1_x1(hpf1_x1_in),
    .o_hpf2_y1(hpf2_y1_in), .o_hpf2_x1(hpf2_x1_in),
    .o_der_x1(der_x1_in), .o_der_x2(der_x2_in),
    .o_der_x3(der_x3_in), .o_der_x4(der_x4_in),
    .o_int_buffer(int_buffer_in), .o_int_acc(int_acc_in),
    .o_spki(spki_in), .o_npki(npki_in),
    .o_rr_buf(rr_buf_in), .o_rr_ptr(rr_ptr_in), .o_rr_sum(rr_sum_in),
    .o_warmup_cnt(warmup_cnt_in), .o_refract_cnt(refract_cnt_in),
    .o_rr_queue(rr_queue_in), .o_fill_cnt(fill_cnt_in),
    .o_nvm_cs_n       (o_nvm_cs_n),
    .o_nvm_is_8bit    (o_nvm_is_8bit),
    .o_nvm_req        (o_nvm_req),
    .i_nvm_ready      (i_nvm_ready),
    .o_nvm_data       (o_nvm_data),
    .i_nvm_rvalid     (i_nvm_rvalid),
    .i_nvm_rdata      (i_nvm_rdata),
    .o_restore_done   (w_restore_done),
    .o_crc_ok         (o_crc_ok),
    .o_checkpoint_busy(o_checkpoint_busy)
  );

endmodule