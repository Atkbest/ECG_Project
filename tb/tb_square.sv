module tb_square;
  // -----------------------------------------------------------
  // Parameters
  // -----------------------------------------------------------
  parameter CLK_FREQ      = 100_000_000; // 100 MHz
  parameter SAMPLE_RATE   = 360;         // Hz
  parameter SAMPLE_PERIOD = CLK_FREQ / SAMPLE_RATE; // 277777
  parameter NUM_SAMPLES   = 2000;

  // -----------------------------------------------------------
  // DUT ports
  // -----------------------------------------------------------
  logic        i_clk = 0;
  logic        i_rst = 1;
  logic        i_en  = 0;
  logic [15:0] i_ecg_in = 0;          // raw scaled ECG sample
  logic [15:0] bpf_out = 0;
  logic [15:0] deriv_out;             // derivative output
  logic [15:0] sq_out;                // squared output
  logic [19:0] int_out;
  logic [15:0] rr_out;
  logic        o_qrs_det;
  
  bpf dut_bpf (
    .i_clk     (i_clk),
    .i_rst     (i_rst),
    .i_en      (i_en),
    .i_bpf_in  (i_ecg_in),
    .o_bpf_out (bpf_out)
  );
  
  // Instances
  derivative dut_deriv (
    .i_clk     (i_clk),
    .i_rst     (i_rst),
    .i_en      (i_en),
    .i_der_in  (bpf_out),
    .o_der_out (deriv_out)
  );

  square dut_sq (
    .i_clk     (i_clk),
    .i_rst     (i_rst),
    .i_en      (i_en),
    .i_sq_in   (deriv_out),
    .o_sq_out  (sq_out)
  );
  
  integrate dut_int (
    .i_clk     (i_clk),
    .i_rst     (i_rst),
    .i_en      (i_en),
    .i_int_in   (sq_out),
    .o_int_out  (int_out)
  );
  
  qrs_detect dut_qrs (
    .i_clk     (i_clk),
    .i_rst     (i_rst),
    .i_en      (i_en),
    .i_qrs_in   (int_out),
    .o_qrs_det  (o_qrs_det),
    .o_rr_interval (rr_out)
  );
  // Clock
  always #5 i_clk = ~i_clk;   // 100 MHz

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
  // ECG sample ROM (read from hex file)
  // -----------------------------------------------------------
  logic [15:0] ecg_rom [0:NUM_SAMPLES-1];
  initial begin
    $readmemh("ecg_hex.txt", ecg_rom);
  end

  // -----------------------------------------------------------
  // Feeding logic
  // -----------------------------------------------------------
  int index = 0;
  always @(posedge i_clk) begin
    if (i_rst) begin
      index <= 0;
      i_ecg_in <= 0;
    end else if (i_en) begin
      if (index < NUM_SAMPLES) begin
        i_ecg_in <= ecg_rom[index];
        index <= index + 1;
      end else begin
        i_ecg_in <= 0;
      end
    end
  end

  // -----------------------------------------------------------
  // Log squared output to file
  // -----------------------------------------------------------
  int fd;
  initial begin
    fd = $fopen("sq_ecg_log.txt", "w");
    if (fd == 0) $error("Failed to open log file");
  end

  always @(posedge i_clk) begin
    if (i_en && index > 4) begin   // wait for derivative pipeline to fill (4 samples)
      $fwrite(fd, "%0d,%0d\n", $signed(deriv_out), $signed(sq_out));
    end
  end

  // -----------------------------------------------------------
  // Print a few samples to console for quick check
  // -----------------------------------------------------------
  always @(posedge i_clk) begin
    if (i_en && index > 4 && (index % 100 == 0))
      $display("Sample %0d: deriv=%0d, sq=%0d", index, $signed(deriv_out), $signed(sq_out));
  end

  // -----------------------------------------------------------
  // Simulation termination
  // -----------------------------------------------------------
  always @(posedge i_clk) begin
    if (index == NUM_SAMPLES) begin
      repeat (20) @(posedge i_clk);   // let pipeline drain
      $fclose(fd);
      $display("Log written to sq_ecg_log.txt");
      $finish;
    end
  end

  // -----------------------------------------------------------
  // Reset release
  // -----------------------------------------------------------
  initial begin
    @(posedge i_clk);
    i_rst <= 0;
  end
endmodule