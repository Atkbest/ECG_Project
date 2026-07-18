// =============================================================================
// main.c — VexRiscv SoC Firmware
// ECG QRS Detector + ST7789 Display + ADS1115 ADC + Checkpoint
//
// Pipeline:
//   ADS1115 (I2C) → ECG IP (AXI4-Lite FIFO) → QRS detection
//   BPF output → pixel BRAM (scrolling waveform)
//   QRS event → BPM + rhythm class → status area on display
//   XADC alarm → i_v_low → checkpoint FSM (hardware, no firmware needed)
//
// Display layout:
//   Rows   0–179 : scrolling ECG waveform (green trace on black)
//   Row    180   : white divider line
//   Rows 181–239 : BPM (left) + rhythm label (right) + colour coding
// =============================================================================

#include <stdint.h>
#include "system_map.h"
#include "ecg_hw.h"
#include "st7789_driver.h"
#include "ads1115.h"

// ── Display layout constants ──────────────────────────────────────────────────
#define WAVE_Y_MIN      0u          // top of waveform area
#define WAVE_Y_MAX      179u        // bottom of waveform area
#define WAVE_HEIGHT     180u        // WAVE_Y_MAX - WAVE_Y_MIN + 1
#define WAVE_MID        90u         // vertical centre of waveform
#define WAVE_SCALE      4u          // BPF units per pixel (tune to taste)

// BPM display: top-left of status area
#define BPM_LABEL_X     4u
#define BPM_LABEL_Y     188u
#define BPM_VALUE_X     4u
#define BPM_VALUE_Y     208u

// Rhythm label: right side of status area
#define RHYTHM_LABEL_X  124u
#define RHYTHM_LABEL_Y  188u
#define RHYTHM_VALUE_X  124u
#define RHYTHM_VALUE_Y  208u

// ── Scrolling waveform state ──────────────────────────────────────────────────
static uint8_t  wave_col       = 0u;    // current x position (0..239)
static uint16_t prev_wave_y    = WAVE_MID;  // previous y for line drawing

// ── Latest ECG results (updated on each QRS event) ───────────────────────────
static uint32_t last_bpm       = 0u;
static uint8_t  last_rhythm    = 0xFFu; // 0xFF = not yet classified

// ── XADC initialisation for VAUXP0 user alarm ────────────────────────────────
// Upper threshold ≈ 0.92V on 0–1V scale:
// ADC code = (V / Vref) * 4096 * 16 = (0.92 / 1.0) * 65536 ≈ 0xEB85 (left-aligned 12-bit)
// Lower threshold 0.86V ≈ 0xDC29
static void xadc_init_vaux_alarm(void) {
    // Set upper threshold to ~0.92V (fires when 5V rail drops below ~4.6V)
    HW_WRITE(XADC_ALM_THRESH_U, 0xEB85u);
    // Set lower threshold to ~0.86V (alarm clears when voltage recovers)
    HW_WRITE(XADC_ALM_THRESH_L, 0xDC29u);
    // Enable alarm on VAUX channel via CFG1 alarm enable bits
    // Bit 3 = user alarm enable. Read-modify-write CFG1.
    uint32_t cfg1 = HW_READ(XADC_CFG1);
    cfg1 |= (1u << 3);
    HW_WRITE(XADC_CFG1, cfg1);
}

// ── Waveform rendering ────────────────────────────────────────────────────────

// Erase old trace column (draw black vertical line)
static void wave_erase_column(uint8_t x) {
    display_fill_rect(x, WAVE_Y_MIN, 1u, WAVE_HEIGHT, COLOR_BLACK);
}

// Draw a vertical line segment from y0 to y1 in the waveform area
static void wave_draw_vline(uint8_t x, uint16_t y0, uint16_t y1, uint16_t colour) {
    if (y0 > y1) { uint16_t tmp = y0; y0 = y1; y1 = tmp; }
    if (y0 < WAVE_Y_MIN) y0 = WAVE_Y_MIN;
    if (y1 > WAVE_Y_MAX) y1 = WAVE_Y_MAX;
    display_fill_rect(x, y0, 1u, y1 - y0 + 1u, colour);
}

// Convert BPF sample to pixel y coordinate in waveform area
// BPF output is signed 16-bit. Centre at WAVE_MID, scale down.
static uint16_t bpf_to_y(int16_t bpf) {
    int32_t y = (int32_t)WAVE_MID - ((int32_t)bpf / (int32_t)WAVE_SCALE);
    if (y < (int32_t)WAVE_Y_MIN) y = (int32_t)WAVE_Y_MIN;
    if (y > (int32_t)WAVE_Y_MAX) y = (int32_t)WAVE_Y_MAX;
    return (uint16_t)y;
}

// Push one BPF sample into the scrolling waveform display
static void wave_push_sample(int16_t bpf) {
    uint16_t new_y = bpf_to_y(bpf);

    // Erase the next column (2 columns ahead for visual clarity)
    uint8_t erase_col = (wave_col + 2u) % DISPLAY_W;
    wave_erase_column(erase_col);

    // Draw vertical line from previous y to current y for smooth trace
    wave_draw_vline(wave_col, prev_wave_y, new_y, COLOR_GREEN);

    prev_wave_y = new_y;
    wave_col = (wave_col + 1u) % DISPLAY_W;
}

// ── Status area rendering ─────────────────────────────────────────────────────

// Rhythm → colour mapping
static uint16_t rhythm_colour(uint8_t rhythm) {
    switch (rhythm) {
        case RHYTHM_NORMAL: return COLOR_GREEN;
        case RHYTHM_BRADY:  return COLOR_ORANGE;
        case RHYTHM_TACHY:  return COLOR_ORANGE;
        default:            return COLOR_RED;    // SUSPICIOUS or unclassified
    }
}

// Rhythm → string label
static const char *rhythm_label(uint8_t rhythm) {
    switch (rhythm) {
        case RHYTHM_NORMAL:     return "NORMAL";
        case RHYTHM_BRADY:      return "BRADY ";
        case RHYTHM_TACHY:      return "TACHY ";
        case RHYTHM_SUSPICIOUS: return "SUSP  ";
        default:                return "------";
    }
}

// Redraw the status area (called on every QRS event)
static void status_update(uint32_t bpm, uint8_t rhythm) {
    uint16_t rc = rhythm_colour(rhythm);

    // Clear status area
    display_fill_rect(0u, STATUS_ROW_START,
                      DISPLAY_W, DISPLAY_H - STATUS_ROW_START,
                      COLOR_BLACK);

    // BPM label
    display_draw_string(BPM_LABEL_X, BPM_LABEL_Y, "BPM", COLOR_WHITE, COLOR_BLACK);

    // BPM value (3 digits)
    if (bpm > 0u && bpm < 300u) {
        display_draw_number(BPM_VALUE_X, BPM_VALUE_Y, bpm, 3u, COLOR_GREEN, COLOR_BLACK);
    } else {
        display_draw_string(BPM_VALUE_X, BPM_VALUE_Y, "---", COLOR_DARK_GREY, COLOR_BLACK);
    }

    // Rhythm label
    display_draw_string(RHYTHM_LABEL_X, RHYTHM_LABEL_Y, "RHYTHM", COLOR_WHITE, COLOR_BLACK);
    display_draw_string(RHYTHM_VALUE_X, RHYTHM_VALUE_Y, rhythm_label(rhythm), rc, COLOR_BLACK);
}

// Draw static UI chrome (divider, labels) — called once at startup
static void ui_draw_chrome(void) {
    // White horizontal divider
    display_fill_rect(0u, DIVIDER_ROW, DISPLAY_W, 1u, COLOR_WHITE);
    // Initial status
    status_update(0u, 0xFFu);
}

// ── Main ──────────────────────────────────────────────────────────────────────
int main(void) {

    // ── 1. Display init ───────────────────────────────────────────────────────
    st7789_init();
    display_clear(COLOR_BLACK);
    ui_draw_chrome();
    display_start_hardware_stream();    // spi_framebuffer_reader takes over

    // ── 2. ADC + I2C init ─────────────────────────────────────────────────────
    ads1115_init();

    // ── 3. ECG pipeline reset ─────────────────────────────────────────────────
    ecg_pipeline_reset();

    // ── 4. XADC alarm threshold for checkpoint trigger ────────────────────────
    xadc_init_vaux_alarm();

    // ── 5. Main ECG acquisition loop ─────────────────────────────────────────
    // Target: 360 Hz sample rate.
    // ADS1115 at 860 SPS config, but we poll once per loop iteration.
    // Each iteration: read ADC → push to ECG FIFO → check QRS → update display.
    // Loop timing ~2.8ms (ADC conversion 1.2ms + overhead) → ~357 Hz, close enough.

    uint32_t sample_idx = 0u;

    while (1) {

        // ── 5a. Read one ADC sample ───────────────────────────────────────────
        int16_t raw = ads1115_read_sample();  // blocks ~2ms for conversion

        // ── 5b. Push sample to ECG FIFO (with mid-spin QRS capture) ──────────
        uint32_t st;
        do {
            st = ecg_read_status();   // clear-on-read: clears qrs_latched
            if (st & STAT_QRS_DET) {
                // Capture QRS event immediately — same read already cleared latch
                ecg_event_t ev = ecg_capture(st, sample_idx);
                last_bpm    = ecg_rr_to_bpm(ev.rr_interval);
                last_rhythm = ev.rhythm_class;
                status_update(last_bpm, last_rhythm);
            }
        } while (st & STAT_FIFO_FULL);

        ecg_push_sample(raw);

        // ── 5c. Read live BPF output and update waveform ──────────────────────
        // BPF output is valid a few slow-clock cycles after sample ingestion.
        // Reading it here (one fast-domain cycle later) is fine — it updates
        // at 360 Hz so the value is stable for the entire loop iteration.
        int16_t bpf = ecg_read_bpf();
        wave_push_sample(bpf);

        sample_idx++;
    }

    return 0; // never reached
}