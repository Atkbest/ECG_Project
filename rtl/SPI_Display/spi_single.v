`timescale 1ns / 1ps
//=============================================================================
// Standard Single-SPI Display Shifter (Verilog-2001)
//
// Streams 16-bit pixel words (RGB565) onto a 1-wire SPI bus (mosi)
// using an AXI-Stream style handshake (tx_valid / tx_ready).
//
// SPI Mode 0: CPOL=0, CPHA=0
//   - Data driven on falling edge of SCK
//   - Data sampled by ST7789 on rising edge of SCK
//   - MSB first
//
// Zero-gap streaming: tx_ready asserted one bit early (bit_cnt==14)
// so the next word can be latched without any SCK gap between words.
//=============================================================================
module spi_single (
    input  wire         clk,
    input  wire         rst_n,

    // AXI-Stream style handshake
    input  wire [15:0]  tx_data,
    input  wire         tx_valid,
    output reg          tx_ready,

    // Physical SPI pins
    output reg          sck,
    output reg          mosi
);

    // FSM state encoding
    localparam IDLE  = 1'b0;
    localparam SHIFT = 1'b1;

    reg        state;
    reg [3:0]  bit_cnt;
    reg [15:0] shift_reg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= IDLE;
            sck       <= 1'b0;
            mosi      <= 1'b0;
            tx_ready  <= 1'b1;
            bit_cnt   <= 4'd0;
            shift_reg <= 16'd0;
        end else begin
            case (state)

                IDLE: begin
                    sck <= 1'b0;

                    if (tx_valid && tx_ready) begin
                        // Latch word - first bit driven on first falling
                        // edge inside SHIFT, not here
                        state     <= SHIFT;
                        tx_ready  <= 1'b0;
                        bit_cnt   <= 4'd0;
                        shift_reg <= tx_data;
                    end
                end

                SHIFT: begin
                    sck <= ~sck;

                    if (sck == 1'b0) begin
                        // Rising edge (sck 0?1): ST7789 samples mosi
                        // Nothing to do here - data was set on falling edge
                    end else begin
                        // Falling edge (sck 1?0): drive next bit MSB first
                        mosi <= shift_reg[15];

                        if (bit_cnt == 4'd15) begin
                            // Last bit driven - word complete
                            if (tx_valid) begin
                                // Zero-gap: immediately latch next word
                                shift_reg <= tx_data;
                                bit_cnt   <= 4'd0;
                                // tx_ready stays low - consuming tx_data now
                            end else begin
                                // No more data - return to IDLE
                                state    <= IDLE;
                                tx_ready <= 1'b1;
                            end
                        end else begin
                            bit_cnt   <= bit_cnt + 4'd1;
                            shift_reg <= {shift_reg[14:0], 1'b0};

                            // Look-ahead: assert ready one bit early
                            // so upstream can present next word in time
                            if (bit_cnt == 4'd14) begin
                                tx_ready <= 1'b1;
                            end
                        end
                    end
                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule