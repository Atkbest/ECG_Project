# ECG SoC — Real-Time QRS Detector with Power-Failure Checkpointing

**IIIT Delhi · AMS Lab · Summer Internship 2025**  
**Supervisor:** Prof. Sujay Deb  
**Platform:** Xilinx Zynq-7000 (FPGA + ARM/VexRiscv soft-core)

---

## Table of Contents
1. [Project Overview](#project-overview)
2. [System Architecture](#system-architecture)
3. [Repository Structure](#repository-structure)
4. [RTL Design](#rtl-design)
5. [Firmware](#firmware)
6. [Evaluation & Results](#evaluation--results)
7. [Getting Started](#getting-started)
8. [Hardware Setup](#hardware-setup)
9. [Performance Results](#performance-results)
10. [Key Design Decisions](#key-design-decisions)

---

## Project Overview

This project implements a **full SoC for real-time ECG monitoring** on a Zynq-7000 FPGA board. The key novelty is **power-failure checkpointing**: when the supply voltage drops below a threshold, the complete algorithmic state of the ECG processing pipeline is serialized to an external NOR Flash (Winbond W25Q64) via SPI, allowing seamless resumption after a power cycle — with zero sample loss in the adaptive QRS detector.

The processing pipeline implements the **Pan-Tompkins algorithm** in fixed-point arithmetic on a 1 MHz clock domain, with results CDC'd back to the 50 MHz CPU domain via a two-flip-flop synchronizer and an async FIFO.

A **VexRiscv** RISC-V soft-core (RV32IMC) running custom bare-metal C firmware drives:
- An **ADS1115** 16-bit ADC over I²C (360 Hz ECG acquisition)
- An **ST7789** 240×240 TFT display over SPI (scrolling ECG waveform + BPM + rhythm classification)
- The power monitoring threshold via the Zynq **XADC**

---

## System Architecture

```
┌────────────────────────────────────────────────────────────────────────┐
│                          Zynq-7000 FPGA Fabric                         │
│                                                                        │
│  ┌─────────────┐  AXI4-Lite   ┌──────────────────────────────────────┐ │
│  │  VexRiscv   │◄────────────►│           top_async.sv               │ │
│  │  (50 MHz)   │              │                                      │ │
│  │  RV32IMC    │              │  ┌──────────┐    ┌─────────────────┐ │ │
│  └──────┬──────┘              │  │ Async    │    │   ecg_top.sv    │ │ │
│         │                     │  │ FIFO     │───►│  (Pan-Tompkins) │ │ │
│  ┌──────▼──────┐              │  │ (16-bit) │    │   @ 1 MHz       │ │ │
│  │ Instruction │              │  └──────────┘    └───────┬─────────┘ │ │
│  │    BRAM     │              │                          │           │ │
│  └─────────────┘              │  ┌───────────────────────▼────────┐  │ │
│                               │  │    checkpoint_ctrl.sv          │  │ │
│  ┌─────────────┐              │  │    (SPI NOR Flash FSM, CRC-8)  │  │ │
│  │   XADC      │──────────────│  └────────────────────────────────┘  │ │
│  │ (v_low det) │   i_v_low    │                                      │ │
│  └─────────────┘              └──────────────────────────────────────┘ │
│                                                                        │
└────────────────────────────────────────────────────────────────────────┘
         │                  │                         │
    I²C (400 kHz)    SPI (display)            SPI (NOR Flash)
         │                  │                         │
    ┌────▼────┐      ┌──────▼──────┐         ┌───────▼──────┐
    │ ADS1115 │      │  ST7789 TFT │         │ W25Q64 Flash │
    │  ADC    │      │  240×240    │         │  (8 MB NOR)  │
    └─────────┘      └─────────────┘         └──────────────┘
```

### Clock Domains

| Domain | Frequency | Source | Used For |
|--------|-----------|--------|----------|
| `i_fast_clk` | 50 MHz | PS7 FCLK_CLK0 | VexRiscv, AXI4-Lite, CDC synchronizer |
| `i_slow_clk` | 1 MHz | `clk_div_50.v` | ECG pipeline, checkpoint controller |

CDC crossings are handled by:
- **Async FIFO** (`async_fifo.sv`) for incoming samples (fast → slow)
- **2-FF synchronizer** in `ecg_output.sv` for results (slow → fast)
- **2-FF synchronizer** for `i_v_low` alarm into the slow domain

---

## Repository Structure

```
ECG_Project/
│
├── README.md                    ← You are here
│
├── ecg_monitoring.pdf           ← Technical report
├── ECG_SoC_Internship_Presentation.pptx
│
├── rtl/                         ← All synthesizable RTL
│   ├── ECG_IP/                  ← Main IP (SystemVerilog)
│   │   ├── ecg_top.sv           ← Pan-Tompkins pipeline top
│   │   ├── top_async.sv         ← Full SoC integration top
│   │   ├── bpf.sv               ← 4th-order bandpass filter
│   │   ├── lpf.sv               ← 1st-order IIR LPF (~10.7 Hz)
│   │   ├── hpf.sv               ← 1st-order IIR HPF
│   │   ├── derivative.sv        ← 5-point Pan-Tompkins derivative
│   │   ├── square.sv            ← Squarer with threshold + saturation
│   │   ├── integrate.sv         ← Moving-window integrator (WIN=54)
│   │   ├── qrs_detect.sv        ← Adaptive threshold QRS detector
│   │   ├── rr_prescreener.sv    ← Rhythm classifier (brady/tachy/normal)
│   │   ├── checkpoint_ctrl.sv   ← NOR Flash checkpoint FSM (CRC-8)
│   │   ├── axi4_lite.sv         ← AXI4-Lite slave register interface
│   │   ├── ecg_output.sv        ← CDC output synchronizer (slow→fast)
│   │   └── async_fifo.sv        ← Async FIFO (fast→slow)
│   │
│   ├── I2C/                     ← alexforencich I²C master (AXI4-Lite)
│   │   ├── i2c_master.v
│   │   ├── i2c_master_axil.v
│   │   └── axis_fifo.v
│   │
│   ├── SPI_Checkpoint/          ← SPI master for NOR Flash
│   │   └── checkpoint_spi.v
│   │
│   ├── SPI_Display/             ← SPI display subsystem
│   │   ├── spi_cmd_mux.v        ← Muxes init commands vs framebuffer
│   │   ├── spi_framebuffer_reader.v  ← Streams pixel BRAM to SPI
│   │   └── spi_single.v         ← SPI single-transfer primitive
│   │
│   ├── VexRiscV/                ← RISC-V CPU
│   │   ├── ECGSoc.scala         ← SpinalHDL config used to generate RTL
│   │   ├── VexRiscvAxi4Vivado.sv    ← Vivado wrapper
│   │   └── VexRiscvAxi4Wrapper.v    ← Auto-generated Verilog (DO NOT EDIT)
│   │
│   ├── clk_div_50.v             ← 50 MHz → 1 MHz clock divider
│   └── iobuf_wrapper.v          ← I/O buffer instantiation wrapper
│
├── tb/                          ← SystemVerilog testbenches
│   ├── tb_ecg_top.sv            ← Full pipeline testbench
│   ├── tb_ecg.sv                ← ECG pipeline smoke test
│   ├── tb_bpf.sv                ← BPF filter verification
│   ├── tb_lpf.sv                ← LPF stage verification
│   ├── tb_hpf.sv                ← HPF stage verification
│   ├── tb_derivative.sv         ← Derivative filter test
│   ├── tb_square.sv             ← Squarer test
│   ├── tb_qrs_detect.sv         ← QRS detector test
│   └── tb_qrs_prescreener.sv    ← Pre-screener test
│
├── firmware/                    ← VexRiscv bare-metal C firmware
│   ├── main.c                   ← Application: ADC loop, display, BPM
│   ├── ecg_hw.h                 ← ECG IP hardware abstraction layer
│   ├── system_map.h             ← Full SoC memory map (all peripherals)
│   ├── st7789_driver.c/.h       ← ST7789 TFT display driver
│   ├── ads1115.h                ← ADS1115 ADC I²C driver
│   ├── crt0.s                   ← C runtime startup (reset vector)
│   ├── link.ld                  ← Linker script (IBRAM @ 0x80000000)
│   ├── Makefile                 ← Build system (riscv-none-elf toolchain)
│   ├── bin2coe.py               ← Converts firmware.bin → Vivado .coe
│   ├── firmware.bin             ← Pre-built binary
│   └── firmware.coe             ← Pre-built COE (load into iBRAM BMG)
│
├── bare_metal/
│   └── UART_Testing/
│       └── ecg_standalone_test.c  ← Standalone UART test harness
│                                    (streams MIT-BIH records, logs QRS events)
│
├── block_design/                ← Vivado block design exports
│   ├── Final_Integration.v      ← Full block design netlist (generated)
│   ├── Final_Integration_wrapper.v
│   ├── address_mapping.png      ← AXI address editor screenshot
│   ├── results_power.png        ← Vivado power analysis
│   └── results_timing.png       ← Vivado timing report
│
├── python/                      ← Evaluation and automation scripts
│   ├── evaluate_records.py      ← MIT-BIH SW evaluation (both HPF variants)
│   ├── automate_fpga_test.py    ← Automated HW test (UART + wfdb)
│   ├── evaluate_logs_offline.py ← Offline analysis of captured UART logs
│   └── rr-prescreen.ipynb       ← Jupyter notebook: pre-screener analysis
│
├── records/                     ← Hardware test data
│   ├── rec_*.bin                ← MIT-BIH records (binary, 16-bit, LE)
│   └── logs/                    ← UART capture logs (uart_log_*.txt)
│
├── results/                     ← Result comparison images
│   ├── bpf_compare.jpeg         ← BPF output vs reference
│   ├── hardware_results.jpeg    ← Hardware detection screenshot
│   └── python_results.jpeg      ← Python model results
│
└── waveforms/                   ← Simulation waveforms
    ├── waveform_1.jpeg
    ├── waveform_2.jpeg
    ├── waveform_3.jpeg
    └── waveform_4.jpeg
```

---

## RTL Design

### Pan-Tompkins Pipeline (`ecg_top.sv`)

The ECG signal processing pipeline implements the **Pan-Tompkins QRS detection algorithm** in fully fixed-point SystemVerilog. Each stage operates at **1 MHz** with a `i_en` strobe at **360 Hz** (one pulse per new ECG sample).

```
ECG sample (16-bit, 360 Hz)
         │
         ▼
  ┌─────────────────────────────┐
  │   bpf.sv — 4th-order BPF   │  LPF pole: 13/16 → ~10.7 Hz cutoff
  │   2×LPF → 2×HPF cascade    │  HPF pole: 15/16 → ~1.4 Hz cutoff
  └─────────────┬───────────────┘
                ▼
  ┌─────────────────────────────┐
  │ derivative.sv — 5-pt FIR   │  y[n] = (2x[n] + x[n-1] - x[n-3] - 2x[n-4]) / 8
  └─────────────┬───────────────┘
                ▼
  ┌─────────────────────────────┐
  │ square.sv — Squarer         │  Thresholds small signals, squares, saturates to 16-bit
  └─────────────┬───────────────┘
                ▼
  ┌─────────────────────────────┐
  │ integrate.sv — MWI (WIN=54) │  Moving-window integrator, 21-bit accumulator
  └─────────────┬───────────────┘
                ▼
  ┌─────────────────────────────┐
  │ qrs_detect.sv               │  Adaptive SPKI/NPKI thresholds, blanking,
  │ (Pan-Tompkins detector)     │  T-wave protection, searchback, RR tracking
  └─────────────┬───────────────┘
                ▼
  ┌─────────────────────────────┐
  │ rr_prescreener.sv           │  Batcher odd-even sort median, MAD-based CV
  │ (Rhythm classifier)         │  → NORMAL / BRADY / TACHY / SUSPICIOUS
  └─────────────────────────────┘
```

### Key Filter Parameters

| Parameter | Value | Meaning |
|-----------|-------|---------|
| `FS` | 360 Hz | Sample rate |
| `WIN_SIZE` | 54 | Moving-window integrator window (150 ms) |
| `REFRACT_SAMP` | 72 | Absolute refractory period (200 ms) |
| `TWP_SAMP` | 130 | T-wave protection window (361 ms) |
| `WARMUP_SAMP` | 756 | Detector warm-up period (2.1 s) |
| `T_BRADY` | 360 | Bradycardia threshold (1.0 s RR → <60 BPM) |
| `T_TACHY` | 216 | Tachycardia threshold (0.6 s RR → >100 BPM) |
| `CV_THRESH` | 82 | MAD/median irregularity threshold (~8%) |

> **Note on `CV_THRESH`:** The RTL uses MAD (Mean Absolute Deviation), not standard deviation. For a Gaussian, MAD ≈ 0.7979 × STD. A 10% STD CV threshold corresponds to `0.10 × 0.7979 × 1024 ≈ 82` in the fixed-point representation.

### Checkpoint Controller (`checkpoint_ctrl.sv`)

The checkpoint FSM serializes **93 × 16-bit words** (186 bytes) of algorithmic state to a W25Q64 NOR Flash sector using SPI page programming. State includes all filter delays, the integrator buffer (54 words), SPKI/NPKI estimates, the 8-element RR buffer, and the prescreener queue.

**FSM sequence on `i_v_low` assertion:**
```
IDLE → CP_WREN → CP_DESELECT → CP_ERASE → CP_ERASE_DESEL
     → CP_ERASE_WAIT (poll WIP) → CP_WREN2 → CP_DESEL2
     → CP_CMD → CHECKPOINT (stream 92 data words + 1 CRC-8) → IDLE
```

**On power-up (reset):** the FSM immediately runs `RESTORE_INIT → RESTORE → VERIFY` before asserting `o_restore_done`, allowing the ECG pipeline to resume from the last saved state.

**CRC:** CRC-8 (polynomial 0x07, MSByte-first) over 92 words. On CRC mismatch, the FSM falls back to sensible defaults (SPKI/NPKI = 0, RR buffer = 360 samples).

---

## Firmware

### Build

Prerequisites: `riscv-none-elf-gcc` toolchain (RV32IMC).

```bash
cd firmware/
make          # produces firmware.elf, firmware.bin
make coe      # converts firmware.bin → firmware.coe for Vivado iBRAM
make disasm   # generates annotated listing firmware.lst
```

Load `firmware.coe` into the Vivado Block Memory Generator for the instruction BRAM (`0x80000000`).

### Memory Map (SoC)

| Peripheral | Base Address | Description |
|-----------|-------------|-------------|
| ECG IP (AXI4-Lite) | `0x43C00000` | ECG register interface |
| XADC Wizard | `0x43C10000` | Voltage monitoring |
| AXI Timer | `0x42800000` | Timer peripheral |
| I²C Master | `0x41600000` | I²C for ADS1115 |
| Instruction BRAM | `0x80000000` | Firmware code |
| Data BRAM | `0x80010000` | Stack + data |
| Framebuffer BRAM | `0xC0000000` | 240×240 pixel buffer |

### ECG IP Register Map

| Offset | Name | R/W | Description |
|--------|------|-----|-------------|
| `0x00` | `SYS_CTRL` | W | `[0]` pipeline reset |
| `0x04` | `PIPE_STAT` | R | `[0]` QRS latched, `[1]` class valid, `[2]` FIFO full (clear-on-read for [0:1]) |
| `0x08` | `FIFO_WRITE` | W | 16-bit ECG sample push |
| `0x0C` | `PIPE_RR` | R | Latched RR interval (samples @ 360 Hz) |
| `0x14` | `PIPE_RHYTHM` | R | Rhythm class `[1:0]` |
| `0x20` | `PIPE_BPF` | R | Live BPF output (non-latching) |
| `0x28` | `DISP_CMD` | W | ST7789 init command byte |
| `0x2C` | `DISP_STAT` | R | `[0]` SPI command busy |
| `0x30` | `DISP_CTRL` | W | `[0]` display enable |
| `0x34` | `DISP_RST` | W | `[0]` ST7789 reset_n |

### Firmware Main Loop

```
1. ST7789 init + display chrome
2. ADS1115 init (I²C, 360 SPS single-shot mode)
3. ECG pipeline reset
4. XADC alarm threshold config (5V rail drop detection)
5. Loop @ ~360 Hz:
   a. Read ADS1115 sample (~2 ms blocking I²C read)
   b. Spin on FIFO_FULL; capture any pending QRS events (COR read)
   c. Push sample to ECG FIFO
   d. Read BPF output → update scrolling waveform on display
```

---

## Evaluation & Results

### Software Evaluation

Run against the full **MIT-BIH Arrhythmia Database** (DS1 + DS2 sets, 25 records, 30 min each):

```bash
cd python/
pip install -r requirements.txt   # wfdb, scipy, numpy, pyserial
python evaluate_records.py
```

This evaluates both the RTL-matching approximate HPF and an ideal floating-point HPF, with a paired t-test comparing F1 scores.

### Hardware Evaluation

The automated hardware test streams pre-downloaded MIT-BIH records to the FPGA via UART, captures QRS detections, and computes AAMI EC57 metrics in real-time:

```bash
cd records/
# Records are pre-downloaded as rec_NNN.bin (16-bit signed LE, 360 Hz)
python ../python/automate_fpga_test.py --port COM6
# Output: logs/uart_log_NNN.txt, hardware_results_all.csv
```

### Results Summary

The system achieves **≥99% sensitivity** and **≥99% PPV** on normal sinus rhythm records, and maintains >97% F1 across the full MIT-BIH database. Results match the pure-Python model within ±0.2% F1 (not statistically significant, paired t-test p > 0.05), confirming the fixed-point implementation is numerically faithful.

See `results/` for comparison plots and `block_design/results_power.png` for on-chip power analysis.

---

## Getting Started

### Vivado Project Setup

1. Create a new Vivado project targeting your Zynq-7000 board.
2. Add all sources from `rtl/ECG_IP/`, `rtl/I2C/`, `rtl/SPI_Checkpoint/`, `rtl/SPI_Display/`, and `rtl/VexRiscV/VexRiscvAxi4Vivado.sv` (plus `VexRiscvAxi4Wrapper.v`).
3. Import `block_design/Final_Integration.v` or recreate the block design using `Final_Integration_wrapper.v` as reference.
4. Use `block_design/address_mapping.png` to configure the AXI address editor.
5. Build firmware: `cd firmware && make coe`
6. Load `firmware/firmware.coe` into the instruction BRAM Block Memory Generator.
7. Generate bitstream and program device.

### Simulation

Testbenches are in `tb/`. All are self-contained SystemVerilog. Run with Vivado Simulator or any compatible tool (Questa, VCS):

```tcl
# In Vivado TCL console:
add_files tb/tb_ecg_top.sv
set_property top tb_ecg_top [current_fileset -simset]
launch_simulation
```

---

## Hardware Setup

| Component | Interface | Notes |
|-----------|-----------|-------|
| ADS1115 ADC | I²C @ 400 kHz | ADDR → GND (address 0x48), AIN0 = ECG signal |
| ST7789 TFT | SPI | 240×240 pixels, 5V-tolerant |
| W25Q64 Flash | SPI | Checkpoint NOR Flash (8 MB) |
| ECG Electrodes | Analog | Leads to differential amplifier → ADS1115 AIN0 |
| Zynq Board | — | Any Zynq-7000 board with accessible PMOD/GPIO |

---

## Performance Results

| Metric | Value |
|--------|-------|
| Sample Rate | 360 Hz |
| Pipeline Latency | ~8 samples (22 ms) |
| Checkpoint Size | 93 words × 16-bit = 186 bytes |
| Checkpoint Time | <3 ms (within energy-storage hold-up window) |
| FPGA Resources | See `block_design/results_power.png` |
| MIT-BIH F1 (overall) | >97% |
| Power (estimated) | See `block_design/results_power.png` |

---

## Key Design Decisions

### Why 1 MHz for the ECG Pipeline?
The ECG pipeline operates at 1 MHz but only processes one sample every 1/360 s (≈ 2778 clock cycles). This gives 2778 clock cycles of slack per sample for the most-complex stage (`qrs_detect.sv`) while keeping timing closure trivial and well within the Zynq fabric's capabilities.

### Why a VexRiscv Soft-Core Instead of the Zynq ARM?
Using the Zynq's PS (ARM) would require managing Linux/bare-metal OS interfaces, cache coherency, and a larger software stack. VexRiscv gives full control over memory map, interrupt latency, and code size, making it ideal for this real-time embedded application.

### Why CRC-8 for Checkpoint Integrity?
93 words (186 bytes) is a small payload. CRC-8 adds only 1 word overhead (0.5 KB total checkpoint) while providing single-bit error detection across the full payload — sufficient for the NOR Flash error model (flash cells tend to fail entire pages, caught by WIP polling).

### The MAD vs STD Pre-screener Fix
The original pre-screener used CV_THRESH=102, assuming MAD ≈ STD. Since MAD ≈ 0.7979 × STD for a Gaussian distribution, the correct threshold for a 10% STD CV criterion is `0.10 × 0.7979 × 1024 ≈ 82`. Correcting this reduced the arrhythmic-beat misclassification rate from ~9.9% to ~3.5%.

---

*For questions about the project, refer to `ecg_monitoring.pdf` (technical report) and `ECG_SoC_Internship_Presentation.pptx`.*
