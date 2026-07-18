
module ecg_output(
  input logic [15:0] i_bpf_out, i_rr_interval,
  input logic i_s_clk, i_f_clk, i_s_rst, i_f_rst,
  input logic i_qrs_detect, i_class_valid,
  input logic [1:0] i_rhythm_class, 
  output logic [15:0] o_bpf_out, o_rr_interval,
  output logic o_qrs_detect, o_class_valid,
  output logic [1:0] o_rhythm_class
    );
  
  //CDC Type A
  logic [15:0] bpf_ff1, bpf_ff2;

  always_ff @(posedge i_f_clk or posedge i_f_rst) begin
    if (i_f_rst) begin
      bpf_ff1 <= 16'd0;
      bpf_ff2 <= 16'd0;
    end else begin
      bpf_ff1 <= i_bpf_out;   // FF1: may be metastable for 1 cycle
      bpf_ff2 <= bpf_ff1;     // FF2: resolved, safe to use
    end
  end
  assign o_bpf_out = bpf_ff2; 
  
  
  //CDC Type C
  logic [15:0] rr_hold;
  logic [1:0]  cls_hold;

  always_ff @(posedge i_s_clk or posedge i_s_rst) begin
    if (i_s_rst) begin
      rr_hold  <= 16'd0;
      cls_hold <= 2'd0;
    end else begin
      if (i_qrs_detect)     rr_hold  <= i_rr_interval;  // FIX 4: gated
      if (i_class_valid) cls_hold <= i_rhythm_class;  // FIX 5: gated
    end
  end
  
  //CDC type B
  logic qrs_s1, qrs_s2, qrs_s3;
  logic cls_s1, cls_s2, cls_s3;

  always_ff @(posedge i_f_clk or posedge i_f_rst) begin
    if (i_f_rst) begin
      qrs_s1 <= 1'b0;  qrs_s2 <= 1'b0;  qrs_s3 <= 1'b0;
      cls_s1 <= 1'b0;  cls_s2 <= 1'b0;  cls_s3 <= 1'b0;
    end else begin
      // FIX 2: all three FFs now in fast domain
      qrs_s1 <= i_qrs_detect;      // FF1: may be metastable
      qrs_s2 <= qrs_s1;         // FF2: resolved
      qrs_s3 <= qrs_s2;         // FF3: delayed for edge detect

      // FIX 3: same for class_valid
      cls_s1 <= i_class_valid;
      cls_s2 <= cls_s1;
      cls_s3 <= cls_s2;
    end
  end
  
  logic rising_qrs, rising_cls;
  assign rising_qrs = qrs_s2 & ~qrs_s3;
  assign rising_cls = cls_s2 & ~cls_s3;
  
  
  
  //CDC type C
  always_ff @(posedge i_f_clk or posedge i_f_rst) begin
    if (i_f_rst) begin                // FIX 8: reset ALL outputs here
      o_qrs_detect   <= 1'b0;
      o_rr_interval  <= 16'd0;
      o_class_valid  <= 1'b0;
      o_rhythm_class <= 2'd0;
    end else begin
      o_qrs_detect  <= 1'b0;         // FIX 9: default inside else
      o_class_valid <= 1'b0;

      if (rising_qrs) begin
        o_qrs_detect  <= 1'b1;
        o_rr_interval <= rr_hold;    // stable ? 1µs: safe copy
      end

      if (rising_cls) begin
        o_class_valid  <= 1'b1;
        o_rhythm_class <= cls_hold;  // stable ? 1µs: safe copy
      end
    end
  end

endmodule