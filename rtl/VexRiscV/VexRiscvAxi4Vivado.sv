// ======================================================================
// VexRiscvAxi4Vivado.sv
//
// Thin wrapper around SpinalHDL-generated VexRiscvAxi4Wrapper.v.
// Does three things:
//   1. Renames SpinalHDL port naming to Xilinx AXI4 standard
//   2. Adds X_INTERFACE_INFO attributes for Vivado block design
//      auto-connection and IP integrator recognition
//   3. Ties off 3 AXI4-required signals SpinalHDL does not generate:
//        IBus arsize  → 3'b010  (32-bit word, fixed by cache config)
//        DBus awburst → 2'b01   (INCR, only burst type caches use)
//        DBus arburst → 2'b01   (same reason)
//
// To use:
//   - Add BOTH VexRiscvAxi4Wrapper.v AND this file to Vivado RTL sources
//   - Package as IP: Tools → Create and Package New IP
//   - In Ports and Interfaces tab, verify M_AXI_IBUS and M_AXI_DBUS
//     are inferred as AXI4 masters
//   - In block design, Run Connection Automation will handle the rest
// ======================================================================
`timescale 1ns/1ps

module VexRiscvAxi4Vivado (

  // ── Clock and Reset ────────────────────────────────────────────────
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 ACLK CLK" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME ACLK, \
     FREQ_HZ 50000000, \
     ASSOCIATED_BUSIF M_AXI_IBUS:M_AXI_DBUS, \
     ASSOCIATED_RESET ARESETN" *)
  input  wire        aclk,

  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 ARESETN RST" *)
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME ARESETN, POLARITY ACTIVE_LOW" *)
  input  wire        aresetn,

  // ── M_AXI_IBUS — Instruction Fetch (AXI4 Read-Only Master) ──────
  // READ_ONLY: no AW/W/B channels needed. Vivado will not expect them.
  // X_INTERFACE_PARAMETER declared on ARVALID (first signal of group).
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_IBUS, \
     PROTOCOL AXI4, \
     DATA_WIDTH 32, \
     ADDR_WIDTH 32, \
     ID_WIDTH 0, \
     AWUSER_WIDTH 0, ARUSER_WIDTH 0, WUSER_WIDTH 0, \
     RUSER_WIDTH 0, BUSER_WIDTH 0, \
     READ_WRITE_MODE READ_ONLY, \
     HAS_BURST 1, HAS_LOCK 0, HAS_PROT 1, HAS_CACHE 1, \
     HAS_QOS 0, HAS_REGION 0, HAS_WSTRB 0, HAS_BRESP 0, \
     MAX_BURST_LENGTH 16, \
     NUM_READ_OUTSTANDING 2, NUM_WRITE_OUTSTANDING 0, \
     SUPPORTS_NARROW_BURST 0, FREQ_HZ 50000000" *)
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS ARVALID" *)
  output wire        m_axi_ibus_arvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS ARREADY" *)
  input  wire        m_axi_ibus_arready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS ARADDR"  *)
  output wire [31:0] m_axi_ibus_araddr,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS ARLEN"   *)
  output wire [7:0]  m_axi_ibus_arlen,
  // arsize: SpinalHDL IBusCachedPlugin does not generate this port.
  // Always 3'b010 (4 bytes per beat) for a 32-bit data bus.
  // Tied to constant below via assign statement.
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS ARSIZE"  *)
  output wire [2:0]  m_axi_ibus_arsize,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS ARBURST" *)
  output wire [1:0]  m_axi_ibus_arburst,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS ARCACHE" *)
  output wire [3:0]  m_axi_ibus_arcache,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS ARPROT"  *)
  output wire [2:0]  m_axi_ibus_arprot,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS RVALID"  *)
  input  wire        m_axi_ibus_rvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS RREADY"  *)
  output wire        m_axi_ibus_rready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS RDATA"   *)
  input  wire [31:0] m_axi_ibus_rdata,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS RRESP"   *)
  input  wire [1:0]  m_axi_ibus_rresp,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_IBUS RLAST"   *)
  input  wire        m_axi_ibus_rlast,

  // ── M_AXI_DBUS — Data Load/Store (AXI4 Read-Write Master) ───────
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI_DBUS, \
     PROTOCOL AXI4, \
     DATA_WIDTH 32, \
     ADDR_WIDTH 32, \
     ID_WIDTH 0, \
     AWUSER_WIDTH 0, ARUSER_WIDTH 0, WUSER_WIDTH 0, \
     RUSER_WIDTH 0, BUSER_WIDTH 0, \
     READ_WRITE_MODE READ_WRITE, \
     HAS_BURST 1, HAS_LOCK 0, HAS_PROT 1, HAS_CACHE 1, \
     HAS_QOS 0, HAS_REGION 0, HAS_WSTRB 1, HAS_BRESP 1, \
     MAX_BURST_LENGTH 16, \
     NUM_READ_OUTSTANDING 2, NUM_WRITE_OUTSTANDING 2, \
     SUPPORTS_NARROW_BURST 0, FREQ_HZ 100000000" *)
  // Write Address Channel
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS AWVALID" *)
  output wire        m_axi_dbus_awvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS AWREADY" *)
  input  wire        m_axi_dbus_awready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS AWADDR"  *)
  output wire [31:0] m_axi_dbus_awaddr,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS AWLEN"   *)
  output wire [7:0]  m_axi_dbus_awlen,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS AWSIZE"  *)
  output wire [2:0]  m_axi_dbus_awsize,
  // awburst: SpinalHDL DBusCachedPlugin does not generate this port.
  // D-cache always uses INCR (2'b01). Tied below via assign.
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS AWBURST" *)
  output wire [1:0]  m_axi_dbus_awburst,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS AWCACHE" *)
  output wire [3:0]  m_axi_dbus_awcache,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS AWPROT"  *)
  output wire [2:0]  m_axi_dbus_awprot,
  // Write Data Channel
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS WVALID"  *)
  output wire        m_axi_dbus_wvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS WREADY"  *)
  input  wire        m_axi_dbus_wready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS WDATA"   *)
  output wire [31:0] m_axi_dbus_wdata,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS WSTRB"   *)
  output wire [3:0]  m_axi_dbus_wstrb,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS WLAST"   *)
  output wire        m_axi_dbus_wlast,
  // Write Response Channel
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS BVALID"  *)
  input  wire        m_axi_dbus_bvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS BREADY"  *)
  output wire        m_axi_dbus_bready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS BRESP"   *)
  input  wire [1:0]  m_axi_dbus_bresp,
  // Read Address Channel
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS ARVALID" *)
  output wire        m_axi_dbus_arvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS ARREADY" *)
  input  wire        m_axi_dbus_arready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS ARADDR"  *)
  output wire [31:0] m_axi_dbus_araddr,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS ARLEN"   *)
  output wire [7:0]  m_axi_dbus_arlen,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS ARSIZE"  *)
  output wire [2:0]  m_axi_dbus_arsize,
  // arburst: same as awburst — always INCR from cache. Tied below.
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS ARBURST" *)
  output wire [1:0]  m_axi_dbus_arburst,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS ARCACHE" *)
  output wire [3:0]  m_axi_dbus_arcache,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS ARPROT"  *)
  output wire [2:0]  m_axi_dbus_arprot,
  // Read Data Channel
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS RVALID"  *)
  input  wire        m_axi_dbus_rvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS RREADY"  *)
  output wire        m_axi_dbus_rready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS RDATA"   *)
  input  wire [31:0] m_axi_dbus_rdata,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS RRESP"   *)
  input  wire [1:0]  m_axi_dbus_rresp,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI_DBUS RLAST"   *)
  input  wire        m_axi_dbus_rlast,

  // ── Interrupt inputs (connect to your interrupt controller or ECG IP) ─
  input  wire        timerInterrupt,       // from AXI Timer peripheral
  input  wire        softwareInterrupt,    // tie to 1'b0 if unused
  input  wire [31:0] externalInterruptArray, // bit 0 = QRS det, bit 1 = class_valid

  // ── JTAG Debug Bus (connect to Xilinx BSCAN primitive or VexRiscv OCD) ─
  input  wire        debug_bus_cmd_valid,
  output wire        debug_bus_cmd_ready,
  input  wire        debug_bus_cmd_payload_wr,
  input  wire [7:0]  debug_bus_cmd_payload_address,
  input  wire [31:0] debug_bus_cmd_payload_data,
  output wire [31:0] debug_bus_rsp_data,
  output wire        debug_resetOut
);

  // ── Tie-offs (AXI4-required signals not generated by SpinalHDL) ──────
  // Reason: SpinalHDL's IBusCachedPlugin does not drive arsize because
  // the cache config fully determines it. Similarly DBusCachedPlugin
  // only uses INCR burst so awburst/arburst are implicit.
  assign m_axi_ibus_arsize  = 3'b010;   // 4 bytes/beat — matches 32-bit data width
  assign m_axi_dbus_awburst = 2'b01;    // INCR — the only burst mode D-caches use
  assign m_axi_dbus_arburst = 2'b01;    // INCR — same reason

  // ── Instantiate SpinalHDL-generated core ─────────────────────────────
  VexRiscvAxi4Wrapper u_vex (
    .clk     (aclk),
    .resetn  (aresetn),

    // IBus — rename payload_xxx → standard AXI name
    .M_AXI_IBUS_ar_valid        (m_axi_ibus_arvalid),
    .M_AXI_IBUS_ar_ready        (m_axi_ibus_arready),
    .M_AXI_IBUS_ar_payload_addr (m_axi_ibus_araddr),
    .M_AXI_IBUS_ar_payload_len  (m_axi_ibus_arlen),
    // arsize NOT in SpinalHDL ports — driven by assign above
    .M_AXI_IBUS_ar_payload_burst(m_axi_ibus_arburst),
    .M_AXI_IBUS_ar_payload_cache(m_axi_ibus_arcache),
    .M_AXI_IBUS_ar_payload_prot (m_axi_ibus_arprot),
    .M_AXI_IBUS_r_valid         (m_axi_ibus_rvalid),
    .M_AXI_IBUS_r_ready         (m_axi_ibus_rready),
    .M_AXI_IBUS_r_payload_data  (m_axi_ibus_rdata),
    .M_AXI_IBUS_r_payload_resp  (m_axi_ibus_rresp),
    .M_AXI_IBUS_r_payload_last  (m_axi_ibus_rlast),

    // DBus write address — rename payload_xxx
    .M_AXI_DBUS_aw_valid         (m_axi_dbus_awvalid),
    .M_AXI_DBUS_aw_ready         (m_axi_dbus_awready),
    .M_AXI_DBUS_aw_payload_addr  (m_axi_dbus_awaddr),
    .M_AXI_DBUS_aw_payload_len   (m_axi_dbus_awlen),
    .M_AXI_DBUS_aw_payload_size  (m_axi_dbus_awsize),
    // awburst NOT in SpinalHDL ports — driven by assign above
    .M_AXI_DBUS_aw_payload_cache (m_axi_dbus_awcache),
    .M_AXI_DBUS_aw_payload_prot  (m_axi_dbus_awprot),
    // DBus write data
    .M_AXI_DBUS_w_valid          (m_axi_dbus_wvalid),
    .M_AXI_DBUS_w_ready          (m_axi_dbus_wready),
    .M_AXI_DBUS_w_payload_data   (m_axi_dbus_wdata),
    .M_AXI_DBUS_w_payload_strb   (m_axi_dbus_wstrb),
    .M_AXI_DBUS_w_payload_last   (m_axi_dbus_wlast),
    // DBus write response
    .M_AXI_DBUS_b_valid          (m_axi_dbus_bvalid),
    .M_AXI_DBUS_b_ready          (m_axi_dbus_bready),
    .M_AXI_DBUS_b_payload_resp   (m_axi_dbus_bresp),
    // DBus read address
    .M_AXI_DBUS_ar_valid         (m_axi_dbus_arvalid),
    .M_AXI_DBUS_ar_ready         (m_axi_dbus_arready),
    .M_AXI_DBUS_ar_payload_addr  (m_axi_dbus_araddr),
    .M_AXI_DBUS_ar_payload_len   (m_axi_dbus_arlen),
    .M_AXI_DBUS_ar_payload_size  (m_axi_dbus_arsize),
    // arburst NOT in SpinalHDL ports — driven by assign above
    .M_AXI_DBUS_ar_payload_cache (m_axi_dbus_arcache),
    .M_AXI_DBUS_ar_payload_prot  (m_axi_dbus_arprot),
    // DBus read data
    .M_AXI_DBUS_r_valid          (m_axi_dbus_rvalid),
    .M_AXI_DBUS_r_ready          (m_axi_dbus_rready),
    .M_AXI_DBUS_r_payload_data   (m_axi_dbus_rdata),
    .M_AXI_DBUS_r_payload_resp   (m_axi_dbus_rresp),
    .M_AXI_DBUS_r_payload_last   (m_axi_dbus_rlast),

    // Interrupts and debug — names unchanged, pass through directly
    .timerInterrupt              (timerInterrupt),
    .softwareInterrupt           (softwareInterrupt),
    .externalInterruptArray      (externalInterruptArray),
    .debug_bus_cmd_valid         (debug_bus_cmd_valid),
    .debug_bus_cmd_ready         (debug_bus_cmd_ready),
    .debug_bus_cmd_payload_wr    (debug_bus_cmd_payload_wr),
    .debug_bus_cmd_payload_address(debug_bus_cmd_payload_address),
    .debug_bus_cmd_payload_data  (debug_bus_cmd_payload_data),
    .debug_bus_rsp_data          (debug_bus_rsp_data),
    .debug_resetOut              (debug_resetOut)
  );

endmodule