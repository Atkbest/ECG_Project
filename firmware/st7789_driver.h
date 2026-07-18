#ifndef ST7789_DRIVER_H
#define ST7789_DRIVER_H

#include <stdint.h>

// =============================================================================
// st7789_driver.h — ST7789 240x240 Display Driver
// Uses the AXI4-Lite CMD path (REG_DISP_CMD at 0x43C00028) for all init
// bytes. Both command and data bytes go through the same register — the
// spi_cmd_mux handles DC=0 automatically. After init, pixel data is written
// directly to the framebuffer BRAM at FRAMEBUFFER_BASE (0xC0000000).
// =============================================================================

// ── RGB565 colour constants ───────────────────────────────────────────────────
#define COLOR_BLACK         0x0000u
#define COLOR_WHITE         0xFFFFu
#define COLOR_RED           0xF800u
#define COLOR_GREEN         0x07E0u
#define COLOR_BLUE          0x001Fu
#define COLOR_CYAN          0x07FFu
#define COLOR_MAGENTA       0xF81Fu
#define COLOR_YELLOW        0xFFE0u
#define COLOR_DARK_GREEN    0x03E0u   // dimmer green for waveform trace
#define COLOR_ORANGE        0xFD20u   // for TACHY/BRADY labels
#define COLOR_DARK_GREY     0x4208u   // divider line colour

// ── Display geometry ─────────────────────────────────────────────────────────
#define DISPLAY_W           240u
#define DISPLAY_H           240u
#define DISPLAY_PIXELS      (DISPLAY_W * DISPLAY_H)   // 57600

// ── Display layout (rows) ────────────────────────────────────────────────────
// Rows 0–179   : ECG waveform area (green trace on black)
// Row  180     : horizontal white divider
// Rows 181–239 : status area (BPM left, rhythm label right)
#define WAVE_ROWS           180u
#define DIVIDER_ROW         180u
#define STATUS_ROW_START    181u

// ── Pixel address macro ───────────────────────────────────────────────────────
// Framebuffer is flat: pixel(x,y) = base + (y * DISPLAY_W + x) * 2 bytes
// But we write uint16_t so index = y * DISPLAY_W + x
#define PIXEL_INDEX(x, y)   ((y) * DISPLAY_W + (x))

// ── Function prototypes ───────────────────────────────────────────────────────
void delay_ms(uint32_t ms);
void st7789_init(void);
void display_clear(uint16_t colour);
void display_start_hardware_stream(void);
void display_draw_pixel(uint16_t x, uint16_t y, uint16_t colour);
void display_fill_rect(uint16_t x, uint16_t y, uint16_t w, uint16_t h, uint16_t colour);
void display_draw_char(uint16_t x, uint16_t y, char c, uint16_t fg, uint16_t bg);
void display_draw_string(uint16_t x, uint16_t y, const char *str, uint16_t fg, uint16_t bg);
void display_draw_number(uint16_t x, uint16_t y, uint32_t num, uint8_t digits, uint16_t fg, uint16_t bg);

#endif // ST7789_DRIVER_H