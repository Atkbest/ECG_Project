// ======================================================================
// derivative.sv  -  5-point Pan-Tompkins Derivative Filter
//   y[n] = (1/8)(2x[n] + x[n-1] - x[n-3] - 2x[n-4])
//   FIR: no feedback, unconditionally stable
//   21-bit intermediate sum prevents overflow at max input 32768
// ======================================================================
module derivative (
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_en,
  input  logic        i_restore,
  input  logic [15:0] i_x1,
  input  logic [15:0] i_x2,
  input  logic [15:0] i_x3,
  input  logic [15:0] i_x4,
  output logic [15:0] o_x1,
  output logic [15:0] o_x2,
  output logic [15:0] o_x3,
  output logic [15:0] o_x4,
  input  logic [15:0] i_der_in,
  output logic [15:0] o_der_out
);

  logic signed [15:0] x1, x2, x3, x4;

  assign o_x1 = x1;
  assign o_x2 = x2;
  assign o_x3 = x3;
  assign o_x4 = x4;

  // Sign-extend all operands to 21 bits BEFORE shifting
  // Max magnitude: 4 * 32768 = 131072 ? needs 18 bits; 21 gives margin
  logic signed [20:0] sum;
  assign sum = ({{5{i_der_in[15]}}, i_der_in} <<< 1)  // 2*x[n]
             + {{5{x1[15]}},        x1}                // +x[n-1]
             - {{5{x3[15]}},        x3}                // -x[n-3]
             - ({{5{x4[15]}},       x4} <<< 1);        // -2*x[n-4]

  // Arithmetic divide by 8: result always fits in 16-bit signed
  logic signed [15:0] y_next;
  assign y_next = sum[20:0] >>> 3;

  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      x1 <= 16'sd0; x2 <= 16'sd0;
      x3 <= 16'sd0; x4 <= 16'sd0;
      o_der_out <= 16'sd0;
    end else if (i_restore) begin
      x1 <= i_x1; x2 <= i_x2;
      x3 <= i_x3; x4 <= i_x4;
    end else if (i_en) begin
      x1        <= $signed(i_der_in);
      x2        <= x1;
      x3        <= x2;
      x4        <= x3;
      o_der_out <= y_next[15:0];
    end
  end

endmodule