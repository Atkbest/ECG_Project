`timescale 1ns/1ps
module tb_qrs_detect;

  localparam int FS           = 360;
  localparam int REFRACT_SAMP = 72;
  localparam int RR_INIT      = 360;
  localparam int WARMUP_SAMP  = 720;
  localparam int CLK_PERIOD   = 10;

  logic        clk    = 1'b0;
  logic        rst    = 1'b1;
  logic        en     = 1'b0;
  logic [20:0] qrs_in = 21'd0;           // 21-bit input
  logic        qrs_det;
  logic [15:0] rr_interval;

  qrs_detect #(
    .FS(FS), .REFRACT_SAMP(REFRACT_SAMP),
    .RR_INIT(RR_INIT), .WARMUP_SAMP(WARMUP_SAMP)
  ) dut (
    .i_clk(clk), .i_rst(rst), .i_en(en),
    .i_qrs_in(qrs_in), .o_qrs_det(qrs_det), .o_rr_interval(rr_interval)
  );

  always #(CLK_PERIOD/2) clk = ~clk;

  int sample_cnt = 0;
  int qrs_cnt    = 0;
  int qrs_before = 0;

  // ?? Monitor (only on sample-valid edges) ??????????????????????
  always @(posedge clk) begin
    if (en && qrs_det) begin
      qrs_cnt++;
      $display("  >> QRS #%0d  sample=%0d  RR=%0d  HR=%0d BPM",
               qrs_cnt, sample_cnt, rr_interval,
               rr_interval > 0 ? (60 * FS / rr_interval) : 0);
    end
  end

  // ?? Warm-up violation check ???????????????????????????????????
  always @(posedge clk) begin
    if (en && qrs_det && sample_cnt < WARMUP_SAMP)
      $fatal(1, "FAIL: QRS during warmup at sample=%0d", sample_cnt);
  end

  task automatic check(input logic ok, input string msg);
    if (ok) $display("  PASS: %s", msg);
    else    $error ("  FAIL: %s", msg);
  endtask

  task automatic tick(input logic [20:0] val);      // 21-bit
    @(negedge clk); qrs_in = val; en = 1'b1;
    @(posedge clk);
    @(negedge clk); en = 1'b0; sample_cnt++;
  endtask

  task automatic idle(input int n);
    repeat (n) tick(21'd0);
  endtask

  task automatic tri_pulse(input int peak, rise_n, fall_n);
    for (int i = 1; i <= rise_n; i++)
      tick(21'(peak * i / rise_n));      // 21-bit cast
    for (int i = rise_n - 1; i >= 0; i--)
      tick(21'(peak * i / fall_n));
  endtask

  initial begin
    $dumpfile("tb_qrs_detect.vcd");
    $dumpvars(0, tb_qrs_detect);

    $display("=== RESET ===");
    rst = 1'b1;
    repeat (6) @(posedge clk);
    @(negedge clk); rst = 1'b0;
    $display("  Released at t=%0t ns", $time);
    $display("  Expected: rr_sum=%0d  rr_avg=%0d", RR_INIT*8, RR_INIT);

    // ?? T1: Warmup suppression ?????????????????????????????????
    $display("\n=== T1: Warmup suppression [samples 0..%0d] ===", WARMUP_SAMP-1);
    idle(100);
    tri_pulse(50000, 6, 6);
    idle(200);
    tri_pulse(50000, 6, 6);
    idle(WARMUP_SAMP - sample_cnt);
    check(qrs_cnt == 0, "no QRS during warmup");
    $display("  sample_cnt=%0d  qrs_cnt=%0d", sample_cnt, qrs_cnt);
    $display("  SPKI will have learnt from the two strong pulses");

    // ?? T2: First QRS after warmup ?????????????????????????????
    $display("\n=== T2: First QRS after warmup ===");
    qrs_before = qrs_cnt;
    idle(20);
    tri_pulse(50000, 6, 6);
    idle(10);
    check(qrs_cnt == qrs_before + 1, "exactly one QRS detected");
    $display("  Expected: sample=747  RR=746  HR=28 BPM");

    // ?? T3: Refractory blanking ????????????????????????????????
    $display("\n=== T3: Refractory blanking ===");
    qrs_before = qrs_cnt;
    idle(20);
    tri_pulse(50000, 6, 6);
    idle(10);
    check(qrs_cnt == qrs_before, "pulse inside refractory ignored");

    // ?? T4: Regular beating 60 BPM (6 beats) ???????????????????
    $display("\n=== T4: Regular beating at 60 BPM (6 beats) ===");
    idle(REFRACT_SAMP);
    repeat (6) begin
      idle(348);
      tri_pulse(50000, 6, 6);
    end
    $display("  Expected beat 1: RR=483  HR=44 BPM  (T3 overhead)");
    $display("  Expected beats 2-6: RR=359  HR=60 BPM");

    // ?? T5: Tachycardia 150 BPM (5 beats) ?????????????????????
    $display("\n=== T5: Tachycardia 150 BPM (5 beats) ===");
    repeat (5) begin
      idle(132);
      tri_pulse(50000, 6, 6);
    end
    $display("  Expected: RR=143  HR=151 BPM  (all 5 beats)");

    // ?? T6: Searchback ?????????????????????????????????????????
    $display("\n=== T6: Searchback (missed beat) ===");
    idle(132);
    tri_pulse(50000, 6, 6);    // reference beat
    $display("  [ref beat] Expected: RR=143  HR=151 BPM");

    qrs_before = qrs_cnt;
    idle(400);
    tri_pulse(7000, 6, 6);     // low amplitude, but should fire via searchback
    idle(20);

    if (qrs_cnt > qrs_before)
      $display("  PASS: searchback fired  Expected: RR=411  HR=52 BPM");
    else
      $display("  NOTE: searchback did not fire - check THRI1/THRI2 in waveform");

    // ?? T7: Noise floor rejection ?????????????????????????????
    $display("\n=== T7: Noise floor rejection ===");
    idle(REFRACT_SAMP);
    qrs_before = qrs_cnt;
    repeat (10) begin
      idle(30);
      tri_pulse(500, 4, 4);
    end
    check(qrs_cnt == qrs_before, "10 noise peaks correctly rejected");

    // ?? T7?T8 reset beat ??????????????????????????????????????
    $display("\n  [T7?T8 reset beat to clear rr_cnt]");
    idle(100);
    tri_pulse(50000, 6, 6);
    idle(10);
    $display("  After reset: rr_cnt=0  searchback no longer active for T8");

    // ?? T8: NPKI adaptation ???????????????????????????????????
    $display("\n=== T8: NPKI adaptation ===");
    repeat (5) begin
      idle(80);
      tri_pulse(7000, 6, 6);
    end
    $display("  Expected: NPKI after 5 noise peaks = 3410");
    $display("  New THRI1 ? 12407   THRI2 ? 6203");
    idle(100);
    qrs_before = qrs_cnt;
    tri_pulse(50000, 6, 6);
    idle(10);
    check(qrs_cnt == qrs_before + 1, "strong peak detected after NPKI rise");
    $display("  Expected: 50000 >> THRI1=12407 ? confirmed");

    // ?? Summary ????????????????????????????????????????????????
    $display("\n=== SIMULATION COMPLETE ===");
    $display("  Total samples : %0d", sample_cnt);
    $display("  Total QRS det : %0d", qrs_cnt);
    $display("  Expected: 17");
    $display("  T2=1 T4=6 T5=5 T6=2 T7=0 T7-T8reset=1 T8noise=0 T8strong=1");
    check(qrs_cnt == 17, "total QRS count = 17");
    $finish;
  end

endmodule