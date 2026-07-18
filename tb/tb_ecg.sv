module tb_bpf_ecg;
  // Parameters
  parameter CLK_FREQ      = 100_000_000;
  parameter SAMPLE_RATE   = 360;
  parameter SAMPLE_PERIOD = CLK_FREQ / SAMPLE_RATE;    // 277777
  parameter NUM_SAMPLES   = 2000;

  // DUT ports
  logic        i_clk = 0;
  logic        i_rst = 1;
  logic        i_en  = 0;
  logic [15:0] i_bpf_in = 0;
  logic [15:0] o_bpf_out;

  bpf dut (.*);

  // Clock
  always #5 i_clk = ~i_clk;

  // 360 Hz enable strobe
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

  // ECG sample memory
  logic [15:0] ecg_rom [0:NUM_SAMPLES-1];
  initial begin
    $readmemh("ecg_hex.txt", ecg_rom);
  end

  // Feeding logic
  int index = 0;
  always @(posedge i_clk) begin
    if (i_rst) begin
      index <= 0;
      i_bpf_in <= 0;
    end else if (i_en) begin
      if (index < NUM_SAMPLES) begin
        i_bpf_in <= ecg_rom[index];
        index <= index + 1;
      end else begin
        i_bpf_in <= 0;
      end
    end
  end

  // Log file
  int fd;
  initial begin
    fd = $fopen("ecg_log.txt", "w");
    if (fd == 0) $error("Failed to open log file");
  end

  // Write each input/output sample to the log file
  always @(posedge i_clk) begin
    if (i_en && index > 0) begin   // wait for first sample to be applied
      $fwrite(fd, "%0d,%0d\n", $signed(i_bpf_in), $signed(o_bpf_out));
    end
  end

  // Simulation termination
  always @(posedge i_clk) begin
    if (index == NUM_SAMPLES) begin
      repeat (10) @(posedge i_clk);   // let last output settle
      $fclose(fd);
      $display("Log written to ecg_log.txt");
      $finish;
    end
  end

  initial begin
    @(posedge i_clk);
    i_rst <= 0;
  end
endmodule