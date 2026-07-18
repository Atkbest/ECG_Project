package vexriscv.demo

import spinal.core._
import spinal.lib._
import spinal.lib.bus.amba4.axi._ 
import vexriscv._
import vexriscv.plugin._
import vexriscv.ip._

case class VexRiscvAxi4Wrapper() extends Component {
  val cpu = new VexRiscv(
    config = VexRiscvConfig(
      plugins = List(
        new PcManagerSimplePlugin(0x80000000L, false),
        new DecoderSimplePlugin(catchIllegalInstruction = true),
        new IBusCachedPlugin(
          resetVector = 0x80000000L,
          prediction  = DYNAMIC_TARGET,
		  compressedGen = true,
          config = new InstructionCacheConfig(
            cacheSize          = 4096,
            bytePerLine        = 32,
            wayCount           = 1,
            addressWidth       = 32,
            cpuDataWidth       = 32,
            memDataWidth       = 32,
            catchIllegalAccess = true,
            catchAccessFault   = true,
            asyncTagMemory     = false,
            twoCycleRam        = true
          ),
          memoryTranslatorPortConfig = null
        ),
        new DBusCachedPlugin(
          config = new DataCacheConfig(
            cacheSize      = 4096,
            bytePerLine    = 32,
            wayCount       = 1,
            addressWidth   = 32,
            cpuDataWidth   = 32,
            memDataWidth   = 32,
            catchAccessError = true,
            catchIllegal   = true,
            catchUnaligned = true
          ),
          memoryTranslatorPortConfig = null
        ),
        new StaticMemoryTranslatorPlugin(
			ioRange = (x => x(31 downto 28) === 0x4    ||   // 0x4xxxxxxx: AXI peripherals
                  x(31 downto 24) === 0x1f    ||   // 0x1Fxxxxxx: CTRL+STATUS (shared DDR signals)
                  x(31 downto 24) === 0x1a)        // 0x1Axxxxxx: RESULTS buffer
		),
        new HazardSimplePlugin(true, true, true, true, false, false, false),
        new BranchPlugin(false, true),
        new RegFilePlugin(plugin.ASYNC, false),
        new IntAluPlugin,
        new SrcPlugin(false, true),
        new LightShifterPlugin,
        new MulPlugin,
        new DivPlugin,
        new CsrPlugin(CsrPluginConfig.small(0x80000020L)),
        new ExternalInterruptArrayPlugin(machineMaskCsrId = 0xBC0, machinePendingsCsrId = 0xFC0),
        new DebugPlugin(debugClockDomain = ClockDomain.current, hardwareBreakpointCount = 2),
        new YamlPlugin("cpu0.yaml")
      )
    )
  )

  for (plugin <- cpu.plugins) plugin match {
    // 1. Instruction Bus -> Safely clone to a Master IO port
    case p: IBusCachedPlugin =>
      val axiLocal = p.iBus.toAxi4ReadOnly()
      val axiPort  = master(cloneOf(axiLocal)).setName("M_AXI_IBUS")
      axiPort << axiLocal
      
    // 2. Data Bus -> Force Hardware Demux to split arw into ar/aw, then clone to IO
    case p: DBusCachedPlugin =>
      val axiLocal = p.dBus.toAxi4Shared().toAxi4()
      val axiPort  = master(cloneOf(axiLocal)).setName("M_AXI_DBUS")
      axiPort << axiLocal
      
    case p: CsrPlugin =>
      p.timerInterrupt.toIo().setName("timerInterrupt")
      p.softwareInterrupt.toIo().setName("softwareInterrupt")
      
    case p: ExternalInterruptArrayPlugin =>
      p.externalInterruptArray.toIo().setName("externalInterruptArray")
      
    case p: DebugPlugin =>
      p.io.bus.toIo().setName("debug_bus")
      p.io.resetOut.toIo().setName("debug_resetOut")
      
    case _ =>
  }
}

object ECGSoC {
  def main(args: Array[String]): Unit = {
    val spinalConfig = SpinalConfig(
      targetDirectory   = ".",
      defaultConfigForClockDomains = ClockDomainConfig(
        resetKind        = spinal.core.ASYNC,
        resetActiveLevel = spinal.core.LOW
      )
    )
    spinalConfig.generateVerilog(VexRiscvAxi4Wrapper())
  }
}