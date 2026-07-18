`timescale 1ns / 1ps

module clk_div_50 (
    input  wire clk_50mhz_in, // Fast clock from board
    input  wire reset,         // Active high reset
    output reg  clk_1mhz_out   // Slow clock for ECG pipeline
);

    // To divide 50 MHz down to 1 MHz, we divide by 50.
    // We toggle the output every 25 clock cycles.
    reg [5:0] counter = 0;

    always @(posedge clk_50mhz_in or posedge reset) begin
        if (reset) begin
            counter <= 0;
            clk_1mhz_out <= 0;
        end else begin
            if (counter == 24) begin
                counter <= 0;
                clk_1mhz_out <= ~clk_1mhz_out; // Toggle output
            end else begin
                counter <= counter + 1;
            end
        end
    end
    
endmodule