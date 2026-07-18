`timescale 1ns / 1ps
//=============================================================================
// SPI Framebuffer Reader (Verilog-2001)
//
// Reads pixels sequentially from a dual-port BRAM framebuffer and streams
// them to the SPI shifter using an AXI-Stream style handshake
// (spi_tx_valid / spi_tx_ready).
//
// Timing model: BRAM has 1-cycle read latency (address on cycle N,
// bram_rdata valid on cycle N+1). ST_WAIT handles this latency.
//
// i_enable: hold low during ST7789 init sequence. Framebuffer stays idle
//           (CS high) until firmware sets this high after init completes.
//=============================================================================
module spi_framebuffer_reader #(
    parameter PIXEL_COUNT = 57600   // 240x240
)(
    input  wire         clk,
    input  wire         rst_n,

    // BRAM interface (read-only, Port B)
    output reg  [31:0]  bram_addr,
    input  wire [15:0]  bram_rdata,

    // Display control pins
    output reg          disp_cs_n,
    output reg          disp_dc,

    // AXI-Stream to spi_single
    output reg  [15:0]  spi_tx_data,
    output reg          spi_tx_valid,
    input  wire         spi_tx_ready,

    // Enable: firmware sets high after ST7789 init is complete
    input  wire         i_enable
);

    // FSM state encoding (replaces typedef enum)
    localparam ST_INIT   = 2'd0;
    localparam ST_FETCH  = 2'd1;
    localparam ST_WAIT   = 2'd2;
    localparam ST_STREAM = 2'd3;

    reg [1:0]  state;
    reg [16:0] pixel_counter;   // 17 bits for PIXEL_COUNT up to 131071

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= ST_INIT;
            bram_addr     <= 32'd0;
            pixel_counter <= 17'd0;
            disp_cs_n     <= 1'b1;
            disp_dc       <= 1'b1;
            spi_tx_valid  <= 1'b0;
            spi_tx_data   <= 16'd0;
        end else begin
            case (state)

                ST_INIT: begin
                    // Hold CS high and stay idle until firmware enables streaming
                    disp_cs_n     <= 1'b1;
                    disp_dc       <= 1'b1;
                    bram_addr     <= 32'd0;
                    pixel_counter <= 17'd0;
                    spi_tx_valid  <= 1'b0;

                    if (i_enable) begin
                        disp_cs_n <= 1'b0;   // assert CS - frame starting
                        state     <= ST_FETCH;
                    end
                end

                ST_FETCH: begin
                    // bram_addr valid this cycle; BRAM returns data next cycle
                    state <= ST_WAIT;
                end

                ST_WAIT: begin
                    // bram_rdata now valid - latch and present to SPI
                    spi_tx_data  <= bram_rdata;
                    spi_tx_valid <= 1'b1;
                    state        <= ST_STREAM;
                end

                ST_STREAM: begin
                    if (spi_tx_valid && spi_tx_ready) begin
                        spi_tx_valid <= 1'b0;

                        if (pixel_counter == PIXEL_COUNT - 1) begin
                            // Frame complete - deselect and return to ST_INIT
                            // i_enable re-checked in ST_INIT each frame
                            disp_cs_n     <= 1'b1;
                            pixel_counter <= 17'd0;
                            bram_addr     <= 32'd0;
                            state         <= ST_INIT;
                        end else begin
                            pixel_counter <= pixel_counter + 17'd1;
                            bram_addr     <= bram_addr + 32'd1;
                            state         <= ST_FETCH;
                        end
                    end
                    // else: hold spi_tx_valid high, wait for spi_single
                end

                default: state <= ST_INIT;

            endcase
        end
    end

endmodule