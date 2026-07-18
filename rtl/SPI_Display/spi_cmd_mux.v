`timescale 1ns / 1ps
//=============================================================================
// SPI Command Mux (Verilog-2001)
//
// Muxes two sources onto spi_single:
//
//   SOURCE 0 (priority): Firmware ST7789 init commands via axi4_lite
//                        DC=0, 8-bit command padded to {cmd, 8'h00}
//   SOURCE 1 (normal):   spi_framebuffer_reader pixel stream
//                        DC=1, 16-bit RGB565 pixels
//
// Command path (DC=0) has priority. Firmware must complete the full
// ST7789 init sequence and THEN set display_enable=1. After that,
// no more commands should be issued (mid-frame interruption is not
// supported cleanly).
//
// Fix applied: if(i_spi_ready) instead of if(o_spi_valid && i_spi_ready)
//   in MUX_CMD - o_spi_valid is registered so checking it in the same
//   cycle reads the pre-assignment value (NBA race condition).
//
// Padding: {cmd_latch, 8'h00} - 0x00 is safe for ST7789; sending 0xFF
//   could be interpreted as a parameter byte on commands that accept data.
//=============================================================================
module spi_cmd_mux (
    input  wire         clk,
    input  wire         rst_n,

    // From axi4_lite - firmware command path (DC=0)
    input  wire [7:0]   i_cmd_data,
    input  wire         i_cmd_valid,    // one-cycle strobe from AXI write
    output reg          o_cmd_busy,

    // From spi_framebuffer_reader - pixel stream (DC=1)
    input  wire [15:0]  i_fb_data,
    input  wire         i_fb_valid,
    output reg          o_fb_ready,
    input  wire         i_fb_dc,        // always 1 from framebuffer reader

    // To spi_single
    output reg  [15:0]  o_spi_data,
    output reg          o_spi_valid,
    input  wire         i_spi_ready,

    // To ST7789 DC pin
    output reg          o_disp_dc
);

    // FSM state encoding
    localparam MUX_IDLE = 2'b00;
    localparam MUX_CMD  = 2'b01;   // sending firmware command (DC=0)
    localparam MUX_FB   = 2'b10;   // passing through framebuffer pixels (DC=1)

    reg [1:0] state;
    reg [7:0] cmd_latch;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= MUX_IDLE;
            cmd_latch   <= 8'd0;
            o_cmd_busy  <= 1'b0;
            o_fb_ready  <= 1'b0;
            o_spi_data  <= 16'd0;
            o_spi_valid <= 1'b0;
            o_disp_dc   <= 1'b1;
        end else begin
            case (state)

                MUX_IDLE: begin
                    o_spi_valid <= 1'b0;
                    o_fb_ready  <= 1'b0;

                    if (i_cmd_valid) begin
                        // Command takes priority over framebuffer stream
                        cmd_latch  <= i_cmd_data;
                        o_cmd_busy <= 1'b1;
                        state      <= MUX_CMD;
                    end else if (i_fb_valid) begin
                        state <= MUX_FB;
                    end
                end

                MUX_CMD: begin
                    // DC=0 (command mode), pad 8-bit cmd to 16-bit word
                    o_disp_dc   <= 1'b0;
                    o_spi_data  <= {cmd_latch, 8'h00};
                    o_spi_valid <= 1'b1;
                    o_fb_ready  <= 1'b0;

                    // Use i_spi_ready directly - o_spi_valid is registered
                    // so reading it here would see the pre-assignment value
                    if (i_spi_ready) begin
                        o_spi_valid <= 1'b0;
                        o_cmd_busy  <= 1'b0;
                        o_disp_dc   <= 1'b1;   // restore to data mode
                        state       <= MUX_IDLE;
                    end
                end

                MUX_FB: begin
                    // Pass framebuffer stream straight through
                    o_disp_dc   <= i_fb_dc;     // always 1
                    o_spi_data  <= i_fb_data;
                    o_spi_valid <= i_fb_valid;
                    o_fb_ready  <= i_spi_ready;

                    if (!i_fb_valid) state <= MUX_IDLE;
                end

                default: state <= MUX_IDLE;

            endcase
        end
    end

endmodule