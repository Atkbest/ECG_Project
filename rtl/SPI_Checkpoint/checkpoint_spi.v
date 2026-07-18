`timescale 1ns / 1ps
// ======================================================================
// checkpoint_spi.v
// NVM SPI Master (50 MHz)
//
// Converts 16-bit (or 8-bit) parallel requests from the FSM into 
// serial SPI Mode 0 waveforms. 
// Uses explicit CS_n control passed directly from the Checkpoint FSM.
// ======================================================================
module checkpoint_spi(
    input  wire        clk,           
    input  wire        rst_n,         
    // --- Checkpoint FSM Interface ---
    input  wire         i_nvm_cs_n,    // FSM explicitly controls CS framing
    input  wire         i_is_8bit,     // FSM dictates 8-bit or 16-bit shift
    input  wire         nvm_req,       
    input  wire  [15:0] nvm_data_tx,   
    output reg          nvm_ready,     // Pulses ONLY when shift is complete
    output reg   [15:0] nvm_data_rx,   
    output reg          nvm_rvalid,    
    // --- Physical SPI Pins (To External Flash) ---
    output reg          spi_sck,
    output reg          spi_mosi,
    input  wire          spi_miso,
    output wire          spi_cs_n
);
    // Replaces: typedef enum logic [1:0] {...} spi_state_t;
    parameter [1:0] SPI_IDLE    = 2'd0,
                     SPI_FALLING = 2'd1,
                     SPI_RISING  = 2'd2,
                     SPI_DONE    = 2'd3;

    reg [1:0] state;
    
    reg [15:0] shift_reg;
    reg [4:0]  bit_count; 
    // Directly pass the FSM's framing signal to the physical pin
    assign spi_cs_n = i_nvm_cs_n;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= SPI_IDLE;
            spi_sck     <= 1'b0;
            spi_mosi    <= 1'b0;
            nvm_ready   <= 1'b0;
            nvm_rvalid  <= 1'b0;
            shift_reg   <= 16'd0;
            bit_count   <= 5'd0;
            nvm_data_rx <= 16'd0;
        end else begin
            // Ensure ready and rvalid only pulse for a single cycle
            nvm_ready  <= 1'b0;
            nvm_rvalid <= 1'b0;
            case (state)
                SPI_IDLE: begin
                    spi_sck   <= 1'b0;
                    bit_count <= 5'd0;
                    
                    if (nvm_req) begin
                        shift_reg <= nvm_data_tx;
                        state     <= SPI_FALLING;
                    end
                end
                SPI_FALLING: begin
                    // SPI Mode 0: Data changes on falling edge
                    spi_sck  <= 1'b0;
                    spi_mosi <= i_is_8bit ? shift_reg[7] : shift_reg[15]; 
                    state    <= SPI_RISING;
                end
                SPI_RISING: begin
                    // SPI Mode 0: Data sampled on rising edge
                    spi_sck   <= 1'b1;
                    shift_reg <= {shift_reg[14:0], spi_miso}; 
                    bit_count <= bit_count + 5'd1;
                    if ((i_is_8bit && bit_count == 5'd7) || (!i_is_8bit && bit_count == 5'd15)) begin
                        state <= SPI_DONE; 
                    end else begin
                        state <= SPI_FALLING;
                    end
                end
                SPI_DONE: begin
                    spi_sck     <= 1'b0;
                    nvm_data_rx <= shift_reg; 
                    nvm_ready   <= 1'b1;  // FSM only sees ready AFTER shift is totally done
                    nvm_rvalid  <= 1'b1;      
                    state       <= SPI_IDLE;
                end
                
                default: state <= SPI_IDLE;
            endcase
        end
    end
endmodule