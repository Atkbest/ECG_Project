// ======================================================================
// lpf.sv  -  1st-order IIR Low-Pass Filter (Pan-Tompkins target ~11 Hz)
//   y[n] = (3*x[n] + 13*y[n-1]) / 16
//   Pole at 13/16 = 0.8125 ? cutoff ? 10.7 Hz at 360 Hz
//   All arithmetic 21-bit signed - no overflow, no multipliers
// ======================================================================
module lpf (
  input  logic        clk,
  input  logic        rst,
  input  logic        en,
  input  logic        i_restore,
  input  logic [15:0] i_y1,
  output logic [15:0] o_y1,
  input  logic [15:0] lpf_in,
  output logic [15:0] lpf_out
);

  logic signed [15:0] y1;
  assign o_y1 = y1;

  // 21-bit signed sum to hold 3*x + 13*y
  // max magnitude = 3*32768 + 13*32768 = 16*32768 = 524288, fits 20 bits
  // 21 bits for a comfortable guard bit
  logic signed [20:0] sum;
  assign sum = ({{5{lpf_in[15]}}, $signed(lpf_in)} << 1)     // 2*x
             +  {{5{lpf_in[15]}}, $signed(lpf_in)}           // +x ? 3*x
             + ({{5{y1[15]}},    y1} << 3)                   // 8*y
             + ({{5{y1[15]}},    y1} << 2)                   // 4*y
             +  {{5{y1[15]}},    y1};                        // +y ? 13*y

  // Divide by 16 (arithmetic right shift, result fits in 16 bits)
  logic signed [15:0] y_next;
  assign y_next = $signed(sum >>> 4);

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      y1      <= 16'sd0;
      lpf_out <= 16'sd0;
    end else if (i_restore) begin
      y1      <= i_y1;
      lpf_out <= i_y1;
    end else if (en) begin
      y1      <= y_next;
      lpf_out <= y_next;
    end
  end

endmodule

// ======================================================================
// lpf_top.sv  -  2nd-order LPF (two cascaded 1st-order stages)
// ======================================================================
module lpf_top (
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_en,
  input  logic        i_restore,
  input  logic [15:0] i_y1_1,
  input  logic [15:0] i_y1_2,
  output logic [15:0] o_y1_1,
  output logic [15:0] o_y1_2,
  input  logic [15:0] i_lpf_in,
  output logic [15:0] o_lpf_out
);

  logic [15:0] lpf_int;

  lpf l1 (.clk(i_clk), .rst(i_rst), .en(i_en), .i_restore(i_restore), .i_y1(i_y1_1), .o_y1(o_y1_1), .lpf_in(i_lpf_in), .lpf_out(lpf_int));
  lpf l2 (.clk(i_clk), .rst(i_rst), .en(i_en), .i_restore(i_restore), .i_y1(i_y1_2), .o_y1(o_y1_2), .lpf_in(lpf_int),  .lpf_out(o_lpf_out));

endmodule