`timescale 1ns / 1ps
// ======================================================================
// checkpoint_ctrl.sv
// NOR Flash (W25Q64) support: sector erase before page program
//
// Checkpoint FSM sequence:
//   FSM_IDLE
//   ? FSM_CP_WREN        (0x06 WREN before erase)
//   ? FSM_CP_DESELECT    (CS high to latch WREN)
//   ? FSM_CP_ERASE       (0x20 + 24-bit addr 0x000000)
//   ? FSM_CP_ERASE_DESEL (CS high to execute erase)
//   ? FSM_CP_ERASE_WAIT  (poll 0x05 RDSR1, wait WIP=0)
//   ? FSM_CP_WREN2       (0x06 second WREN before page program)
//   ? FSM_CP_DESEL2      (CS high to latch WREN)
//   ? FSM_CP_CMD         (0x02 + 24-bit addr)
//   ? FSM_CHECKPOINT     (stream 93 × 16-bit words)
//   ? FSM_IDLE
//
// IMPORTANT - pre-erase strategy:
//   W25Q64 sector erase takes 30-400 ms. At power failure only ~3 ms
//   is available. Therefore firmware must trigger a full checkpoint
//   cycle (erase + write) periodically during normal powered operation.
//   When i_v_low fires at a real power failure the sector is already
//   erased and the FSM still runs through all states but ERASE_WAIT
//   exits immediately (WIP=0 because sector was pre-erased).
//
// CRC-8 poly 0x07, MSByte-first. 93 words = 92 data + 1 CRC.
// ======================================================================
module checkpoint_ctrl #(
  parameter int NUM_WORDS = 93
)(
  input  logic        i_clk,
  input  logic        i_rst,
  input  logic        i_v_low,
  input  logic        i_v_ok,

  input  logic [15:0] i_lpf1_y1, i_lpf2_y1,
  input  logic [15:0] i_hpf1_y1, i_hpf1_x1,
  input  logic [15:0] i_hpf2_y1, i_hpf2_x1,
  input  logic [15:0] i_der_x1, i_der_x2, i_der_x3, i_der_x4,
  input  logic [15:0] i_int_buffer [0:53],
  input  logic [20:0] i_int_acc,
  input  logic [22:0] i_spki, i_npki,
  input  logic [15:0] i_rr_buf [0:7],
  input  logic [2:0]  i_rr_ptr,
  input  logic [19:0] i_rr_sum,
  input  logic [9:0]  i_warmup_cnt,
  input  logic [6:0]  i_refract_cnt,
  input  logic [15:0] i_rr_queue [0:7],
  input  logic [3:0]  i_fill_cnt,

  output logic [15:0] o_lpf1_y1, o_lpf2_y1,
  output logic [15:0] o_hpf1_y1, o_hpf1_x1,
  output logic [15:0] o_hpf2_y1, o_hpf2_x1,
  output logic [15:0] o_der_x1, o_der_x2, o_der_x3, o_der_x4,
  output logic [15:0] o_int_buffer [0:53],
  output logic [20:0] o_int_acc,
  output logic [22:0] o_spki, o_npki,
  output logic [15:0] o_rr_buf [0:7],
  output logic [2:0]  o_rr_ptr,
  output logic [19:0] o_rr_sum,
  output logic [9:0]  o_warmup_cnt,
  output logic [6:0]  o_refract_cnt,
  output logic [15:0] o_rr_queue [0:7],
  output logic [3:0]  o_fill_cnt,

  output logic        o_nvm_cs_n,
  output logic        o_nvm_is_8bit,
  output logic        o_nvm_req,
  input  logic        i_nvm_ready,
  output logic [15:0] o_nvm_data,
  input  logic        i_nvm_rvalid,
  input  logic [15:0] i_nvm_rdata,

  output logic        o_restore_done,
  output logic        o_crc_ok,
  output logic        o_checkpoint_busy
);

  typedef enum logic [3:0] {
    FSM_IDLE,
    FSM_RESTORE_INIT,
    FSM_RESTORE,
    FSM_VERIFY,
    FSM_CP_WREN,
    FSM_CP_DESELECT,
    FSM_CP_ERASE,
    FSM_CP_ERASE_DESEL,
    FSM_CP_ERASE_WAIT,
    FSM_CP_WREN2,
    FSM_CP_DESEL2,
    FSM_CP_CMD,
    FSM_CHECKPOINT
  } fsm_state_t;

  fsm_state_t state;

  logic [6:0] word_ptr;
  logic [1:0] seq_ptr;
  logic       req_sent;

  logic [7:0]  crc_calc;
  logic [7:0]  crc_stored;
  logic [15:0] acc_lo_r, spki_lo_r, npki_lo_r, rrs_lo_r;

  // ?? CRC-8 ?????????????????????????????????????????????????????????????????
  function automatic logic [7:0] crc8_byte(
    input logic [7:0] crc_in, input logic [7:0] byte_in);
    logic [7:0] c;
    begin
      c = crc_in;
      for (int i = 7; i >= 0; i--)
        c = (c[7] ^ byte_in[i]) ? ((c << 1) ^ 8'h07) : (c << 1);
      return c;
    end
  endfunction

  function automatic logic [7:0] crc8_update(
    input logic [7:0] crc, input logic [15:0] data);
    return crc8_byte(crc8_byte(crc, data[15:8]), data[7:0]);
  endfunction

  // ?? State word map ?????????????????????????????????????????????????????????
  function automatic logic [15:0] get_state_word(input logic [6:0] idx);
    case (idx)
      7'd0:  return i_lpf1_y1;         7'd1:  return i_lpf2_y1;
      7'd2:  return i_hpf1_y1;         7'd3:  return i_hpf1_x1;
      7'd4:  return i_hpf2_y1;         7'd5:  return i_hpf2_x1;
      7'd6:  return i_der_x1;          7'd7:  return i_der_x2;
      7'd8:  return i_der_x3;          7'd9:  return i_der_x4;
      7'd10: return i_int_buffer[0];   7'd11: return i_int_buffer[1];
      7'd12: return i_int_buffer[2];   7'd13: return i_int_buffer[3];
      7'd14: return i_int_buffer[4];   7'd15: return i_int_buffer[5];
      7'd16: return i_int_buffer[6];   7'd17: return i_int_buffer[7];
      7'd18: return i_int_buffer[8];   7'd19: return i_int_buffer[9];
      7'd20: return i_int_buffer[10];  7'd21: return i_int_buffer[11];
      7'd22: return i_int_buffer[12];  7'd23: return i_int_buffer[13];
      7'd24: return i_int_buffer[14];  7'd25: return i_int_buffer[15];
      7'd26: return i_int_buffer[16];  7'd27: return i_int_buffer[17];
      7'd28: return i_int_buffer[18];  7'd29: return i_int_buffer[19];
      7'd30: return i_int_buffer[20];  7'd31: return i_int_buffer[21];
      7'd32: return i_int_buffer[22];  7'd33: return i_int_buffer[23];
      7'd34: return i_int_buffer[24];  7'd35: return i_int_buffer[25];
      7'd36: return i_int_buffer[26];  7'd37: return i_int_buffer[27];
      7'd38: return i_int_buffer[28];  7'd39: return i_int_buffer[29];
      7'd40: return i_int_buffer[30];  7'd41: return i_int_buffer[31];
      7'd42: return i_int_buffer[32];  7'd43: return i_int_buffer[33];
      7'd44: return i_int_buffer[34];  7'd45: return i_int_buffer[35];
      7'd46: return i_int_buffer[36];  7'd47: return i_int_buffer[37];
      7'd48: return i_int_buffer[38];  7'd49: return i_int_buffer[39];
      7'd50: return i_int_buffer[40];  7'd51: return i_int_buffer[41];
      7'd52: return i_int_buffer[42];  7'd53: return i_int_buffer[43];
      7'd54: return i_int_buffer[44];  7'd55: return i_int_buffer[45];
      7'd56: return i_int_buffer[46];  7'd57: return i_int_buffer[47];
      7'd58: return i_int_buffer[48];  7'd59: return i_int_buffer[49];
      7'd60: return i_int_buffer[50];  7'd61: return i_int_buffer[51];
      7'd62: return i_int_buffer[52];  7'd63: return i_int_buffer[53];
      7'd64: return i_int_acc[15:0];
      7'd65: return {11'd0, i_int_acc[20:16]};
      7'd66: return i_spki[15:0];
      7'd67: return {9'd0,  i_spki[22:16]};
      7'd68: return i_npki[15:0];
      7'd69: return {9'd0,  i_npki[22:16]};
      7'd70: return i_rr_buf[0];  7'd71: return i_rr_buf[1];
      7'd72: return i_rr_buf[2];  7'd73: return i_rr_buf[3];
      7'd74: return i_rr_buf[4];  7'd75: return i_rr_buf[5];
      7'd76: return i_rr_buf[6];  7'd77: return i_rr_buf[7];
      7'd78: return {13'd0, i_rr_ptr};
      7'd79: return i_rr_sum[15:0];
      7'd80: return {12'd0, i_rr_sum[19:16]};
      7'd81: return {6'd0,  i_warmup_cnt};
      7'd82: return {9'd0,  i_refract_cnt};
      7'd83: return i_rr_queue[0];  7'd84: return i_rr_queue[1];
      7'd85: return i_rr_queue[2];  7'd86: return i_rr_queue[3];
      7'd87: return i_rr_queue[4];  7'd88: return i_rr_queue[5];
      7'd89: return i_rr_queue[6];  7'd90: return i_rr_queue[7];
      7'd91: return {12'd0, i_fill_cnt};
      default: return 16'h0000;
    endcase
  endfunction

  logic [15:0] ckpt_word;
  logic [7:0]  crc_next;
  always_comb begin
    ckpt_word = get_state_word(word_ptr);
    crc_next  = crc8_update(crc_calc, ckpt_word);
  end

  // ?? Main FSM ???????????????????????????????????????????????????????????????
  always_ff @(posedge i_clk or posedge i_rst) begin
    if (i_rst) begin
      state             <= FSM_RESTORE_INIT;
      word_ptr          <= 7'd0;
      seq_ptr           <= 2'd0;
      req_sent          <= 1'b0;
      o_nvm_req         <= 1'b0;
      o_nvm_cs_n        <= 1'b1;
      o_nvm_is_8bit     <= 1'b0;
      o_nvm_data        <= 16'd0;
      o_checkpoint_busy <= 1'b1;
      o_restore_done    <= 1'b0;
      o_crc_ok          <= 1'b0;
      crc_calc          <= 8'd0;
      crc_stored        <= 8'd0;
      acc_lo_r          <= 16'd0;
      spki_lo_r         <= 16'd0;
      npki_lo_r         <= 16'd0;
      rrs_lo_r          <= 16'd0;
      o_lpf1_y1 <= '0; o_lpf2_y1 <= '0;
      o_hpf1_y1 <= '0; o_hpf1_x1 <= '0;
      o_hpf2_y1 <= '0; o_hpf2_x1 <= '0;
      o_der_x1  <= '0; o_der_x2  <= '0;
      o_der_x3  <= '0; o_der_x4  <= '0;
      for (int i = 0; i < 54; i++) o_int_buffer[i] <= '0;
      o_int_acc <= '0; o_spki <= '0; o_npki <= '0;
      for (int i = 0; i < 8; i++) o_rr_buf[i]   <= '0;
      for (int i = 0; i < 8; i++) o_rr_queue[i] <= '0;
      o_rr_ptr <= '0; o_rr_sum <= '0;
      o_warmup_cnt <= '0; o_refract_cnt <= '0; o_fill_cnt <= '0;

    end else begin
      o_restore_done <= 1'b0;

      case (state)

        // ?? IDLE ??????????????????????????????????????????????????????????
        FSM_IDLE: begin
          o_checkpoint_busy <= 1'b0;
          o_nvm_req         <= 1'b0;
          o_nvm_cs_n        <= 1'b1;
          req_sent          <= 1'b0;
          if (i_v_low) begin
            state             <= FSM_CP_WREN;
            word_ptr          <= 7'd0;
            seq_ptr           <= 2'd0;
            crc_calc          <= 8'd0;
            o_checkpoint_busy <= 1'b1;
          end
        end

        // ?? WREN (before erase) ???????????????????????????????????????????
        FSM_CP_WREN: begin
          o_nvm_cs_n    <= 1'b0;
          o_nvm_data    <= 16'h0006;
          o_nvm_is_8bit <= 1'b1;
          if (!req_sent) begin
            o_nvm_req <= 1'b1; req_sent <= 1'b1;
          end else if (i_nvm_ready) begin
            o_nvm_req <= 1'b0; req_sent <= 1'b0;
            state <= FSM_CP_DESELECT;
          end
        end

        // ?? CS high to latch WREN ?????????????????????????????????????????
        FSM_CP_DESELECT: begin
          o_nvm_cs_n <= 1'b1;
          seq_ptr    <= 2'd0;
          state      <= FSM_CP_ERASE;
        end

        // ?? Sector Erase 0x20 + 3-byte addr 0x000000 ?????????????????????
        FSM_CP_ERASE: begin
          o_nvm_cs_n <= 1'b0;
          if (!req_sent) begin
            o_nvm_req <= 1'b1; req_sent <= 1'b1;
            if      (seq_ptr == 2'd0) begin o_nvm_data <= 16'h0020; o_nvm_is_8bit <= 1'b1; end
            else if (seq_ptr == 2'd1) begin o_nvm_data <= 16'h0000; o_nvm_is_8bit <= 1'b1; end
            else                      begin o_nvm_data <= 16'h0000; o_nvm_is_8bit <= 1'b0; end
          end else if (i_nvm_ready) begin
            o_nvm_req <= 1'b0; req_sent <= 1'b0;
            if (seq_ptr == 2'd2) state <= FSM_CP_ERASE_DESEL;
            else                 seq_ptr <= seq_ptr + 2'd1;
          end
        end

        // ?? CS high to execute erase ??????????????????????????????????????
        FSM_CP_ERASE_DESEL: begin
          o_nvm_cs_n <= 1'b1;
          seq_ptr    <= 2'd0;
          state      <= FSM_CP_ERASE_WAIT;
        end

        // ?? Poll RDSR1 (0x05), wait WIP=0 ????????????????????????????????
        // seq_ptr=0: send 0x05 opcode (8-bit)
        // seq_ptr=1: send dummy 0x00 (8-bit), read status byte via rvalid
        // If WIP=0 ? proceed; else restart poll (seq_ptr=0)
        FSM_CP_ERASE_WAIT: begin
          o_nvm_cs_n <= 1'b0;
          if (!req_sent) begin
            o_nvm_req <= 1'b1; req_sent <= 1'b1;
            if (seq_ptr == 2'd0) begin o_nvm_data <= 16'h0005; o_nvm_is_8bit <= 1'b1; end
            else                 begin o_nvm_data <= 16'h0000; o_nvm_is_8bit <= 1'b1; end
          end else if (i_nvm_ready && seq_ptr == 2'd0) begin
            // Opcode accepted, now issue dummy read
            o_nvm_req <= 1'b0; req_sent <= 1'b0; seq_ptr <= 2'd1;
          end
          // Status byte arrives on i_nvm_rvalid
          if (i_nvm_rvalid && seq_ptr == 2'd1) begin
            req_sent <= 1'b0;
            if (i_nvm_rdata[0] == 1'b0) begin
              // WIP=0: erase done
              o_nvm_cs_n <= 1'b1;
              seq_ptr    <= 2'd0;
              state      <= FSM_CP_WREN2;
            end else begin
              // WIP=1: still erasing, poll again
              seq_ptr <= 2'd0;
            end
          end
        end

        // ?? Second WREN (before page program) ?????????????????????????????
        FSM_CP_WREN2: begin
          o_nvm_cs_n    <= 1'b0;
          o_nvm_data    <= 16'h0006;
          o_nvm_is_8bit <= 1'b1;
          if (!req_sent) begin
            o_nvm_req <= 1'b1; req_sent <= 1'b1;
          end else if (i_nvm_ready) begin
            o_nvm_req <= 1'b0; req_sent <= 1'b0;
            state <= FSM_CP_DESEL2;
          end
        end

        // ?? CS high to latch second WREN ??????????????????????????????????
        FSM_CP_DESEL2: begin
          o_nvm_cs_n <= 1'b1;
          seq_ptr    <= 2'd0;
          state      <= FSM_CP_CMD;
        end

        // ?? Page Program 0x02 + 3-byte addr 0x000000 ?????????????????????
        FSM_CP_CMD: begin
          o_nvm_cs_n <= 1'b0;
          if (!req_sent) begin
            o_nvm_req <= 1'b1; req_sent <= 1'b1;
            if      (seq_ptr == 2'd0) begin o_nvm_data <= 16'h0002; o_nvm_is_8bit <= 1'b1; end
            else if (seq_ptr == 2'd1) begin o_nvm_data <= 16'h0000; o_nvm_is_8bit <= 1'b1; end
            else                      begin o_nvm_data <= 16'h0000; o_nvm_is_8bit <= 1'b0; end
          end else if (i_nvm_ready) begin
            o_nvm_req <= 1'b0; req_sent <= 1'b0;
            if (seq_ptr == 2'd2) begin state <= FSM_CHECKPOINT; word_ptr <= 7'd0; end
            else                 seq_ptr <= seq_ptr + 2'd1;
          end
        end

        // ?? Stream 93 words ???????????????????????????????????????????????
        FSM_CHECKPOINT: begin
          o_nvm_is_8bit <= 1'b0;
          if (word_ptr <= 7'd92) begin
            if (!req_sent) begin
              o_nvm_req <= 1'b1; req_sent <= 1'b1;
              if (word_ptr < 7'd92) o_nvm_data <= ckpt_word;
              else                  o_nvm_data <= {8'd0, crc_calc};
            end else if (i_nvm_ready) begin
              o_nvm_req <= 1'b0; req_sent <= 1'b0;
              if (word_ptr < 7'd92) crc_calc <= crc_next;
              word_ptr <= word_ptr + 7'd1;
            end
          end else begin
            o_nvm_req <= 1'b0;
            if (!i_nvm_ready) begin
              o_nvm_cs_n <= 1'b1;
              state      <= FSM_IDLE;
              word_ptr   <= 7'd0;
            end
          end
        end

        // ?? Restore phase 1: READ cmd + addr ?????????????????????????????
        FSM_RESTORE_INIT: begin
          o_checkpoint_busy <= 1'b1;
          o_nvm_cs_n        <= 1'b0;
          if (!req_sent) begin
            o_nvm_req <= 1'b1; req_sent <= 1'b1;
            if      (seq_ptr == 2'd0) begin o_nvm_data <= 16'h0003; o_nvm_is_8bit <= 1'b1; end
            else if (seq_ptr == 2'd1) begin o_nvm_data <= 16'h0000; o_nvm_is_8bit <= 1'b1; end
            else                      begin o_nvm_data <= 16'h0000; o_nvm_is_8bit <= 1'b0; end
          end else if (i_nvm_ready) begin
            o_nvm_req <= 1'b0; req_sent <= 1'b0;
            if (seq_ptr == 2'd2) begin state <= FSM_RESTORE; word_ptr <= 7'd0; end
            else                 seq_ptr <= seq_ptr + 2'd1;
          end
        end

        // ?? Restore phase 2: read payload ????????????????????????????????
        FSM_RESTORE: begin
          o_nvm_is_8bit <= 1'b0;
          if (!req_sent) begin
            o_nvm_req  <= 1'b1; req_sent <= 1'b1;
            o_nvm_data <= 16'h0000;
            if (word_ptr == 7'd0) crc_calc <= 8'd0;
          end
          if (o_nvm_req && i_nvm_ready) o_nvm_req <= 1'b0;

          if (i_nvm_rvalid) begin
            req_sent <= 1'b0;
            if (word_ptr < 7'd92) crc_calc <= crc8_update(crc_calc, i_nvm_rdata);
            case (word_ptr)
              7'd0:  o_lpf1_y1        <= i_nvm_rdata;
              7'd1:  o_lpf2_y1        <= i_nvm_rdata;
              7'd2:  o_hpf1_y1        <= i_nvm_rdata;
              7'd3:  o_hpf1_x1        <= i_nvm_rdata;
              7'd4:  o_hpf2_y1        <= i_nvm_rdata;
              7'd5:  o_hpf2_x1        <= i_nvm_rdata;
              7'd6:  o_der_x1         <= i_nvm_rdata;
              7'd7:  o_der_x2         <= i_nvm_rdata;
              7'd8:  o_der_x3         <= i_nvm_rdata;
              7'd9:  o_der_x4         <= i_nvm_rdata;
              7'd10: o_int_buffer[0]  <= i_nvm_rdata; 7'd11: o_int_buffer[1]  <= i_nvm_rdata;
              7'd12: o_int_buffer[2]  <= i_nvm_rdata; 7'd13: o_int_buffer[3]  <= i_nvm_rdata;
              7'd14: o_int_buffer[4]  <= i_nvm_rdata; 7'd15: o_int_buffer[5]  <= i_nvm_rdata;
              7'd16: o_int_buffer[6]  <= i_nvm_rdata; 7'd17: o_int_buffer[7]  <= i_nvm_rdata;
              7'd18: o_int_buffer[8]  <= i_nvm_rdata; 7'd19: o_int_buffer[9]  <= i_nvm_rdata;
              7'd20: o_int_buffer[10] <= i_nvm_rdata; 7'd21: o_int_buffer[11] <= i_nvm_rdata;
              7'd22: o_int_buffer[12] <= i_nvm_rdata; 7'd23: o_int_buffer[13] <= i_nvm_rdata;
              7'd24: o_int_buffer[14] <= i_nvm_rdata; 7'd25: o_int_buffer[15] <= i_nvm_rdata;
              7'd26: o_int_buffer[16] <= i_nvm_rdata; 7'd27: o_int_buffer[17] <= i_nvm_rdata;
              7'd28: o_int_buffer[18] <= i_nvm_rdata; 7'd29: o_int_buffer[19] <= i_nvm_rdata;
              7'd30: o_int_buffer[20] <= i_nvm_rdata; 7'd31: o_int_buffer[21] <= i_nvm_rdata;
              7'd32: o_int_buffer[22] <= i_nvm_rdata; 7'd33: o_int_buffer[23] <= i_nvm_rdata;
              7'd34: o_int_buffer[24] <= i_nvm_rdata; 7'd35: o_int_buffer[25] <= i_nvm_rdata;
              7'd36: o_int_buffer[26] <= i_nvm_rdata; 7'd37: o_int_buffer[27] <= i_nvm_rdata;
              7'd38: o_int_buffer[28] <= i_nvm_rdata; 7'd39: o_int_buffer[29] <= i_nvm_rdata;
              7'd40: o_int_buffer[30] <= i_nvm_rdata; 7'd41: o_int_buffer[31] <= i_nvm_rdata;
              7'd42: o_int_buffer[32] <= i_nvm_rdata; 7'd43: o_int_buffer[33] <= i_nvm_rdata;
              7'd44: o_int_buffer[34] <= i_nvm_rdata; 7'd45: o_int_buffer[35] <= i_nvm_rdata;
              7'd46: o_int_buffer[36] <= i_nvm_rdata; 7'd47: o_int_buffer[37] <= i_nvm_rdata;
              7'd48: o_int_buffer[38] <= i_nvm_rdata; 7'd49: o_int_buffer[39] <= i_nvm_rdata;
              7'd50: o_int_buffer[40] <= i_nvm_rdata; 7'd51: o_int_buffer[41] <= i_nvm_rdata;
              7'd52: o_int_buffer[42] <= i_nvm_rdata; 7'd53: o_int_buffer[43] <= i_nvm_rdata;
              7'd54: o_int_buffer[44] <= i_nvm_rdata; 7'd55: o_int_buffer[45] <= i_nvm_rdata;
              7'd56: o_int_buffer[46] <= i_nvm_rdata; 7'd57: o_int_buffer[47] <= i_nvm_rdata;
              7'd58: o_int_buffer[48] <= i_nvm_rdata; 7'd59: o_int_buffer[49] <= i_nvm_rdata;
              7'd60: o_int_buffer[50] <= i_nvm_rdata; 7'd61: o_int_buffer[51] <= i_nvm_rdata;
              7'd62: o_int_buffer[52] <= i_nvm_rdata; 7'd63: o_int_buffer[53] <= i_nvm_rdata;
              7'd64: acc_lo_r         <= i_nvm_rdata;
              7'd65: o_int_acc        <= {i_nvm_rdata[4:0], acc_lo_r};
              7'd66: spki_lo_r        <= i_nvm_rdata;
              7'd67: o_spki           <= {i_nvm_rdata[6:0], spki_lo_r};
              7'd68: npki_lo_r        <= i_nvm_rdata;
              7'd69: o_npki           <= {i_nvm_rdata[6:0], npki_lo_r};
              7'd70: o_rr_buf[0] <= i_nvm_rdata; 7'd71: o_rr_buf[1] <= i_nvm_rdata;
              7'd72: o_rr_buf[2] <= i_nvm_rdata; 7'd73: o_rr_buf[3] <= i_nvm_rdata;
              7'd74: o_rr_buf[4] <= i_nvm_rdata; 7'd75: o_rr_buf[5] <= i_nvm_rdata;
              7'd76: o_rr_buf[6] <= i_nvm_rdata; 7'd77: o_rr_buf[7] <= i_nvm_rdata;
              7'd78: o_rr_ptr         <= i_nvm_rdata[2:0];
              7'd79: rrs_lo_r         <= i_nvm_rdata;
              7'd80: o_rr_sum         <= {i_nvm_rdata[3:0], rrs_lo_r};
              7'd81: o_warmup_cnt     <= i_nvm_rdata[9:0];
              7'd82: o_refract_cnt    <= i_nvm_rdata[6:0];
              7'd83: o_rr_queue[0] <= i_nvm_rdata; 7'd84: o_rr_queue[1] <= i_nvm_rdata;
              7'd85: o_rr_queue[2] <= i_nvm_rdata; 7'd86: o_rr_queue[3] <= i_nvm_rdata;
              7'd87: o_rr_queue[4] <= i_nvm_rdata; 7'd88: o_rr_queue[5] <= i_nvm_rdata;
              7'd89: o_rr_queue[6] <= i_nvm_rdata; 7'd90: o_rr_queue[7] <= i_nvm_rdata;
              7'd91: o_fill_cnt       <= i_nvm_rdata[3:0];
              7'd92: crc_stored       <= i_nvm_rdata[7:0];
              default: ;
            endcase
            if (word_ptr == 7'd92) begin
              o_nvm_cs_n <= 1'b1; state <= FSM_VERIFY; word_ptr <= 7'd0;
            end else begin
              word_ptr <= word_ptr + 7'd1;
            end
          end
        end

        // ?? Verify CRC ????????????????????????????????????????????????????
        FSM_VERIFY: begin
          o_checkpoint_busy <= 1'b0;
          o_restore_done    <= 1'b1;
          if (crc_calc == crc_stored) begin
            o_crc_ok <= 1'b1;
          end else begin
            o_crc_ok <= 1'b0;
            o_spki <= 23'd0; o_npki <= 23'd0;
            o_warmup_cnt <= 10'd0; o_refract_cnt <= 7'd0;
            o_rr_ptr <= 3'd0; o_rr_sum <= 20'd2880;
            for (int i = 0; i < 8; i++) o_rr_buf[i]   <= 16'd360;
            for (int i = 0; i < 8; i++) o_rr_queue[i] <= 16'd0;
            o_fill_cnt <= 4'd0; o_int_acc <= 21'd0;
            for (int i = 0; i < 54; i++) o_int_buffer[i] <= 16'd0;
          end
          state <= FSM_IDLE;
        end

        default: state <= FSM_IDLE;
      endcase
    end
  end

endmodule