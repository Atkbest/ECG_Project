module hpf (
  input  logic        clk,
  input  logic        rst,
  input  logic        en,
  input  logic        i_restore,
  input  logic [15:0] i_x1,
  input  logic [15:0] i_y1,
  output logic [15:0] o_x1,
  output logic [15:0] o_y1,
  input  logic [15:0] hpf_in,
  output logic [15:0] hpf_out
);
  logic signed [15:0] x1;
  logic signed [15:0] y1;
  
  assign o_x1 = x1;
  assign o_y1 = y1;

  logic signed [16:0] diff;
  logic signed [15:0] feedback;
  logic signed [17:0] y_next_full;
  logic signed [15:0] y_next;

  assign diff       = $signed({hpf_in[15], hpf_in}) - $signed({x1[15], x1});
  assign feedback   = $signed(y1) - ($signed(y1) >>> 3);   // y1 - y1/32 = (31/32)*y1
  assign y_next_full = {{1{diff[16]}}, diff} + {{2{feedback[15]}}, feedback};


  // Saturate to 16-bit signed
  always_comb begin
    if      (y_next_full > 18'sd32767)  y_next = 16'sh7FFF;
    else if (y_next_full < -18'sd32768) y_next = 16'sh8000;
    else                                y_next = y_next_full[15:0];
  end

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      x1      <= 16'sd0;
      y1      <= 16'sd0;
      hpf_out <= 16'sd0;
    end else if (i_restore) begin
      x1      <= i_x1;
      y1      <= i_y1;
      hpf_out <= i_y1;
    end else if (en) begin
      x1      <= $signed(hpf_in);
      y1      <= y_next;
      hpf_out <= y_next;
    end
  end
endmodule

// ======================================================================
// hpf_top.sv  -  2nd-order HPF (two cascaded 1st-order stages)
// ======================================================================
module hpf_top (
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_en,
  input  logic        i_restore,
  input  logic [15:0] i_x1_1,
  input  logic [15:0] i_y1_1,
  input  logic [15:0] i_x1_2,
  input  logic [15:0] i_y1_2,
  output logic [15:0] o_x1_1,
  output logic [15:0] o_y1_1,
  output logic [15:0] o_x1_2,
  output logic [15:0] o_y1_2,
  input  logic [15:0] i_hpf_in,
  output logic [15:0] o_hpf_out
);

  logic [15:0] hpf_int;

  hpf h1 (.clk(i_clk), .rst(i_rst), .en(i_en), .i_restore(i_restore), .i_x1(i_x1_1), .i_y1(i_y1_1), .o_x1(o_x1_1), .o_y1(o_y1_1), .hpf_in(i_hpf_in), .hpf_out(hpf_int));
  hpf h2 (.clk(i_clk), .rst(i_rst), .en(i_en), .i_restore(i_restore), .i_x1(i_x1_2), .i_y1(i_y1_2), .o_x1(o_x1_2), .o_y1(o_y1_2), .hpf_in(hpf_int),  .hpf_out(o_hpf_out));

endmodule