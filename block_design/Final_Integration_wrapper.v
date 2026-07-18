//Copyright 1986-2019 Xilinx, Inc. All Rights Reserved.
//--------------------------------------------------------------------------------
//Tool Version: Vivado v.2019.1 (win64) Build 2552052 Fri May 24 14:49:42 MDT 2019
//Date        : Wed Jul 15 13:49:00 2026
//Host        : LAPTOP-CBK98QHB running 64-bit major release  (build 9200)
//Command     : generate_target Final_Integration_wrapper.bd
//Design      : Final_Integration_wrapper
//Purpose     : IP block netlist
//--------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

module Final_Integration_wrapper
   (DDR_addr,
    DDR_ba,
    DDR_cas_n,
    DDR_ck_n,
    DDR_ck_p,
    DDR_cke,
    DDR_cs_n,
    DDR_dm,
    DDR_dq,
    DDR_dqs_n,
    DDR_dqs_p,
    DDR_odt,
    DDR_ras_n,
    DDR_reset_n,
    DDR_we_n,
    FIXED_IO_ddr_vrn,
    FIXED_IO_ddr_vrp,
    FIXED_IO_mio,
    FIXED_IO_ps_clk,
    FIXED_IO_ps_porb,
    FIXED_IO_ps_srstb,
    Vaux0_0_v_n,
    Vaux0_0_v_p,
    Vp_Vn_0_v_n,
    Vp_Vn_0_v_p,
    checkpoint_busy,
    crc_ok,
    disp_cs_n,
    disp_dc,
    disp_mosi,
    disp_rst_n_0,
    disp_sck,
    i2c_scl,
    i2c_sda,
    nvm_cs_n,
    nvm_miso,
    nvm_mosi,
    nvm_sck,
    restore_done);
  inout [14:0]DDR_addr;
  inout [2:0]DDR_ba;
  inout DDR_cas_n;
  inout DDR_ck_n;
  inout DDR_ck_p;
  inout DDR_cke;
  inout DDR_cs_n;
  inout [3:0]DDR_dm;
  inout [31:0]DDR_dq;
  inout [3:0]DDR_dqs_n;
  inout [3:0]DDR_dqs_p;
  inout DDR_odt;
  inout DDR_ras_n;
  inout DDR_reset_n;
  inout DDR_we_n;
  inout FIXED_IO_ddr_vrn;
  inout FIXED_IO_ddr_vrp;
  inout [53:0]FIXED_IO_mio;
  inout FIXED_IO_ps_clk;
  inout FIXED_IO_ps_porb;
  inout FIXED_IO_ps_srstb;
  input Vaux0_0_v_n;
  input Vaux0_0_v_p;
  input Vp_Vn_0_v_n;
  input Vp_Vn_0_v_p;
  output checkpoint_busy;
  output crc_ok;
  output disp_cs_n;
  output disp_dc;
  output disp_mosi;
  output disp_rst_n_0;
  output disp_sck;
  inout i2c_scl;
  inout i2c_sda;
  output nvm_cs_n;
  input nvm_miso;
  output nvm_mosi;
  output nvm_sck;
  output restore_done;

  wire [14:0]DDR_addr;
  wire [2:0]DDR_ba;
  wire DDR_cas_n;
  wire DDR_ck_n;
  wire DDR_ck_p;
  wire DDR_cke;
  wire DDR_cs_n;
  wire [3:0]DDR_dm;
  wire [31:0]DDR_dq;
  wire [3:0]DDR_dqs_n;
  wire [3:0]DDR_dqs_p;
  wire DDR_odt;
  wire DDR_ras_n;
  wire DDR_reset_n;
  wire DDR_we_n;
  wire FIXED_IO_ddr_vrn;
  wire FIXED_IO_ddr_vrp;
  wire [53:0]FIXED_IO_mio;
  wire FIXED_IO_ps_clk;
  wire FIXED_IO_ps_porb;
  wire FIXED_IO_ps_srstb;
  wire Vaux0_0_v_n;
  wire Vaux0_0_v_p;
  wire Vp_Vn_0_v_n;
  wire Vp_Vn_0_v_p;
  wire checkpoint_busy;
  wire crc_ok;
  wire disp_cs_n;
  wire disp_dc;
  wire disp_mosi;
  wire disp_rst_n_0;
  wire disp_sck;
  wire i2c_scl;
  wire i2c_sda;
  wire nvm_cs_n;
  wire nvm_miso;
  wire nvm_mosi;
  wire nvm_sck;
  wire restore_done;

  Final_Integration Final_Integration_i
       (.DDR_addr(DDR_addr),
        .DDR_ba(DDR_ba),
        .DDR_cas_n(DDR_cas_n),
        .DDR_ck_n(DDR_ck_n),
        .DDR_ck_p(DDR_ck_p),
        .DDR_cke(DDR_cke),
        .DDR_cs_n(DDR_cs_n),
        .DDR_dm(DDR_dm),
        .DDR_dq(DDR_dq),
        .DDR_dqs_n(DDR_dqs_n),
        .DDR_dqs_p(DDR_dqs_p),
        .DDR_odt(DDR_odt),
        .DDR_ras_n(DDR_ras_n),
        .DDR_reset_n(DDR_reset_n),
        .DDR_we_n(DDR_we_n),
        .FIXED_IO_ddr_vrn(FIXED_IO_ddr_vrn),
        .FIXED_IO_ddr_vrp(FIXED_IO_ddr_vrp),
        .FIXED_IO_mio(FIXED_IO_mio),
        .FIXED_IO_ps_clk(FIXED_IO_ps_clk),
        .FIXED_IO_ps_porb(FIXED_IO_ps_porb),
        .FIXED_IO_ps_srstb(FIXED_IO_ps_srstb),
        .Vaux0_0_v_n(Vaux0_0_v_n),
        .Vaux0_0_v_p(Vaux0_0_v_p),
        .Vp_Vn_0_v_n(Vp_Vn_0_v_n),
        .Vp_Vn_0_v_p(Vp_Vn_0_v_p),
        .checkpoint_busy(checkpoint_busy),
        .crc_ok(crc_ok),
        .disp_cs_n(disp_cs_n),
        .disp_dc(disp_dc),
        .disp_mosi(disp_mosi),
        .disp_rst_n_0(disp_rst_n_0),
        .disp_sck(disp_sck),
        .i2c_scl(i2c_scl),
        .i2c_sda(i2c_sda),
        .nvm_cs_n(nvm_cs_n),
        .nvm_miso(nvm_miso),
        .nvm_mosi(nvm_mosi),
        .nvm_sck(nvm_sck),
        .restore_done(restore_done));
endmodule
