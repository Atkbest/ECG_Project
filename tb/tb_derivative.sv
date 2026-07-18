module tb_derivative;
  // Parameters
  localparam CLK_PERIOD = 10;       // 100 MHz
  localparam UP_SAMPLES   = 20;     // samples in rising ramp
  localparam DOWN_SAMPLES = 20;     // samples in falling ramp
  localparam SLOPE = 100;           // increment per sample

  // DUT ports
  logic        i_clk = 0;
  logic        i_rst = 1;
  logic        i_en  = 0;
  logic [15:0] i_der_in  = 0;
  logic [15:0] o_der_out;

  derivative dut (.*);

  // Clock
  always #(CLK_PERIOD/2) i_clk = ~i_clk;

  // Test sequence
  initial begin
    @(posedge i_clk);
    i_rst <= 0;

    // Run many cycles of triangle wave
    repeat (5) begin
      // Rising ramp
      for (int i=0; i<UP_SAMPLES; i++) begin
        @(posedge i_clk);
        i_en <= 1;
        i_der_in <= i_der_in + SLOPE;
        @(posedge i_clk);
        i_en <= 0;
      end
      // Falling ramp
      for (int i=0; i<DOWN_SAMPLES; i++) begin
        @(posedge i_clk);
        i_en <= 1;
        i_der_in <= i_der_in - SLOPE;
        @(posedge i_clk);
        i_en <= 0;
      end
    end

    $finish;
  end

  // Display each output when enabled
  always @(posedge i_clk) begin
    if (i_en)
      $display("t=%0t : in=%0d, out=%0d", $time, $signed(i_der_in), $signed(o_der_out));
  end
endmodule