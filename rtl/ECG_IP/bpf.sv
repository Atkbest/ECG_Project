
// ======================================================
// bpf.sv  - 4th-order BPF = 2nd-order LPF ? 2nd-order HPF
// ======================================================
module bpf (
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_en,
  input  logic        i_restore,
  input  logic [15:0] i_lpf1_y1,
  input  logic [15:0] i_lpf2_y1,
  input  logic [15:0] i_hpf1_y1,
  input  logic [15:0] i_hpf1_x1,
  input  logic [15:0] i_hpf2_y1,
  input  logic [15:0] i_hpf2_x1,
  output logic [15:0] o_lpf1_y1,
  output logic [15:0] o_lpf2_y1,
  output logic [15:0] o_hpf1_y1,
  output logic [15:0] o_hpf1_x1,
  output logic [15:0] o_hpf2_y1,
  output logic [15:0] o_hpf2_x1,
  input  logic [15:0] i_bpf_in,
  output logic [15:0] o_bpf_out
);
  logic [15:0] lpf_o;
  lpf_top l (
    .i_clk(i_clk), .i_rst(i_rst), .i_en(i_en), .i_restore(i_restore),
    .i_y1_1(i_lpf1_y1), .i_y1_2(i_lpf2_y1),
    .o_y1_1(o_lpf1_y1), .o_y1_2(o_lpf2_y1),
    .i_lpf_in(i_bpf_in), .o_lpf_out(lpf_o)
  );
  hpf_top h (
    .i_clk(i_clk), .i_rst(i_rst), .i_en(i_en), .i_restore(i_restore),
    .i_x1_1(i_hpf1_x1), .i_y1_1(i_hpf1_y1), .i_x1_2(i_hpf2_x1), .i_y1_2(i_hpf2_y1),
    .o_x1_1(o_hpf1_x1), .o_y1_1(o_hpf1_y1), .o_x1_2(o_hpf2_x1), .o_y1_2(o_hpf2_y1),
    .i_hpf_in(lpf_o), .o_hpf_out(o_bpf_out)
  );
endmodule