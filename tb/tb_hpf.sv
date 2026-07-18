module tb_hpf;
  logic clk = 0, rst = 1, en = 0;
  logic [15:0] hpf_in = 0;
  logic [15:0] hpf_out;

  hpf dut (.*);

  always #5 clk = ~clk;

  initial begin
    $display("Time(ns)  hpf_out(hex)  hpf_out(dec)");
    @(posedge clk);
    rst <= 0;

    // Apply step: constant 0x4000 for many cycles
    @(posedge clk);
    en <= 1; hpf_in <= 16'h4000;   // step from 0 to 0.5

    repeat (20) @(posedge clk);    // let the filter settle
    $finish;
  end

  always @(posedge clk) begin
    if (~rst)
      $display("%0t        0x%h       %0d", $time, hpf_out, $signed(hpf_out));
  end
endmodule