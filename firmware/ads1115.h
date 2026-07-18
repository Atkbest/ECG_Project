#ifndef ADS1115_H
#define ADS1115_H

// =============================================================================
// ads1115.h — ADS1115 ADC Driver over OpenCores I2C Master
// ADS1115: 16-bit ADC, I2C address 0x48 (ADDR=GND)
// Configured for: AIN0-GND, ±2.048V FSR, single-shot, 860 SPS
// At 360 Hz ECG sampling rate we trigger one conversion per sample period.
// =============================================================================

#include <stdint.h>
#include "system_map.h"

// ── Low-level I2C primitives ──────────────────────────────────────────────────

static inline void i2c_wait_tip(void) {
    // Wait for Transfer In Progress to clear
    while (HW_READ(I2C_CMD_STATUS) & I2C_STAT_TIP);
}

static inline void i2c_init(void) {
    // Prescaler for 400 kHz I2C at 50 MHz system clock:
    // PRER = (50_000_000 / (5 * 400_000)) - 1 = 24 = 0x0018
    HW_WRITE(I2C_PRESCALE_LO, 0x18u);
    HW_WRITE(I2C_PRESCALE_HI, 0x00u);
    // Enable core
    HW_WRITE(I2C_CONTROL, I2C_CTRL_EN);
}

// Write one byte with START
static inline int i2c_start_write(uint8_t addr_rw, uint8_t data) {
    HW_WRITE(I2C_DATA, addr_rw);
    HW_WRITE(I2C_CMD_STATUS, I2C_CMD_START | I2C_CMD_WRITE);
    i2c_wait_tip();
    if (HW_READ(I2C_CMD_STATUS) & I2C_STAT_RXACK) return -1; // NACK
    HW_WRITE(I2C_DATA, data);
    HW_WRITE(I2C_CMD_STATUS, I2C_CMD_WRITE);
    i2c_wait_tip();
    if (HW_READ(I2C_CMD_STATUS) & I2C_STAT_RXACK) return -1;
    return 0;
}

// Write byte (continued, no start)
static inline int i2c_write_byte(uint8_t data, uint8_t stop) {
    HW_WRITE(I2C_DATA, data);
    HW_WRITE(I2C_CMD_STATUS, I2C_CMD_WRITE | (stop ? I2C_CMD_STOP : 0u));
    i2c_wait_tip();
    if (HW_READ(I2C_CMD_STATUS) & I2C_STAT_RXACK) return -1;
    return 0;
}

// Read byte with ACK or NACK+STOP
static inline uint8_t i2c_read_byte(uint8_t last) {
    HW_WRITE(I2C_CMD_STATUS,
             I2C_CMD_READ | (last ? (I2C_CMD_NACK | I2C_CMD_STOP) : 0u));
    i2c_wait_tip();
    return (uint8_t)(HW_READ(I2C_DATA) & 0xFFu);
}

// ── ADS1115 high-level functions ──────────────────────────────────────────────

// Initialise I2C and trigger first ADS1115 conversion
static inline void ads1115_init(void) {
    i2c_init();
}

// Trigger a single-shot conversion on AIN0
// Call this, wait ~1.2ms (860 SPS mode), then call ads1115_read_result()
static inline void ads1115_trigger(void) {
    // Write config register:
    // Addr+W = (0x48 << 1) | 0 = 0x90
    // Reg pointer = 0x01 (config)
    // Config HI: OS=1, MUX=100(AIN0-GND), PGA=010(±2.048V), MODE=1
    // Config LO: DR=111(860SPS), COMP disabled
    i2c_start_write((uint8_t)(ADS1115_ADDR << 1), ADS1115_REG_CFG);
    i2c_write_byte(ADS1115_CFG_HI, 0u);
    i2c_write_byte(ADS1115_CFG_LO, 1u); // STOP
}

// Read conversion result (call after conversion ready ~1.2ms after trigger)
// Returns signed 16-bit result. Full scale ±2.048V → ±32767 counts.
static inline int16_t ads1115_read_result(void) {
    // Set pointer to conversion register
    i2c_start_write((uint8_t)(ADS1115_ADDR << 1), ADS1115_REG_CONV);
    i2c_write_byte(0u, 1u); // send reg pointer with STOP
    // Restart with READ
    HW_WRITE(I2C_DATA, (uint8_t)((ADS1115_ADDR << 1) | 0x01u));
    HW_WRITE(I2C_CMD_STATUS, I2C_CMD_START | I2C_CMD_WRITE);
    i2c_wait_tip();
    uint8_t hi = i2c_read_byte(0u);  // MSB, ACK
    uint8_t lo = i2c_read_byte(1u);  // LSB, NACK+STOP
    return (int16_t)((uint16_t)hi << 8 | lo);
}

// Combined: trigger + wait + read. Blocks for ~1.2ms.
// Use this for simple polling mode at 360 Hz.
static inline int16_t ads1115_read_sample(void) {
    ads1115_trigger();
    // Wait for conversion: 860SPS → ~1.16ms. Use ~2ms to be safe.
    for (volatile uint32_t i = 0; i < 33334u; i++) {} // ~2ms at 50MHz/3
    return ads1115_read_result();
}

#endif // ADS1115_H