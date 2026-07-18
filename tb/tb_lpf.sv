module tb_lpf;
  logic i_clk = 0, i_rst = 1, i_en = 0;
  logic [15:0] i_lpf_in = 0;
  logic [15:0] o_lpf_out;

  lpf_top dut (.*);

  always #5 i_clk = ~i_clk;

  initial begin
    $display("Time(ns)  lpf_out(hex)  lpf_out(dec)");
    @(posedge i_clk);
    i_rst <= 0;

    // ---- Impulse = one sample of 0x4000, then zero ----
    @(posedge i_clk);
    i_en   <= 1; i_lpf_in <= 16'h4000;   // impulse peak
    @(posedge i_clk);
    i_en   <= 1; i_lpf_in <= 16'h0000;   // immediate return to zero
    @(posedge i_clk);
    i_en   <= 0; i_lpf_in <= 0;          // stop feeding

    repeat (15) @(posedge i_clk);
    $finish;
  end

  always @(posedge i_clk) begin
    if (~i_rst)
      $display("%0t        0x%h       %0d", $time, i_lpf_out, $signed(i_lpf_out));
  end
endmodule