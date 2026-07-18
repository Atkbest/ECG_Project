// tb_qrs_prescreener_v2.sv - syntax fixed (commas in sensitivity lists)
//
// (all original test cases, outputs, and monitoring preserved unchanged)
`timescale 1ns/1ps

module tb_qrs_prescreener_v2;

  // ?? Parameters ?????????????????????????????????????????????????????
  localparam int CLK_SLOW_HALF = 500;     // 1 MHz ? 1000 ns period
  localparam int EN_PERIOD     = 2778;    // 1 MHz / 360 Hz
  localparam int FS            = 360;
  localparam int WARMUP_SAMP   = 756;

  localparam int AMP_NORMAL = 50_000;
  localparam int AMP_LBBB   = 45_000;
  localparam int AMP_PVC    = 40_000;
  localparam int AMP_PACED  = 8_000;
  localparam int AMP_NOISE  = 3_000;
  localparam int AMP_AFL    = 35_000;

  localparam int RR_NSR_60  = 360;
  localparam int RR_NSR_75  = 288;
  localparam int RR_LBBB    = 400;
  localparam int RR_BRADY   = 432;
  localparam int RR_TACHY   = 200;
  localparam int RR_AFL     = 180;
  localparam int RR_VT      = 300;
  localparam int QRS_WIDTH  = 20;

  logic        clk_slow;
  logic        rst;
  logic        en_slow;
  logic [20:0] qrs_in;
  logic        qrs_det;
  logic [15:0] rr_interval;
  logic [1:0]  rr_state;
  logic        rr_valid;

  // ?? Clock generation ???????????????????????????????????????????????
  initial clk_slow = 1'b0;
  always #CLK_SLOW_HALF clk_slow = ~clk_slow;

  // ?? Sample-enable strobe generation (FIXED: comma sensitivity) ?????
  int en_counter;
  always_ff @(posedge clk_slow, posedge rst) begin
    if (rst) begin
      en_slow    <= 1'b0;
      en_counter <= 0;
    end else begin
      if (en_counter >= EN_PERIOD - 1) begin
        en_slow    <= 1'b1;
        en_counter <= 0;
      end else begin
        en_slow    <= 1'b0;
        en_counter <= en_counter + 1;
      end
    end
  end

  // ?? DUT instantiation ??????????????????????????????????????????????
  qrs_detect #(
    .FS           (FS),
    .REFRACT_SAMP (72),
    .TWP_SAMP     (130),
    .RR_INIT      (RR_NSR_60),
    .WARMUP_SAMP  (WARMUP_SAMP)
  ) u_qrs (
    .i_clk        (clk_slow),
    .i_rst        (rst),
    .i_en         (en_slow),
    .i_qrs_in     (qrs_in),
    .o_qrs_det    (qrs_det),
    .o_rr_interval(rr_interval)
  );

  rr_prescreener #(
    .BEATS     (8),
    .T_BRADY   (RR_NSR_60),
    .T_TACHY   (216),
    .MIN_RR    (200),
    .MAX_RR    (2000),
    .CV_Q      (10),
    .CV_THRESH (102)
  ) u_pre (
    .i_clk        (clk_slow),
    .i_rst        (rst),
    .i_rr_valid   (qrs_det),
    .i_rr_interval(rr_interval),
    .o_state      (rr_state),
    .o_valid      (rr_valid)
  );

  // ?? Helper tasks ???????????????????????????????????????????????????
  task automatic wait_strobes(input int n);
    for (int k = 0; k < n; k++) begin
      @(posedge clk_slow);
      while (!en_slow) @(posedge clk_slow);
    end
  endtask

  task automatic drive_qrs(input int amplitude);
    int half = QRS_WIDTH / 2;
    for (int i = 1; i <= half; i++) begin
      @(posedge clk_slow);
      while (!en_slow) @(posedge clk_slow);
      qrs_in <= 21'(amplitude * i / half);
    end
    for (int i = half-1; i >= 0; i--) begin
      @(posedge clk_slow);
      while (!en_slow) @(posedge clk_slow);
      qrs_in <= 21'(amplitude * i / half);
    end
    @(posedge clk_slow);
    while (!en_slow) @(posedge clk_slow);
    qrs_in <= 21'd0;
  endtask

  task automatic beat(input int rr, input int amp = AMP_NORMAL);
    int idle = rr - QRS_WIDTH;
    if (idle > 0) wait_strobes(idle);
    drive_qrs(amp);
  endtask

  task automatic noise_burst(input int n_strobes, input int amp = AMP_NOISE);
    for (int k = 0; k < n_strobes; k++) begin
      @(posedge clk_slow);
      while (!en_slow) @(posedge clk_slow);
      qrs_in <= 21'(amp);
    end
    @(posedge clk_slow);
    while (!en_slow) @(posedge clk_slow);
    qrs_in <= 21'd0;
  endtask

  // ?? Monitor ????????????????????????????????????????????????????????
  int total_qrs     = 0;
  int total_beats   = 0;
  int susp_cnt      = 0;
  int normal_cnt    = 0;
  int brady_cnt     = 0;
  int tachy_cnt     = 0;

  always_ff @(posedge clk_slow) begin
    if (en_slow && qrs_det) begin
      total_qrs++;
      $display("[QRS  #%0d] t=%0t  RR=%0d  HR=%0d bpm",
               total_qrs, $time, rr_interval,
               (rr_interval > 0) ? (60 * FS / rr_interval) : 0);
    end
    if (rr_valid) begin
      total_beats++;
      case (rr_state)
        2'b00: begin normal_cnt++; $display("[PRE  #%0d] NORMAL",      total_beats); end
        2'b01: begin brady_cnt++;  $display("[PRE  #%0d] BRADY",       total_beats); end
        2'b10: begin tachy_cnt++;  $display("[PRE  #%0d] TACHY",       total_beats); end
        2'b11: begin susp_cnt++;   $display("[PRE  #%0d] SUSPICIOUS",  total_beats); end
      endcase
    end
  end
  
  // ?? Test body ??????????????????????????????????????????????????????
  initial begin
    int det_before;
    $dumpfile("tb_qrs_prescreener_v2.vcd");
    $dumpvars(0, tb_qrs_prescreener_v2);

    rst    = 1'b1;
    qrs_in = 21'd0;
    repeat (20) @(posedge clk_slow);
    @(posedge clk_slow) rst = 1'b0;
    $display("\n[RESET released at t=%0t]\n", $time);

    // warm-up + flush
    $display("??????????????????????????????????????????????????");
    $display("WARM-UP + FLUSH (%0d samples + 12 normal beats)", WARMUP_SAMP);
    wait_strobes(WARMUP_SAMP);
    for (int i = 0; i < 12; i++) beat(RR_NSR_60);
    wait_strobes(50);
    $display("Warm-up complete.  Detected QRS so far: %0d\n", total_qrs);

    // TEST 1 - Record 100
    $display("??????????????????????????????????????????????????");
    $display("TEST 1: Record 100 - NSR 75 bpm + isolated PVC");
    for (int i = 0; i < 8; i++) beat(RR_NSR_75);
    $display("  [injecting PVC: RR=220 then compensatory RR=356]");
    beat(220, AMP_PVC);
    beat(356, AMP_NORMAL);
    beat(RR_NSR_75);
    for (int i = 0; i < 8; i++) beat(RR_NSR_75);
    wait_strobes(100);
    $display("  Test 1 done.  Beats classified: %0d  SUSP: %0d  NORMAL: %0d\n",
             total_beats, susp_cnt, normal_cnt);

    // TEST 2 - Record 109
    $display("??????????????????????????????????????????????????");
    $display("TEST 2: Record 109 - LBBB (RR=400) + rare PVC");
    susp_cnt = 0; normal_cnt = 0; brady_cnt = 0; tachy_cnt = 0;
    for (int i = 0; i < 8; i++) beat(RR_LBBB, AMP_LBBB);
    $display("  [injecting rare PVC: RR=300 then compensatory RR=500]");
    beat(300, AMP_PVC);
    beat(500, AMP_LBBB);
    for (int i = 0; i < 8; i++) beat(RR_LBBB, AMP_LBBB);
    wait_strobes(100);
    $display("  Test 2 done.  SUSP: %0d  NORMAL: %0d", susp_cnt, normal_cnt);
    $display("  NOTE: %0d SUSPICIOUS expected (known limitation: CV < 0.1)\n", 0);

    // TEST 3 - Record 232
    $display("??????????????????????????????????????????????????");
    $display("TEST 3: Record 232 - Atrial flutter (RR=180) + 4:1 blocks");
    susp_cnt = 0; normal_cnt = 0; brady_cnt = 0; tachy_cnt = 0;
    for (int i = 0; i < 12; i++) beat(RR_AFL, AMP_AFL);
    $display("  [4:1 block episode: RR=360]");
    for (int i = 0; i < 4; i++) beat(360, AMP_AFL);
    for (int i = 0; i < 8; i++) beat(RR_AFL, AMP_AFL);
    wait_strobes(100);
    $display("  Test 3 done.  TACHY: %0d  SUSP: %0d  NORMAL: %0d\n",
             tachy_cnt, susp_cnt, normal_cnt);

    // TEST 4 - Record 207
    $display("??????????????????????????????????????????????????");
    $display("TEST 4: Record 207 - paced VT (low amplitude)");
    susp_cnt = 0; normal_cnt = 0; brady_cnt = 0; tachy_cnt = 0;
    det_before = total_qrs;
    for (int i = 0; i < 8; i++) beat(RR_VT);
    $display("  [paced beats start (AMP=%0d, below squarer gate)]", AMP_PACED);
    for (int i = 0; i < 12; i++) beat(RR_VT, AMP_PACED);
    wait_strobes(500);
    $display("  Paced segment: %0d QRS detected (expected ~0-2 via searchback)",
             total_qrs - det_before - 8);
    $display("  Test 4 done.  SUSP: %0d  BRADY: %0d\n", susp_cnt, brady_cnt);

    // TEST 5 - Record 210
    $display("??????????????????????????????????????????????????");
    $display("TEST 5: Record 210 - LBBB at 90 bpm (RR=240), T-wave blanking overlap");
    susp_cnt = 0; normal_cnt = 0;
    det_before = total_qrs;
    for (int i = 0; i < 8; i++) beat(RR_NSR_60, AMP_LBBB);
    $display("  [LBBB at RR=240, 90 bpm]");
    for (int i = 0; i < 12; i++) beat(240, AMP_LBBB);
    wait_strobes(100);
    $display("  Detected %0d of 12 LBBB beats at elevated HR",
             total_qrs - det_before - 8);
    $display("  (misses indicate T-wave blanking interference)\n");

    // TEST 6 - NPKI decay after noise burst
    $display("??????????????????????????????????????????????????");
    $display("TEST 6: NPKI decay after noise burst");
    for (int i = 0; i < 6; i++) beat(RR_NSR_60);
    wait_strobes(50);
    $display("  [noise burst: 200 sub-threshold samples]");
    noise_burst(200, AMP_NOISE);
    $display("  [silence for 504 strobes ? 1.4 s - NPKI should decay]");
    wait_strobes(504);
    det_before = total_qrs;
    $display("  [normal QRS after decay]");
    beat(RR_NSR_60);
    wait_strobes(50);
    $display("  QRS after silence detected: %0s",
             (total_qrs > det_before) ? "YES ?" : "NO ? (NPKI too high)");

    // TEST 7 - Bradycardia
    $display("??????????????????????????????????????????????????");
    $display("TEST 7: Sustained bradycardia (RR=432, 50 bpm)");
    susp_cnt = 0; brady_cnt = 0;
    for (int i = 0; i < 12; i++) beat(RR_BRADY);
    wait_strobes(100);
    $display("  BRADY: %0d  SUSP: %0d  (expected all BRADY)\n", brady_cnt, susp_cnt);

    // TEST 8 - Tachycardia
    $display("??????????????????????????????????????????????????");
    $display("TEST 8: Sustained tachycardia (RR=200, 108 bpm)");
    susp_cnt = 0; tachy_cnt = 0;
    for (int i = 0; i < 12; i++) beat(RR_TACHY);
    wait_strobes(100);
    $display("  TACHY: %0d  SUSP: %0d  (expected all TACHY)\n", tachy_cnt, susp_cnt);

    // TEST 9 - Warm-up boundary
    $display("??????????????????????????????????????????????????");
    $display("TEST 9: Warm-up boundary regression");
    rst = 1'b1;
    qrs_in = 21'd0;
    repeat (20) @(posedge clk_slow);
    @(posedge clk_slow) rst = 1'b0;
    det_before = 0; total_qrs = 0;
    $display("  [2 QRS beats during warm-up - must NOT be detected]");
    for (int i = 0; i < 2; i++) beat(RR_NSR_60);
    wait_strobes(36); // remaining warm-up samples
    $display("  [warm-up complete - next QRS should be detected]");
    beat(RR_NSR_60);
    wait_strobes(50);
    $display("  Detections during warm-up: %0d (expected 0)", total_qrs - det_before);
    for (int i = 0; i < 4; i++) beat(RR_NSR_60);
    wait_strobes(100);
    $display("  Detections after warm-up: %0d (expected 4)\n", total_qrs - det_before);

    // TEST 10 - Searchback
    $display("??????????????????????????????????????????????????");
    $display("TEST 10: Searchback - missed beat recovery");
    rst = 1'b1;
    qrs_in = 21'd0;
    repeat (20) @(posedge clk_slow);
    @(posedge clk_slow) rst = 1'b0;
    total_qrs = 0;
    wait_strobes(WARMUP_SAMP);
    for (int i = 0; i < 10; i++) beat(RR_NSR_60);
    $display("  [gap: 3× RR without detection - searchback should trigger]");
    wait_strobes(3 * RR_NSR_60);
    det_before = total_qrs;
    beat(RR_NSR_60, AMP_NORMAL / 2);
    wait_strobes(100);
    $display("  Searchback detection: %0s",
             (total_qrs > det_before) ? "YES ?" : "NO ?");

    $display("\n??????????????????????????????????????????????????");
    $display("SIMULATION COMPLETE");
    $display("??????????????????????????????????????????????????\n");
    $finish;
  end

  initial begin
    #(500_000_000);
    $display("TIMEOUT: simulation did not complete");
    $finish;
  end

endmodule