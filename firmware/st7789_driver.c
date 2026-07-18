#include "system_map.h"
#include "st7789_driver.h"

// =============================================================================
// st7789_driver.c — ST7789 240x240 Display Driver Implementation
//
// ARCHITECTURE NOTE:
// ALL bytes during init (both commands and their parameter bytes) go through
// REG_DISP_CMD. The spi_cmd_mux RTL always asserts DC=0 for this path.
// ST7789 treats the first byte of a transaction as a command and subsequent
// bytes as parameters — CS is held low across the full sequence by
// spi_framebuffer_reader, but during init (display_enable=0) CS is high.
// Each write to REG_DISP_CMD = one 8-bit SPI transaction (CS low, 8 clocks,
// CS high). This means each command byte and each parameter byte needs a
// separate REG_DISP_CMD write. This matches how our spi_cmd_mux works.
// =============================================================================

// ---------------------------------------------------------
// 1. DELAY
// ---------------------------------------------------------
void delay_ms(uint32_t ms) {
    // VexRiscv at 50 MHz. Loop body ~3 instructions → ~16667 iters/ms
    uint32_t cycles = ms * 16667u;
    for (volatile uint32_t i = 0; i < cycles; i++) {}
}

// ---------------------------------------------------------
// 2. LOW-LEVEL SPI COMMAND PATH
//    Both cmd bytes and parameter bytes use REG_DISP_CMD.
//    Each call = one 8-bit SPI transaction (CS pulsed low).
// ---------------------------------------------------------
static void spi_write(uint8_t byte) {
    // Poll until mux is not busy from a previous transaction
    while (HW_READ(REG_DISP_STAT) & 0x01u);
    HW_WRITE(REG_DISP_CMD, (uint32_t)byte);
    // Wait for this transaction to complete before returning
    while (HW_READ(REG_DISP_STAT) & 0x01u);
}

// ---------------------------------------------------------
// 3. ST7789 INIT SEQUENCE (240x240 IPS)
// ---------------------------------------------------------
void st7789_init(void) {
    // Step 1: Hardware reset
    HW_WRITE(REG_DISP_RST, 0x00u);   // Assert reset (active-low → 0)
    delay_ms(50);
    HW_WRITE(REG_DISP_RST, 0x01u);   // Release reset
    delay_ms(150);

    // Step 2: Keep framebuffer reader idle during init
    HW_WRITE(REG_DISP_CTRL, 0x00u);  // display_enable = 0

    // Step 3: ST7789 init sequence
    // SLPOUT — wake from sleep
    spi_write(0x11);
    delay_ms(120);

    // COLMOD — 16-bit RGB565
    spi_write(0x3A);
    spi_write(0x55);

    // MADCTL — memory access control (default portrait)
    spi_write(0x36);
    spi_write(0x00);

    // CASET — column address 0..239
    spi_write(0x2A);
    spi_write(0x00);
    spi_write(0x00);
    spi_write(0x00);
    spi_write(0xEF);

    // RASET — row address 0..239
    // If display shows a glitchy bar at bottom, change to 0x00,0x50..0x01,0x3F
    spi_write(0x2B);
    spi_write(0x00);
    spi_write(0x00);
    spi_write(0x00);
    spi_write(0xEF);

    // INVON — inversion on (required for IPS panels)
    spi_write(0x21);

    // NORON — normal display mode
    spi_write(0x13);
    delay_ms(10);

    // DISPON — display on
    spi_write(0x29);
    delay_ms(100);
}

// ---------------------------------------------------------
// 4. FRAMEBUFFER FUNCTIONS
// ---------------------------------------------------------

// Fill entire display with one colour
void display_clear(uint16_t colour) {
    volatile uint16_t *fb = (volatile uint16_t *)FRAMEBUFFER_BASE;
    for (uint32_t i = 0; i < DISPLAY_PIXELS; i++) {
        fb[i] = colour;
    }
}

// Enable hardware pixel streaming (hands off to spi_framebuffer_reader)
void display_start_hardware_stream(void) {
    HW_WRITE(REG_DISP_CTRL, 0x01u);
}

// Write single pixel into framebuffer BRAM
void display_draw_pixel(uint16_t x, uint16_t y, uint16_t colour) {
    if (x >= DISPLAY_W || y >= DISPLAY_H) return;
    volatile uint16_t *fb = (volatile uint16_t *)FRAMEBUFFER_BASE;
    fb[PIXEL_INDEX(x, y)] = colour;
}

// Fill a rectangle with one colour
void display_fill_rect(uint16_t x, uint16_t y, uint16_t w, uint16_t h, uint16_t colour) {
    volatile uint16_t *fb = (volatile uint16_t *)FRAMEBUFFER_BASE;
    for (uint16_t row = y; row < y + h && row < DISPLAY_H; row++) {
        for (uint16_t col = x; col < x + w && col < DISPLAY_W; col++) {
            fb[PIXEL_INDEX(col, row)] = colour;
        }
    }
}

// ---------------------------------------------------------
// 5. MINIMAL 5x7 FONT (digits 0-9 and A-Z capital letters)
//    Each char = 5 columns × 7 rows, stored as 5 bytes (column bitmasks)
// ---------------------------------------------------------
static const uint8_t font5x7[][5] = {
    {0x3E,0x51,0x49,0x45,0x3E}, // '0'
    {0x00,0x42,0x7F,0x40,0x00}, // '1'
    {0x42,0x61,0x51,0x49,0x46}, // '2'
    {0x21,0x41,0x45,0x4B,0x31}, // '3'
    {0x18,0x14,0x12,0x7F,0x10}, // '4'
    {0x27,0x45,0x45,0x45,0x39}, // '5'
    {0x3C,0x4A,0x49,0x49,0x30}, // '6'
    {0x01,0x71,0x09,0x05,0x03}, // '7'
    {0x36,0x49,0x49,0x49,0x36}, // '8'
    {0x06,0x49,0x49,0x29,0x1E}, // '9'
    {0x7E,0x11,0x11,0x11,0x7E}, // 'A'
    {0x7F,0x49,0x49,0x49,0x36}, // 'B'
    {0x3E,0x41,0x41,0x41,0x22}, // 'C'
    {0x7F,0x41,0x41,0x22,0x1C}, // 'D'
    {0x7F,0x49,0x49,0x49,0x41}, // 'E'
    {0x7F,0x09,0x09,0x09,0x01}, // 'F'
    {0x3E,0x41,0x49,0x49,0x7A}, // 'G'
    {0x7F,0x08,0x08,0x08,0x7F}, // 'H'
    {0x00,0x41,0x7F,0x41,0x00}, // 'I'
    {0x20,0x40,0x41,0x3F,0x01}, // 'J'
    {0x7F,0x08,0x14,0x22,0x41}, // 'K'
    {0x7F,0x40,0x40,0x40,0x40}, // 'L'
    {0x7F,0x02,0x0C,0x02,0x7F}, // 'M'
    {0x7F,0x04,0x08,0x10,0x7F}, // 'N'
    {0x3E,0x41,0x41,0x41,0x3E}, // 'O'
    {0x7F,0x09,0x09,0x09,0x06}, // 'P'
    {0x3E,0x41,0x51,0x21,0x5E}, // 'Q'
    {0x7F,0x09,0x19,0x29,0x46}, // 'R'
    {0x46,0x49,0x49,0x49,0x31}, // 'S'
    {0x01,0x01,0x7F,0x01,0x01}, // 'T'
    {0x3F,0x40,0x40,0x40,0x3F}, // 'U'
    {0x1F,0x20,0x40,0x20,0x1F}, // 'V'
    {0x3F,0x40,0x38,0x40,0x3F}, // 'W'
    {0x63,0x14,0x08,0x14,0x63}, // 'X'
    {0x07,0x08,0x70,0x08,0x07}, // 'Y'
    {0x61,0x51,0x49,0x45,0x43}, // 'Z'
    {0x00,0x00,0x00,0x00,0x00}, // ' ' (space)
    {0x00,0x00,0x5F,0x00,0x00}, // '!'  (index 37, used for fallback)
};

// Map char to font index
static int char_to_index(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'A' && c <= 'Z') return 10 + (c - 'A');
    if (c >= 'a' && c <= 'z') return 10 + (c - 'a'); // treat as uppercase
    if (c == ' ')              return 36;
    return 37; // '!' for unknown
}

// Draw one character (scaled 2x for readability on small display)
void display_draw_char(uint16_t x, uint16_t y, char c, uint16_t fg, uint16_t bg) {
    const uint8_t *glyph = font5x7[char_to_index(c)];
    volatile uint16_t *fb = (volatile uint16_t *)FRAMEBUFFER_BASE;
    for (uint8_t col = 0; col < 5; col++) {
        uint8_t line = glyph[col];
        for (uint8_t row = 0; row < 7; row++) {
            uint16_t colour = (line & (1u << row)) ? fg : bg;
            // 2x scale
            uint16_t px = x + col * 2;
            uint16_t py = y + row * 2;
            if (px + 1 < DISPLAY_W && py + 1 < DISPLAY_H) {
                fb[PIXEL_INDEX(px,   py  )] = colour;
                fb[PIXEL_INDEX(px+1, py  )] = colour;
                fb[PIXEL_INDEX(px,   py+1)] = colour;
                fb[PIXEL_INDEX(px+1, py+1)] = colour;
            }
        }
    }
}

// Draw a null-terminated string (each char = 12px wide at 2x scale, 7px spacing)
void display_draw_string(uint16_t x, uint16_t y, const char *str,
                         uint16_t fg, uint16_t bg) {
    while (*str) {
        display_draw_char(x, y, *str, fg, bg);
        x += 12; // 5 cols * 2 + 2 gap
        str++;
        if (x + 12 > DISPLAY_W) break;
    }
}

// Draw an unsigned integer with fixed digit count (zero-padded)
void display_draw_number(uint16_t x, uint16_t y, uint32_t num, uint8_t digits,
                         uint16_t fg, uint16_t bg) {
    char buf[12];
    for (int8_t i = (int8_t)digits - 1; i >= 0; i--) {
        buf[i] = '0' + (num % 10);
        num /= 10;
    }
    buf[digits] = '\0';
    display_draw_string(x, y, buf, fg, bg);
}