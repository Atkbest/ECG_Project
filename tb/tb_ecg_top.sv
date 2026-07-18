`timescale 1ns/1ps
module tb_ecg_top;
  parameter int CLK_FREQ      = 100_000_000;
  parameter int SAMPLE_RATE   = 360;
  parameter int SAMPLE_PERIOD = CLK_FREQ/SAMPLE_RATE;
  parameter int NUM_SAMPLES   = 3600;

  logic        i_clk   = 0;
  logic        i_rst   = 1;
  logic        i_en    = 0;
  logic [15:0] i_ecg_in = 0;
  logic [15:0] o_bpf_out, o_der_out, o_sq_out;
  logic [20:0] o_int_out;
  logic        o_qrs_det;
  logic [15:0] o_rr_interval;
  logic [1:0]  o_rhythm_class;
  logic        o_class_valid;

  ecg_top #(
    .FS(360), .REFRACT_SAMP(72), .RR_INIT(360),
    .WARMUP_SAMP(756), .WIN_SIZE(54), .SQ_THRESH(16'sd400),
    .T_BRADY(360), .T_TACHY(216)
  ) dut (.*);

  always #5 i_clk = ~i_clk;

  int cnt = 0, sample_idx = 0;
  always @(posedge i_clk) begin
    if (i_rst) begin cnt <= 0; i_en <= 0; sample_idx <= 0; end
    else begin
      if (cnt == SAMPLE_PERIOD - 1) begin cnt <= 0; i_en <= 1; sample_idx++; end
      else begin cnt++; i_en <= 0; end
    end
  end

  logic [15:0] ecg_rom [0:NUM_SAMPLES-1];
  initial $readmemh("ecg_hex.txt", ecg_rom);

  int feed_idx = 0;
  always @(posedge i_clk) begin
    if (i_rst) begin feed_idx <= 0; i_ecg_in <= 0; end
    else if (i_en) begin
      if (feed_idx < NUM_SAMPLES) begin
        i_ecg_in <= ecg_rom[feed_idx]; feed_idx++;
      end else i_ecg_in <= 0;
    end
  end

  integer fd_qrs;
  initial begin
    fd_qrs = $fopen("qrs_log.csv", "w");
    $fwrite(fd_qrs, "sample,rr_samples,hr_bpm,rhythm_class\n");
  end

  int total_qrs = 0;
  always @(posedge i_clk) begin
    if (i_en && o_qrs_det) begin
      total_qrs++;
      $fwrite(fd_qrs, "%0d,%0d,%0d,%0u\n", sample_idx-1, o_rr_interval,
              o_rr_interval > 0 ? (60*360/o_rr_interval) : 0, o_rhythm_class);
      $display("QRS #%0d | sample=%0d | RR=%0d | HR=%0d | class=%0u",
               total_qrs, sample_idx-1, o_rr_interval,
               o_rr_interval > 0 ? (60*360/o_rr_interval) : 0, o_rhythm_class);
    end
    if (i_en && (sample_idx-1) % 360 == 0)
      $display("Progress: sample %0d/%0d", sample_idx-1, NUM_SAMPLES);
  end

  always @(posedge i_clk) begin
    if (feed_idx >= NUM_SAMPLES) begin
      repeat (36 * SAMPLE_PERIOD) @(posedge i_clk);
      $fclose(fd_qrs);
      $display("Done. Total QRS: %0d", total_qrs);
      $finish;
    end
  end

  initial begin repeat (4) @(posedge i_clk); i_rst = 0; end
endmodule