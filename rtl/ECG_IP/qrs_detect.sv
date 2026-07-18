

module qrs_detect #(
  parameter int FS           = 360,
  parameter int REFRACT_SAMP = 72,
  parameter int TWP_SAMP     = 130,
  parameter int RR_INIT      = 360,
  parameter int WARMUP_SAMP  = 756
)(
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_en,          // 360 Hz sample-enable strobe
  input  logic        i_restore,
  input  logic [22:0] i_spki,
  input  logic [22:0] i_npki,
  input  logic [15:0] i_rr_buf [0:7],
  input  logic [2:0]  i_rr_ptr,
  input  logic [19:0] i_rr_sum,
  input  logic [9:0]  i_warmup_cnt,
  input  logic [6:0]  i_refract_cnt,
  output logic [22:0] o_spki,
  output logic [22:0] o_npki,
  output logic [15:0] o_rr_buf [0:7],
  output logic [2:0]  o_rr_ptr,
  output logic [19:0] o_rr_sum,
  output logic [9:0]  o_warmup_cnt,
  output logic [6:0]  o_refract_cnt,
  input  logic [20:0] i_qrs_in,      // integrated envelope, 21-bit
  output logic        o_qrs_det,
  output logic [15:0] o_rr_interval
);

  localparam int WUBITS    = $clog2(WARMUP_SAMP + 1);   // 10
  localparam int BLANK_TOT = REFRACT_SAMP + TWP_SAMP;   // 202
  localparam int BLKBITS   = $clog2(BLANK_TOT + 1);     // 8

  // ?? 1. Peak detector ???????????????????????????????????????????????
  // Detects a falling edge on the integrated envelope (local maximum).
  logic [20:0] d1;
  logic        rising_d;

  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      d1       <= 21'd0;
      rising_d <= 1'b0;
    end else if (i_en) begin
      d1       <= i_qrs_in;
      rising_d <= (i_qrs_in > d1);
    end
  end

  logic        peak_det;
  logic [20:0] peak_val;
  assign peak_det = rising_d && (i_qrs_in <= d1);
  assign peak_val = d1;

  // ?? 2. Warm-up gate ????????????????????????????????????????????????
  logic [WUBITS-1:0] warmup_cnt;
  logic              warmed_up;
  assign warmed_up = (warmup_cnt == WUBITS'(WARMUP_SAMP));

  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst)                        warmup_cnt <= '0;
    else if (i_restore)               warmup_cnt <= i_warmup_cnt;
    else if (i_en && !warmed_up)      warmup_cnt <= warmup_cnt + 1;
  end

  // ?? 3. Blanking counter (refractory + T-wave protection) ??????????
  // blank_cnt = BLANK_TOT (202) on QRS detection, decrements every i_en.
  // in_refract: blank_cnt > TWP_SAMP (72 samples of absolute refractory).
  // in_twp    : blank_cnt > 0 and not in_refract (130 samples of T-wave zone).
  logic [BLKBITS-1:0] blank_cnt;
  logic               in_refract, in_twp;
  assign in_refract = (blank_cnt > BLKBITS'(TWP_SAMP));
  assign in_twp     = (blank_cnt != '0) && !in_refract;

  // ?? 4. Adaptive thresholds ?????????????????????????????????????????
  // SPKI, NPKI: 23-bit signal and noise peak estimates (EMA, alpha=1/8).
  // THRI1  = NPKI + (SPKI - NPKI)/4  (primary threshold)
  // THRI2  = THRI1 / 2               (searchback threshold)
  // THRI_TWP = 1.5 * THRI1           (T-wave protection threshold)
  logic [22:0] SPKI, NPKI;
  logic [22:0] THRI1, THRI2, THRI_TWP;

  assign THRI1    = (SPKI >= NPKI) ? NPKI + ((SPKI - NPKI) >>> 2) : NPKI;
  assign THRI2    = THRI1 >>> 1;
  assign THRI_TWP = THRI1 + (THRI1 >>> 1);

  // ?? 5. RR tracking ????????????????????????????????????????????????
  logic [15:0] rr_cnt;
  logic [15:0] rr_buf [0:7];
  logic [19:0] rr_sum;           // max 8*65535 = 524280 < 2^20
  logic [15:0] rr_avg;
  logic [2:0]  rr_ptr;

  // rr_avg = rr_sum / 8: bits [18:3] of rr_sum give the 16-bit quotient.
  // (rr_sum is 20 bits; >>3 gives 17 bits; [16:0] fits in 16 bits since
  //  max avg = 65535.)
  assign rr_avg = rr_sum[18:3];

  // ?? 6. Decision logic ??????????????????????????????????????????????
  logic [16:0] rr_miss_lim;
  assign rr_miss_lim = {1'b0, rr_avg} << 1;   // 2 * rr_avg

  logic searchback;
  assign searchback = warmed_up
                   && ({1'b0, rr_cnt} > rr_miss_lim)
                   && (rr_avg != 16'd0);

  // Compare peak_val (21-bit) against thresholds (23-bit).
  // Zero-extend peak_val to 23 bits for a clean comparison.
  logic [22:0] pv23;
  assign pv23 = {2'b00, peak_val};

  logic above_primary, above_sb;
  assign above_primary = in_twp ? (pv23 > THRI_TWP) : (pv23 > THRI1);
  assign above_sb      = searchback && (pv23 > THRI2);

  logic qrs_confirmed;
  assign qrs_confirmed = warmed_up
                      && peak_det
                      && !in_refract
                      && (above_primary || above_sb);

  // ?? 7. RR counter ?????????????????????????????????????????????????
  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      rr_cnt <= 16'd0;
    end else if (i_en) begin
      if (qrs_confirmed)
        rr_cnt <= 16'd0;
      else if (rr_cnt != 16'hFFFF)
        rr_cnt <= rr_cnt + 16'd1;
    end
  end

  // ?? 8. Main update block ??????????????????????????????????????????
  // Runs on every i_en strobe (360 Hz effective rate).
  //
  // EMA update for peak_val (21-bit) into SPKI/NPKI (23-bit):
  //   new_SPKI = SPKI - SPKI/8 + peak_val/8
  //            = SPKI - (SPKI>>>3) + (23-bit peak_val>>>3)
  //   The >>>3 of a 21-bit value keeps 21 bits; zero-extend to 23 bits
  //   before adding to avoid tool-dependent truncation.
  //
  // NPKI idle decay (paper Eq. 8):
  //   NPKI <- NPKI - NPKI/512   (once per i_en strobe = 360 Hz)
  //   Time constant: 512/360 ? 1.42 s.
  //   CRITICAL: gate enable is `i_en AND NOT in_refract AND NOT peak_det`.
  //   This is already satisfied by being inside `else if (i_en)` and
  //   the else-if chain that only reaches the decay branch when
  //   !(peak_det && !in_refract).
  // -- Output assignments for state export --
  assign o_spki = SPKI;
  assign o_npki = NPKI;
  assign o_rr_buf = rr_buf;
  assign o_rr_ptr = rr_ptr;
  assign o_rr_sum = rr_sum;
  assign o_warmup_cnt = warmup_cnt;
  assign o_refract_cnt = blank_cnt;

  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      o_qrs_det     <= 1'b0;
      o_rr_interval <= 16'd0;
      SPKI          <= 23'd0;
      NPKI          <= 23'd0;
      rr_ptr        <= 3'd0;
      rr_sum        <= 20'(RR_INIT) * 20'd8;
      for (int i = 0; i < 8; i++) rr_buf[i] <= 16'(RR_INIT);
      blank_cnt     <= '0;

    end else if (i_restore) begin
      SPKI          <= i_spki;
      NPKI          <= i_npki;
      for (int i = 0; i < 8; i++) rr_buf[i] <= i_rr_buf[i];
      rr_ptr        <= i_rr_ptr;
      rr_sum        <= i_rr_sum;
      blank_cnt     <= i_refract_cnt;
      // warmup_cnt is updated in another always_ff block
      
    end else if (i_en) begin

      o_qrs_det <= 1'b0;

      // Blanking counter update
      if (qrs_confirmed)
        blank_cnt <= BLKBITS'(BLANK_TOT);
      else if (blank_cnt != '0)
        blank_cnt <= blank_cnt - 1;

      // Peak classification
      if (peak_det && !in_refract) begin

        if (above_primary || above_sb) begin
          // ?? Signal peak: update SPKI ?????????????????????????????
          // EMA: SPKI = SPKI * (1 - 1/8) + peak_val * (1/8)
          // Zero-extend 21-bit peak_val to 23 bits, then shift right 3.
          // This gives an unambiguous 23-bit peak_val/8 operand.
          SPKI <= SPKI - (SPKI >>> 3)
                + ({2'b00, peak_val} >>> 3);

          if (warmed_up) begin
            o_qrs_det     <= 1'b1;
            o_rr_interval <= rr_cnt;
            // Update circular RR buffer and running sum
            rr_sum        <= rr_sum
                           - {4'd0, rr_buf[rr_ptr]}
                           + {4'd0, rr_cnt};
            rr_buf[rr_ptr]<= rr_cnt;
            rr_ptr        <= rr_ptr + 3'd1;
          end

        end else begin
          // ?? Noise peak: update NPKI ??????????????????????????????
          NPKI <= NPKI - (NPKI >>> 3)
                + ({2'b00, peak_val} >>> 3);
        end

      end else begin
        // ?? No peak outside refractory: idle NPKI decay ???????????
        // Fires once per i_en strobe (360 Hz), NOT every 1 MHz clock.
        // This preserves the 1.42 s time constant from paper Eq. 8.
        if (!in_refract && NPKI != 23'd0)
          NPKI <= NPKI - (NPKI >>> 9);
      end

    end  // i_en
  end

endmodule