module square #(
  parameter signed [15:0] THRESH = 16'sd100,
  parameter int           SHIFT  = 8    // was 15 - now 8 for much larger output
)(
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_en,
  input  logic [15:0] i_sq_in,
  output logic [15:0] o_sq_out
);

  logic [15:0] abs_val;
  assign abs_val = i_sq_in[15] ? (~i_sq_in + 1'b1) : i_sq_in;

  logic above;
  assign above = (THRESH == '0) ? 1'b1 : (abs_val > $unsigned(THRESH));

  logic signed [15:0] mult_in;
  logic               above_r;

  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      mult_in <= 16'sd0;
      above_r <= 1'b0;
    end else if (i_en) begin
      mult_in <= above ? $signed(i_sq_in) : 16'sd0;
      above_r <= above;
    end
  end

  logic [31:0] prod;
  assign prod = mult_in * mult_in;

  // Shift right by SHIFT, saturate to 16 bits
  logic [31:0] shifted;
  assign shifted = prod >> SHIFT;

  logic [15:0] sq_val;
  always_comb begin
    if (shifted > 32'd65535)   sq_val = 16'hFFFF;
    else                       sq_val = shifted[15:0];
  end

  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) o_sq_out <= 16'd0;
    else if (i_en) o_sq_out <= above_r ? sq_val : 16'd0;
  end

endmodule