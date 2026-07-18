#ifndef SYSTEM_MAP_H
#define SYSTEM_MAP_H

// =============================================================================
// system_map.h — VexRiscv SoC Memory Map
// All addresses must match the Vivado Address Editor exactly.
// =============================================================================

// ── ECG IP (top_async AXI4-Lite slave) ───────────────────────────────────────
#define ECG_BASE            0x43C00000UL

#define REG_SYS_CTRL        (ECG_BASE + 0x00UL)  // [W] bit0=pipe_rst
#define REG_PIPE_STAT       (ECG_BASE + 0x04UL)  // [R] bit0=qrs_latched, bit1=class_latched, bit2=fifo_full
#define REG_FIFO_WRITE      (ECG_BASE + 0x08UL)  // [W] 16-bit ECG sample
#define REG_PIPE_RR         (ECG_BASE + 0x0CUL)  // [R] latched RR interval
#define REG_PIPE_RHYTHM     (ECG_BASE + 0x14UL)  // [R] rhythm class [1:0]
#define REG_PIPE_BPF        (ECG_BASE + 0x20UL)  // [R] live BPF output
#define REG_DISP_CMD        (ECG_BASE + 0x28UL)  // [W] ST7789 init command byte (DC=0)
#define REG_DISP_STAT       (ECG_BASE + 0x2CUL)  // [R] bit0=cmd_busy
#define REG_DISP_CTRL       (ECG_BASE + 0x30UL)  // [W] bit0=display_enable
#define REG_DISP_RST        (ECG_BASE + 0x34UL)  // [W] bit0=disp_rst_n (active-low, 0=reset)

// ── PIPE_STAT bit masks ───────────────────────────────────────────────────────
#define STAT_QRS_DET        (1u << 0)
#define STAT_CLS_VALID      (1u << 1)
#define STAT_FIFO_FULL      (1u << 2)

// ── SYS_CTRL bits ─────────────────────────────────────────────────────────────
#define CTRL_PIPE_RST       (1u << 0)

// ── Rhythm class values ───────────────────────────────────────────────────────
#define RHYTHM_NORMAL       0u
#define RHYTHM_BRADY        1u
#define RHYTHM_TACHY        2u
#define RHYTHM_SUSPICIOUS   3u

// ── XADC Wizard ──────────────────────────────────────────────────────────────
#define XADC_BASE           0x43C10000UL
// Key DRP registers (word-addressed via AXI, each 4-byte aligned)
#define XADC_SR             (XADC_BASE + 0x00UL)   // Status register
#define XADC_CONVST         (XADC_BASE + 0x04UL)   // Software trigger
#define XADC_VAUX0_DATA     (XADC_BASE + 0x240UL)  // VAUXP0 result (12-bit left-aligned)
#define XADC_ALM_THRESH_U   (XADC_BASE + 0x318UL)  // Upper alarm threshold for VAUX0
#define XADC_ALM_THRESH_L   (XADC_BASE + 0x328UL)  // Lower alarm threshold
#define XADC_CFG0           (XADC_BASE + 0x300UL)  // Config register 0
#define XADC_CFG1           (XADC_BASE + 0x304UL)  // Config register 1 (alarm enables)

// ── AXI Timer ────────────────────────────────────────────────────────────────
#define TIMER_BASE          0x42800000UL
#define TIMER_TCSR0         (TIMER_BASE + 0x00UL)   // Control/status
#define TIMER_TLR0          (TIMER_BASE + 0x04UL)   // Load register
#define TIMER_TCR0          (TIMER_BASE + 0x08UL)   // Counter register

// ── Pixel BRAM (Framebuffer) ──────────────────────────────────────────────────
#define FRAMEBUFFER_BASE    0xC0000000UL
#define FRAMEBUFFER_PIXELS  57600u   // 240 x 240

// ── Instruction BRAM ─────────────────────────────────────────────────────────
#define IBRAM_BASE          0x80000000UL

// ── Data BRAM ────────────────────────────────────────────────────────────────
#define DBRAM_BASE          0x80010000UL

// ── I2C Master (alexforencich AXI4-Lite) ─────────────────────────────────────
#define I2C_BASE            0x41600000UL
#define I2C_PRESCALE_LO     (I2C_BASE + 0x00UL)  // Clock prescaler low byte
#define I2C_PRESCALE_HI     (I2C_BASE + 0x04UL)  // Clock prescaler high byte
#define I2C_CONTROL         (I2C_BASE + 0x08UL)  // Control register
#define I2C_DATA            (I2C_BASE + 0x0CUL)  // TX/RX data register
#define I2C_CMD_STATUS      (I2C_BASE + 0x10UL)  // Command/status register

// I2C Control bits
#define I2C_CTRL_EN         (1u << 7)   // Core enable
#define I2C_CTRL_IEN        (1u << 6)   // Interrupt enable

// I2C Command bits
#define I2C_CMD_START       (1u << 7)
#define I2C_CMD_STOP        (1u << 6)
#define I2C_CMD_READ        (1u << 5)
#define I2C_CMD_WRITE       (1u << 4)
#define I2C_CMD_NACK        (1u << 3)
#define I2C_CMD_IACK        (1u << 0)

// I2C Status bits
#define I2C_STAT_RXACK      (1u << 7)   // 0=ACK received
#define I2C_STAT_BUSY       (1u << 6)
#define I2C_STAT_AL         (1u << 5)   // Arbitration lost
#define I2C_STAT_TIP        (1u << 1)   // Transfer in progress
#define I2C_STAT_IF         (1u << 0)   // Interrupt flag

// ADS1115 I2C address (ADDR pin tied to GND → 0x48)
#define ADS1115_ADDR        0x48u

// ADS1115 register pointers
#define ADS1115_REG_CONV    0x00u  // Conversion result
#define ADS1115_REG_CFG     0x01u  // Config register

// ADS1115 config: AIN0-GND, ±2.048V FSR, 360 SPS, single-shot
// Config high byte: OS=1(start), MUX=100(AIN0-GND), PGA=010(±2.048V), MODE=1(single)
// Config low byte:  DR=111(860SPS→use 360SPS timing), COMP_MODE=0, COMP_POL=0, COMP_LAT=0, COMP_QUE=11(disable)
#define ADS1115_CFG_HI      0xC2u   // Start single + AIN0 + ±2.048V + single-shot
#define ADS1115_CFG_LO      0xE3u   // 860SPS mode, comparator disabled

// ── CPU clock (VexRiscv at 50 MHz) ───────────────────────────────────────────
#define CPU_FREQ_HZ         50000000UL

// ── Register access macros ────────────────────────────────────────────────────
#define HW_WRITE(addr, data) (*((volatile uint32_t *)(addr)) = (uint32_t)(data))
#define HW_READ(addr)        (*((volatile uint32_t *)(addr)))

#endif // SYSTEM_MAP_H