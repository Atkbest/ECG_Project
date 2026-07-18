module integrate #(
  parameter int WIN = 54
)(
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_en,
  input  logic        i_restore,
  input  logic [15:0] i_buffer [0:WIN-1],
  input  logic [20:0] i_acc,
  output logic [15:0] o_buffer [0:WIN-1],
  output logic [20:0] o_acc,
  input  logic [15:0] i_int_in,
  output logic [20:0] o_int_out     // 21 bits to prevent overflow
);

  logic [15:0] buffer [0:WIN-1];
  logic [$clog2(WIN)-1:0] ptr;
  logic [20:0] acc;                 // 21-bit accumulator

  assign o_buffer = buffer;
  assign o_acc = acc;

  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      for (int i = 0; i < WIN; i++) buffer[i] <= 16'd0;
      ptr   <= '0;
      acc   <= 21'd0;
    end else if (i_restore) begin
      buffer <= i_buffer;
      acc    <= i_acc;
      ptr    <= '0; // Since ptr isn't saved, reset it. The buffer represents the same circular state.
    end else if (i_en) begin
      acc         <= acc - {5'd0, buffer[ptr]} + {5'd0, i_int_in};
      buffer[ptr] <= i_int_in;
      ptr         <= (ptr == WIN-1) ? '0 : ptr + 1;
    end
  end

  assign o_int_out = acc;           // full 21-bit output
endmodule