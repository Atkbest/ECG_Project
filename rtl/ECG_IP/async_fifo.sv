module b2g #(parameter B=4)(
  input [B-1:0] bin,
  output [B-1:0] gray
);
  assign gray=(bin>>1)^bin;
endmodule

module sync #(parameter B=4)(
  input [B-1:0] d,
  input clk,
  output reg [B-1:0] q
);
  reg [B-1:0] q1;
  always@(posedge clk) begin
    q1<=d;//first flop
    q<=q1;//second flop
  end
endmodule

module g2b #(parameter B=4)(
  input [B-1:0] gray,
  output [B-1:0] bin
);
  assign bin[B-1]=gray[B-1];
  genvar i;
  generate 
    for(i=B-2; i>=0; i=i-1) begin: loop
      assign bin[i]=bin[i+1]^gray[i];
    end
  endgenerate
endmodule


module async_fifo #(
  parameter WIDTH = 16,
  parameter DEPTH = 8
)(
  input  w_clk, r_clk,
  input  w_rst, r_rst,
  input  [WIDTH-1:0] w_data,
  input  w_en, r_en,
  output reg [WIDTH-1:0] r_data,
  output reg full, empty,
  output reg r_valid          // NEW: indicates r_data is valid
);

  localparam ADDR = $clog2(DEPTH);
  localparam PTR  = ADDR + 1;

  reg [PTR-1:0] r_ptr, w_ptr;
  wire [PTR-1:0] s_r_ptr, s_w_ptr;   // synchronized pointers
  wire [PTR-1:0] w1, r1, w2, r2;

  reg [WIDTH-1:0] fifo [0:DEPTH-1];

  // ----- Write pointer synchronization (to read clock domain) -----
  b2g #(.B(PTR)) f_b2g (.bin(w_ptr), .gray(w1));
  sync #(.B(PTR)) f_sync (.d(w1), .clk(r_clk), .q(w2));
  g2b #(.B(PTR)) f_g2b (.gray(w2), .bin(s_w_ptr));

  // ----- Read pointer synchronization (to write clock domain) -----
  b2g #(.B(PTR)) e_2g (.bin(r_ptr), .gray(r1));
  sync #(.B(PTR)) e_sync (.d(r1), .clk(w_clk), .q(r2));
  g2b #(.B(PTR)) e_g2b (.gray(r2), .bin(s_r_ptr));

  wire [PTR-1:0] w_ptr_next = w_ptr + 1'b1;
  wire [PTR-1:0] r_ptr_next = r_ptr + 1'b1;

  // ----- Registered full and empty (glitch-free) -----
  reg full_reg, empty_reg;

  always @(posedge w_clk or posedge w_rst) begin
    if (w_rst)
      full_reg <= 1'b0;
    else
      full_reg <= ((w_ptr_next[PTR-1] != s_r_ptr[PTR-1]) &&
                   (w_ptr_next[ADDR-1:0] == s_r_ptr[ADDR-1:0]));
  end

  always @(posedge r_clk or posedge r_rst) begin
    if (r_rst)
      empty_reg <= 1'b1;
    else
      empty_reg <= (r_ptr_next == s_w_ptr);
  end

  assign full  = full_reg;
  assign empty = empty_reg;

  // ----- Write logic -----
  always @(posedge w_clk or posedge w_rst) begin
    if (w_rst) begin
      w_ptr <= 0;
    end else if (~full_reg && w_en) begin
      fifo[w_ptr[ADDR-1:0]] <= w_data;
      w_ptr <= w_ptr_next;
    end
  end

  // ----- Read logic with r_valid -----
  always @(posedge r_clk or posedge r_rst) begin
    if (r_rst) begin
      r_ptr   <= 0;
      r_data  <= 0;
      r_valid <= 1'b0;
    end else begin
      r_valid <= ~empty_reg && r_en;
      if (~empty_reg && r_en) begin
        r_data <= fifo[r_ptr[ADDR-1:0]];
        r_ptr  <= r_ptr_next;
      end
    end
  end

endmodule