module rr_prescreener #(
  parameter int BEATS     = 8,
  parameter int T_BRADY   = 360,
  parameter int T_TACHY   = 216,
  parameter int MIN_RR    = 200,
  parameter int MAX_RR    = 2000,
  parameter int CV_Q      = 10,
  // CORRECTED from 102 to 82.
  // RTL computes MAD-based CV; Python model used STD-based CV.
  // For Gaussian: MAD  0.7979  STD.
  // Equivalent MAD threshold at 10% STD CV:
  //   0.10  0.7979  2^10 = 81.7  ?  82
  // Using 102 (= 0.10  1024) assumed MAD = STD, causing ~25% under-detection
  // of arrhythmic beats (misclassification rate 9.9% vs 3.5% expected).
  parameter int CV_THRESH = 82
)(
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_restore,
  input  logic [15:0] i_rr_queue [0:BEATS-1],
  input  logic [3:0]  i_fill_cnt,
  output logic [15:0] o_rr_queue [0:BEATS-1],
  output logic [3:0]  o_fill_cnt,
  input  logic        i_rr_valid,
  input  logic [15:0] i_rr_interval,
  output logic [1:0]  o_state,
  output logic        o_valid
);

  // -- Shift-register FIFO ----------------------------------------------
  logic [15:0] rr_queue [0:BEATS-1];
  logic [3:0]  fill_cnt;

  assign o_rr_queue = rr_queue;
  assign o_fill_cnt = fill_cnt;

  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      fill_cnt <= 4'd0;
      for (int i = 0; i < BEATS; i++) rr_queue[i] <= 16'd0;
    end else if (i_restore) begin
      fill_cnt <= i_fill_cnt;
      for (int i = 0; i < BEATS; i++) rr_queue[i] <= i_rr_queue[i];
    end else if (i_rr_valid) begin
      for (int i = 0; i < BEATS-1; i++)
        rr_queue[i] <= rr_queue[i+1];
      rr_queue[BEATS-1] <= i_rr_interval;
      if (fill_cnt < BEATS) fill_cnt <= fill_cnt + 4'd1;
    end
  end

  wire buffer_ready = (int'(fill_cnt) >= 4);

  // -- Median via Batcher Odd-Even Merge Sort ----------------------------
  // Replaces bubble sort. For 8 elements: 19 compare-swaps in 6 stages
  // vs 28 for bubble sort. Synthesis tools implement each stage as a
  // fully parallel layer of muxes - no sequential dependency between
  // comparators within the same stage.
  //
  // Unused slots are padded with 16'hFFFF (sentinel max) so they always
  // sort to the tail. Median extracted from the n valid elements only.
  //
  // Return value: average of two middle elements (correct even-n median).
  //   For n=4: (s[1]+s[2])>>1    For n=8: (s[3]+s[4])>>1
  //   General: (s[(n-1)/2]+s[n/2])>>1  - exact for odd n (both indices equal).
  function automatic [15:0] compute_median(
    input int           n,
    input logic [15:0]  q[0:BEATS-1]
  );
    logic [15:0] s[0:7];
    logic [15:0] t;
    int          start;

    start = BEATS - n;

    // Load valid window; pad unused with max sentinel
    for (int i = 0; i < 8; i++)
      s[i] = (i < n) ? q[start + i] : 16'hFFFF;

    // -- Batcher odd-even merge sort, 8-element network --------------
    // Stage 1: sort adjacent pairs
    if (s[0]>s[1]) begin t=s[0]; s[0]=s[1]; s[1]=t; end
    if (s[2]>s[3]) begin t=s[2]; s[2]=s[3]; s[3]=t; end
    if (s[4]>s[5]) begin t=s[4]; s[4]=s[5]; s[5]=t; end
    if (s[6]>s[7]) begin t=s[6]; s[6]=s[7]; s[7]=t; end
    // Stage 2
    if (s[0]>s[2]) begin t=s[0]; s[0]=s[2]; s[2]=t; end
    if (s[1]>s[3]) begin t=s[1]; s[1]=s[3]; s[3]=t; end
    if (s[4]>s[6]) begin t=s[4]; s[4]=s[6]; s[6]=t; end
    if (s[5]>s[7]) begin t=s[5]; s[5]=s[7]; s[7]=t; end
    // Stage 3
    if (s[1]>s[2]) begin t=s[1]; s[1]=s[2]; s[2]=t; end
    if (s[5]>s[6]) begin t=s[5]; s[5]=s[6]; s[6]=t; end
    // Stage 4: merge the two halves
    if (s[0]>s[4]) begin t=s[0]; s[0]=s[4]; s[4]=t; end
    if (s[1]>s[5]) begin t=s[1]; s[1]=s[5]; s[5]=t; end
    if (s[2]>s[6]) begin t=s[2]; s[2]=s[6]; s[6]=t; end
    if (s[3]>s[7]) begin t=s[3]; s[3]=s[7]; s[7]=t; end
    // Stage 5
    if (s[2]>s[4]) begin t=s[2]; s[2]=s[4]; s[4]=t; end
    if (s[3]>s[5]) begin t=s[3]; s[3]=s[5]; s[5]=t; end
    // Stage 6: final cleanup
    if (s[1]>s[2]) begin t=s[1]; s[1]=s[2]; s[2]=t; end
    if (s[3]>s[4]) begin t=s[3]; s[3]=s[4]; s[4]=t; end
    if (s[5]>s[6]) begin t=s[5]; s[5]=s[6]; s[6]=t; end

    // Two-element average median: correct for even n, identity for odd n.
    // Use {1'b0,...} zero-extension to prevent 16-bit overflow.
    return 16'(({1'b0, s[(n-1)/2]} + {1'b0, s[n/2]}) >> 1);
  endfunction

  // -- Combinational classification -------------------------------------
  logic [15:0] median;
  logic [22:0] sum_abs_dev;
  logic        irregular;
  logic        any_too_short, any_too_long;
  logic        rate_brady, rate_tachy;

  always_comb begin
    int          n;
    int          start;
    logic [47:0] cv_left, cv_right;
    logic [16:0] diff;

    n = int'(fill_cnt);

    median = compute_median(n, rr_queue);

    sum_abs_dev   = 23'd0;
    any_too_short = 1'b0;
    any_too_long  = 1'b0;
    start         = BEATS - n;

    for (int i = 0; i < BEATS; i++) begin
      if (i < n) begin
        diff = {1'b0, rr_queue[start + i]} - {1'b0, median};
        sum_abs_dev += diff[16] ? {7'd0, (~diff[15:0] + 16'd1)}
                                : {7'd0,   diff[15:0]};
        if (rr_queue[start + i] < MIN_RR) any_too_short = 1'b1;
        if (rr_queue[start + i] > MAX_RR) any_too_long  = 1'b1;
      end
    end

    // CV check: MAD/median > CV_THRESH/2^CV_Q
    // Rearranged to avoid division:
    //   sum_abs_dev  2^CV_Q  >  n  median  CV_THRESH
    // With CV_THRESH=82: threshold  8.0% MAD/median  10% STD/median
    cv_left  = 48'(sum_abs_dev) << CV_Q;
    cv_right = 48'(n) * 48'(median) * 48'(CV_THRESH);
    irregular = (median == 16'd0) ? 1'b0 : (cv_left > cv_right);

    rate_brady = (median > 16'(T_BRADY));
    rate_tachy = (median < 16'(T_TACHY)) && (median != 16'd0);
  end

  // -- Output register --------------------------------------------------
  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      o_state <= 2'b00;
      o_valid <= 1'b0;
    end else begin
      o_valid <= 1'b0;
      if (i_rr_valid && buffer_ready) begin
        o_valid <= 1'b1;
        if (any_too_short || any_too_long || irregular)
          o_state <= 2'b11;   // SUSPICIOUS
        else if (rate_brady)
          o_state <= 2'b01;   // BRADY
        else if (rate_tachy)
          o_state <= 2'b10;   // TACHY
        else
          o_state <= 2'b00;   // NORMAL
      end
    end
  end

endmodule