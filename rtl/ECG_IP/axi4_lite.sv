`timescale 1ns / 1ps
// =============================================================================
// axi4_lite.sv - ECG IP AXI4-Lite Slave Interface
//
// Register map:
//   0x00  SYS_CTRL    [W]  bit0 = pipe_rst (active-high, stored)
//   0x04  PIPE_STAT   [R]  bit0=qrs_latched, bit1=class_latched, bit2=fifo_full
//                          Clear-on-read: reading clears bits 0 and 1
//   0x08  FIFO_WRITE  [W]  16-bit ECG sample ? async FIFO
//   0x0C  PIPE_RR     [R]  Latched RR interval (samples)
//   0x14  PIPE_RHYTHM [R]  Latched rhythm class [1:0]
//   0x20  PIPE_BPF    [R]  Live BPF output (non-latching)
//   0x28  DISP_CMD    [W]  8-bit ST7789 command byte (DC=0 path). One-cycle
//                          strobe sent to spi_cmd_mux. Ignored if cmd_busy=1.
//   0x2C  DISP_STAT   [R]  bit0 = cmd_busy
//   0x30  DISP_CTRL   [W]  bit0 = display_enable ? spi_framebuffer_reader.i_enable
//   0x34  DISP_RST    [W]  bit0 = disp_rst_n ? ST7789 RES pin (active-low)
//                          Default 0 on reset (display held in reset).
//                          Firmware writes 1 to release reset before init.
// =============================================================================

module axi4_lite #(
   parameter int ADDR_WIDTH = 6,
   parameter int DATA_WIDTH = 32
)(
   input  logic                  i_f_clk,
   input  logic                  i_f_rst_n,

   // AXI4-Lite Write channels
   input  logic [ADDR_WIDTH-1:0] i_awaddr,
   input  logic                  i_awvalid,
   output logic                  o_awready,

   input  logic [DATA_WIDTH-1:0] i_wdata,
   input  logic                  i_wvalid,
   output logic                  o_wready,

   output logic [1:0]            o_bresp,
   output logic                  o_bvalid,
   input  logic                  i_bready,

   // AXI4-Lite Read channels
   input  logic [ADDR_WIDTH-1:0] i_araddr,
   input  logic                  i_arvalid,
   output logic                  o_arready,

   output logic [DATA_WIDTH-1:0] o_rdata,
   output logic [1:0]            o_rresp,
   output logic                  o_rvalid,
   input  logic                  i_rready,

   // ECG pipeline interface (fast clock domain)
   output logic [15:0]           o_sample_data,
   output logic                  o_sample_we,
   output logic                  o_pipe_rst,

   input  logic [15:0]           i_bpf_out,
   input  logic                  i_class_valid,
   input  logic                  i_qrs_det,
   input  logic [15:0]           i_rr_interval,
   input  logic [1:0]            i_rhythm_class,
   input  logic                  i_fifo_full,

   // Display subsystem interface
   output logic [7:0]            o_disp_cmd_data,
   output logic                  o_disp_cmd_valid,
   input  logic                  i_disp_cmd_busy,
   output logic                  o_disp_enable,
   output logic                  o_disp_rst_n      // ? ST7789 RES pin (active-low)
);

   // ?? FSM state encoding ??????????????????????????????????????????????????
   localparam WR_IDLE      = 2'b00;
   localparam WR_WAIT_DATA = 2'b01;
   localparam WR_STORE     = 2'b10;
   localparam WR_RESP      = 2'b11;

   localparam RD_IDLE      = 2'b00;
   localparam RD_FETCH     = 2'b01;
   localparam RD_SEND      = 2'b10;

   // ?? Address map ?????????????????????????????????????????????????????????
   localparam ADDR_SYS_CTRL    = 6'h00;
   localparam ADDR_PIPE_STAT   = 6'h04;
   localparam ADDR_FIFO_WRITE  = 6'h08;
   localparam ADDR_PIPE_RR     = 6'h0C;
   localparam ADDR_PIPE_RHYTHM = 6'h14;
   localparam ADDR_PIPE_BPF    = 6'h20;
   localparam ADDR_DISP_CMD    = 6'h28;
   localparam ADDR_DISP_STAT   = 6'h2C;
   localparam ADDR_DISP_CTRL   = 6'h30;
   localparam ADDR_DISP_RST    = 6'h34;   // NEW - ST7789 hardware reset

   // ?? Internal state ???????????????????????????????????????????????????????
   logic [1:0] CURR_WR_STATE, NEXT_WR_STATE;
   logic [1:0] CURR_RD_STATE, NEXT_RD_STATE;

   logic [31:0]           reg_sys_ctrl;
   logic [31:0]           reg_disp_ctrl;
   logic [31:0]           reg_disp_rst;    // NEW - bit0 = disp_rst_n
   logic [ADDR_WIDTH-1:0] TEMP_WR_ADDR;
   logic [ADDR_WIDTH-1:0] TEMP_RD_ADDR;

   // ECG input latches
   logic        qrs_latched;
   logic        class_latched;
   logic [15:0] latched_bpf_out;
   logic [15:0] latched_rr_interval;
   logic [1:0]  latched_rhythm_class;
   logic        latched_fifo_full;

   assign o_pipe_rst    = reg_sys_ctrl[0];
   assign o_disp_enable = reg_disp_ctrl[0];
   assign o_disp_rst_n  = reg_disp_rst[0];   // default 0 on reset = display held in reset

   // =========================================================================
   // WRITE DATAPATH
   // =========================================================================

   wire write_enable = i_wvalid &&
                      (CURR_WR_STATE == WR_WAIT_DATA ||
                       CURR_WR_STATE == WR_STORE);

   always_ff @(posedge i_f_clk or negedge i_f_rst_n) begin
      if (!i_f_rst_n) begin
         reg_sys_ctrl     <= 32'd0;
         reg_disp_ctrl    <= 32'd0;
         reg_disp_rst     <= 32'd0;   // display held in reset on power-on
         o_sample_data    <= 16'd0;
         o_sample_we      <= 1'b0;
         o_disp_cmd_data  <= 8'd0;
         o_disp_cmd_valid <= 1'b0;
      end else begin
         o_sample_we      <= 1'b0;
         o_disp_cmd_valid <= 1'b0;

         if (write_enable) begin
            case (TEMP_WR_ADDR)

               ADDR_SYS_CTRL: begin
                  reg_sys_ctrl <= i_wdata;
               end

               ADDR_FIFO_WRITE: begin
                  if (!i_fifo_full) begin
                     o_sample_data <= i_wdata[15:0];
                     o_sample_we   <= 1'b1;
                  end
               end

               ADDR_DISP_CMD: begin
                  if (!i_disp_cmd_busy) begin
                     o_disp_cmd_data  <= i_wdata[7:0];
                     o_disp_cmd_valid <= 1'b1;
                  end
               end

               ADDR_DISP_CTRL: begin
                  reg_disp_ctrl <= i_wdata;
               end

               ADDR_DISP_RST: begin
                  reg_disp_rst <= i_wdata;
               end

               // ADDR_DISP_STAT is read-only; writes silently ignored
               default: ;
            endcase
         end
      end
   end

   // =========================================================================
   // WRITE FSM
   // =========================================================================

   always_ff @(posedge i_f_clk or negedge i_f_rst_n) begin
      if (!i_f_rst_n) CURR_WR_STATE <= WR_IDLE;
      else            CURR_WR_STATE <= NEXT_WR_STATE;
   end

   always_comb begin
      NEXT_WR_STATE = CURR_WR_STATE;
      case (CURR_WR_STATE)
         WR_IDLE:      if (i_awvalid && i_wvalid) NEXT_WR_STATE = WR_STORE;
                       else if (i_awvalid)        NEXT_WR_STATE = WR_WAIT_DATA;
         WR_WAIT_DATA: if (i_wvalid)              NEXT_WR_STATE = WR_RESP;
         WR_STORE:                                NEXT_WR_STATE = WR_RESP;
         WR_RESP:      if (o_bvalid && i_bready)  NEXT_WR_STATE = WR_IDLE;
         default:                                 NEXT_WR_STATE = WR_IDLE;
      endcase
   end

   always_ff @(posedge i_f_clk or negedge i_f_rst_n) begin
      if (!i_f_rst_n) begin
         o_awready    <= 1'b0;
         o_wready     <= 1'b0;
         o_bvalid     <= 1'b0;
         o_bresp      <= 2'b00;
         TEMP_WR_ADDR <= '0;
      end else begin
         o_awready <= 1'b0;
         o_wready  <= 1'b0;

         if (CURR_WR_STATE == WR_IDLE && i_awvalid) begin
            o_awready    <= 1'b1;
            TEMP_WR_ADDR <= i_awaddr;
            case (i_awaddr)
               ADDR_SYS_CTRL, ADDR_FIFO_WRITE,
               ADDR_DISP_CMD, ADDR_DISP_CTRL,
               ADDR_DISP_RST:
                  o_bresp <= 2'b00;
               default:
                  o_bresp <= 2'b10;
            endcase
         end

         if (write_enable) o_wready <= 1'b1;

         if (CURR_WR_STATE == WR_RESP) begin
            o_bvalid <= 1'b1;
            if (o_bvalid && i_bready) o_bvalid <= 1'b0;
         end else begin
            o_bvalid <= 1'b0;
         end
      end
   end

   // =========================================================================
   // READ FSM
   // =========================================================================

   always_ff @(posedge i_f_clk or negedge i_f_rst_n) begin
      if (!i_f_rst_n) CURR_RD_STATE <= RD_IDLE;
      else            CURR_RD_STATE <= NEXT_RD_STATE;
   end

   always_comb begin
      NEXT_RD_STATE = CURR_RD_STATE;
      case (CURR_RD_STATE)
         RD_IDLE:  if (i_arvalid) NEXT_RD_STATE = RD_FETCH;
         RD_FETCH:                NEXT_RD_STATE = RD_SEND;
         RD_SEND:  if (i_rready)  NEXT_RD_STATE = RD_IDLE;
         default:                 NEXT_RD_STATE = RD_IDLE;
      endcase
   end

   always_ff @(posedge i_f_clk or negedge i_f_rst_n) begin
      if (!i_f_rst_n) begin
         o_arready    <= 1'b0;
         o_rvalid     <= 1'b0;
         o_rdata      <= 32'd0;
         o_rresp      <= 2'b00;
         TEMP_RD_ADDR <= '0;
      end else begin
         o_arready <= 1'b0;

         if (CURR_RD_STATE == RD_IDLE && i_arvalid) begin
            o_arready    <= 1'b1;
            TEMP_RD_ADDR <= i_araddr;
         end

         if (CURR_RD_STATE == RD_FETCH) begin
            o_rvalid <= 1'b1;
            o_rresp  <= 2'b00;
            case (TEMP_RD_ADDR)
               ADDR_PIPE_STAT:   o_rdata <= {29'd0, latched_fifo_full,
                                              class_latched, qrs_latched};
               ADDR_PIPE_RR:     o_rdata <= {16'd0, latched_rr_interval};
               ADDR_PIPE_RHYTHM: o_rdata <= {30'd0, latched_rhythm_class};
               ADDR_PIPE_BPF:    o_rdata <= {16'd0, latched_bpf_out};
               ADDR_DISP_STAT:   o_rdata <= {31'd0, i_disp_cmd_busy};
               ADDR_DISP_RST:    o_rdata <= reg_disp_rst;   // readable back
               default: begin
                  o_rdata <= 32'hDEADDEAD;
                  o_rresp <= 2'b10;
               end
            endcase
         end

         if (CURR_RD_STATE == RD_SEND && i_rready) o_rvalid <= 1'b0;
      end
   end

   // =========================================================================
   // INPUT BUFFER LATCHING - Clear-on-Read for ECG status flags
   // =========================================================================

   always_ff @(posedge i_f_clk or negedge i_f_rst_n) begin
      if (!i_f_rst_n) begin
         qrs_latched          <= 1'b0;
         class_latched        <= 1'b0;
         latched_rr_interval  <= 16'd0;
         latched_rhythm_class <= 2'd0;
         latched_bpf_out      <= 16'd0;
         latched_fifo_full    <= 1'b0;
      end else begin

         // Clear on PIPE_STAT read - NBA scheduled first
         if (CURR_RD_STATE == RD_FETCH && TEMP_RD_ADDR == ADDR_PIPE_STAT) begin
            qrs_latched   <= 1'b0;
            class_latched <= 1'b0;
         end

         // Hardware SET - NBA scheduled second, wins over same-cycle clear
         if (i_qrs_det) begin
            qrs_latched         <= 1'b1;
            latched_rr_interval <= i_rr_interval;
         end
         if (i_class_valid) begin
            class_latched        <= 1'b1;
            latched_rhythm_class <= i_rhythm_class;
         end

         // Freeze live wires at start of read transaction
         if (i_arvalid && CURR_RD_STATE == RD_IDLE) begin
            latched_bpf_out   <= i_bpf_out;
            latched_fifo_full <= i_fifo_full;
         end
      end
   end

endmodule