module ecg_top #(
  parameter int            FS           = 360,
  parameter int            REFRACT_SAMP = 72,
  parameter int            RR_INIT      = 360,
  parameter int            WARMUP_SAMP  = 756,
  parameter int            WIN_SIZE     = 54,
  parameter signed [15:0]  SQ_THRESH    = 16'sd100,
  parameter int            T_BRADY      = 360,
  parameter int            T_TACHY      = 216
)(
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_en,
  input  logic        i_restore,
  input  logic [15:0] i_ecg_in,

  // State Outputs (Exporting internal math state to be saved)
  output logic [15:0] o_lpf1_y1, o_lpf2_y1,
  output logic [15:0] o_hpf1_y1, o_hpf1_x1,
  output logic [15:0] o_hpf2_y1, o_hpf2_x1,
  output logic [15:0] o_der_x1, o_der_x2, o_der_x3, o_der_x4,
  output logic [15:0] o_int_buffer [0:53],
  output logic [20:0] o_int_acc, // integrate.sv uses 21-bit acc
  output logic [22:0] o_spki, o_npki,
  output logic [15:0] o_rr_buf [0:7],
  output logic [2:0]  o_rr_ptr,
  output logic [19:0] o_rr_sum,
  output logic [9:0]  o_warmup_cnt,
  output logic [6:0]  o_refract_cnt,
  output logic [15:0] o_rr_queue [0:7],
  output logic [3:0]  o_fill_cnt,

  // State Inputs (Receiving restored values from NVM Checkpoint)
  input  logic [15:0] i_lpf1_y1, i_lpf2_y1,
  input  logic [15:0] i_hpf1_y1, i_hpf1_x1,
  input  logic [15:0] i_hpf2_y1, i_hpf2_x1,
  input  logic [15:0] i_der_x1, i_der_x2, i_der_x3, i_der_x4,
  input  logic [15:0] i_int_buffer [0:53],
  input  logic [20:0] i_int_acc,
  input  logic [22:0] i_spki, i_npki,
  input  logic [15:0] i_rr_buf [0:7],
  input  logic [2:0]  i_rr_ptr,
  input  logic [19:0] i_rr_sum,
  input  logic [9:0]  i_warmup_cnt,
  input  logic [6:0]  i_refract_cnt,
  input  logic [15:0] i_rr_queue [0:7],
  input  logic [3:0]  i_fill_cnt,

  output logic [15:0] o_bpf_out,
  output logic [15:0] o_der_out,
  output logic [15:0] o_sq_out,
  output logic [20:0] o_int_out,       // 21-bit
  output logic        o_qrs_det,
  output logic [15:0] o_rr_interval,
  output logic [1:0]  o_rhythm_class,
  output logic        o_class_valid
);

  logic [15:0] w_bpf_out;
  logic [15:0] w_der_out;
  logic [15:0] w_sq_out;
  logic [20:0] w_int_out;

  bpf u_bpf (
    .i_clk    (i_clk),
    .i_rst    (i_rst),
    .i_en     (i_en),
    .i_restore(i_restore),
    .i_lpf1_y1(i_lpf1_y1), .i_lpf2_y1(i_lpf2_y1),
    .i_hpf1_y1(i_hpf1_y1), .i_hpf1_x1(i_hpf1_x1),
    .i_hpf2_y1(i_hpf2_y1), .i_hpf2_x1(i_hpf2_x1),
    .o_lpf1_y1(o_lpf1_y1), .o_lpf2_y1(o_lpf2_y1),
    .o_hpf1_y1(o_hpf1_y1), .o_hpf1_x1(o_hpf1_x1),
    .o_hpf2_y1(o_hpf2_y1), .o_hpf2_x1(o_hpf2_x1),
    .i_bpf_in (i_ecg_in),
    .o_bpf_out(w_bpf_out)
  );

  derivative u_der (
    .i_clk    (i_clk),
    .i_rst    (i_rst),
    .i_en     (i_en),
    .i_restore(i_restore),
    .i_x1     (i_der_x1), .i_x2     (i_der_x2), .i_x3     (i_der_x3), .i_x4     (i_der_x4),
    .o_x1     (o_der_x1), .o_x2     (o_der_x2), .o_x3     (o_der_x3), .o_x4     (o_der_x4),
    .i_der_in (w_bpf_out),
    .o_der_out(w_der_out)
  );

  square #(.THRESH(SQ_THRESH)) u_sq (
    .i_clk   (i_clk),
    .i_rst   (i_rst),
    .i_en    (i_en),
    .i_sq_in (w_der_out),
    .o_sq_out(w_sq_out)
  );

  integrate #(.WIN(WIN_SIZE)) u_int (
    .i_clk    (i_clk),
    .i_rst    (i_rst),
    .i_en     (i_en),
    .i_restore(i_restore),
    .i_buffer (i_int_buffer), .i_acc    (i_int_acc),
    .o_buffer (o_int_buffer), .o_acc    (o_int_acc),
    .i_int_in (w_sq_out),
    .o_int_out(w_int_out)
  );

  qrs_detect #(
    .FS          (FS),
    .REFRACT_SAMP(REFRACT_SAMP),
    .RR_INIT     (RR_INIT),
    .WARMUP_SAMP (WARMUP_SAMP)
  ) u_qrs (
    .i_clk        (i_clk),
    .i_rst        (i_rst),
    .i_en         (i_en),
    .i_restore    (i_restore),
    .i_spki       (i_spki),       .i_npki       (i_npki),
    .i_rr_buf     (i_rr_buf),     .i_rr_ptr     (i_rr_ptr),       .i_rr_sum     (i_rr_sum),
    .i_warmup_cnt (i_warmup_cnt), .i_refract_cnt(i_refract_cnt),
    .o_spki       (o_spki),       .o_npki       (o_npki),
    .o_rr_buf     (o_rr_buf),     .o_rr_ptr     (o_rr_ptr),       .o_rr_sum     (o_rr_sum),
    .o_warmup_cnt (o_warmup_cnt), .o_refract_cnt(o_refract_cnt),
    .i_qrs_in     (w_int_out),
    .o_qrs_det    (o_qrs_det),
    .o_rr_interval(o_rr_interval)
  );

  rr_prescreener #(
    .T_BRADY(T_BRADY),
    .T_TACHY(T_TACHY)
  ) u_pre (
    .i_clk        (i_clk),
    .i_rst        (i_rst),
    .i_restore    (i_restore),
    .i_rr_queue   (i_rr_queue),   .i_fill_cnt   (i_fill_cnt),
    .o_rr_queue   (o_rr_queue),   .o_fill_cnt   (o_fill_cnt),
    .i_rr_valid   (o_qrs_det),
    .i_rr_interval(o_rr_interval),
    .o_state      (o_rhythm_class),
    .o_valid      (o_class_valid)
  );

  assign o_bpf_out = w_bpf_out;
  assign o_der_out = w_der_out;
  assign o_sq_out  = w_sq_out;
  assign o_int_out = w_int_out;

endmodule