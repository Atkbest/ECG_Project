module tb_bpf;
  // -----------------------------------------------------------
  // Parameters
  // -----------------------------------------------------------
  parameter CLK_FREQ      = 100000000; // 100 MHz
  parameter SAMPLE_RATE   = 360;         // Hz
  parameter SAMPLE_PERIOD = CLK_FREQ / SAMPLE_RATE; // 277777

  // -----------------------------------------------------------
  // DUT ports
  // -----------------------------------------------------------
  logic        i_clk = 0;
  logic        i_rst = 1;
  logic        i_en  = 0;
  logic [15:0] i_bpf_in = 0;
  logic [15:0] o_bpf_out;

  bpf dut (.*);

  // Clock
  always #5 i_clk = ~i_clk;

  // -----------------------------------------------------------
  // 360 Hz enable strobe generator
  // -----------------------------------------------------------
  int sample_counter = 0;
  always @(posedge i_clk) begin
    if (i_rst) begin
      sample_counter <= 0;
      i_en <= 0;
    end else begin
      if (sample_counter == SAMPLE_PERIOD - 1) begin
        sample_counter <= 0;
        i_en <= 1;
      end else begin
        sample_counter <= sample_counter + 1;
        i_en <= 0;
      end
    end
  end

  // -----------------------------------------------------------
  // Pure 10 Hz sine wave (amplitude 8000)
  // -----------------------------------------------------------
  real time_sec = 0.0;
  real qrs_val;
  always @(posedge i_clk) begin
    if (i_rst) begin
      time_sec <= 0.0;
      i_bpf_in <= 0;
    end else if (i_en) begin
      time_sec <= time_sec + 1.0 / SAMPLE_RATE;
      qrs_val  = 8000.0 * $sin(2.0 * 3.14159 * 10.0 * time_sec);
      i_bpf_in <= $signed(16'($rtoi(qrs_val)));
    end
  end

  // -----------------------------------------------------------
  // Simulation control (run until 2000 samples processed)
  // -----------------------------------------------------------
  int sample_count = 0;
  always @(posedge i_clk) begin
    if (i_rst) sample_count <= 0;
    else if (i_en) sample_count <= sample_count + 1;
  end

  initial begin
    $dumpfile("tb_bpf.vcd");
    $dumpvars(0, tb_bpf);
    @(posedge i_clk);
    i_rst <= 0;
    @(posedge i_clk iff sample_count == 2000);
    $display("10 Hz sine test finished.");
    $finish;
  end
  // Print every 10th sample to avoid flooding the console
  int print_counter = 0;
  always @(posedge i_clk) begin
    if (i_en) begin
        if (print_counter == 0) begin
            $display("Sample %0d: in=%0d, out=%0d", sample_count, $signed(i_bpf_in), $signed(o_bpf_out));
        end
        print_counter <= (print_counter == 9) ? 0 : print_counter + 1;
    end
  end
endmodule