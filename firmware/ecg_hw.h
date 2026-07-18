#ifndef ECG_HW_H
#define ECG_HW_H

// =============================================================================
// ecg_hw.h — ECG IP Hardware Interface
// High-level wrappers for interacting with the ECG IP over AXI4-Lite.
// All register definitions are in system_map.h.
// =============================================================================

#include <stdint.h>
#include "system_map.h"

// ── ECG event record ──────────────────────────────────────────────────────────
typedef struct {
    uint32_t sample_idx;
    uint16_t rr_interval;
    uint8_t  rhythm_class;
} ecg_event_t;

// ── Pipeline control ──────────────────────────────────────────────────────────

// Reset the ECG pipeline (holds reset for ~10 µs then releases)
static inline void ecg_pipeline_reset(void) {
    HW_WRITE(REG_SYS_CTRL, CTRL_PIPE_RST);
    // ~10 µs at 50 MHz = 500 cycles; burn with volatile loop
    for (volatile uint32_t i = 0; i < 500u; i++) {}
    HW_WRITE(REG_SYS_CTRL, 0u);
    for (volatile uint32_t i = 0; i < 500u; i++) {}
}

// Push one 16-bit sample into the ECG FIFO (caller must check FIFO not full)
static inline void ecg_push_sample(int16_t sample) {
    HW_WRITE(REG_FIFO_WRITE, (uint32_t)(uint16_t)sample);
}

// Read status register (clear-on-read: clears qrs_latched and class_latched)
static inline uint32_t ecg_read_status(void) {
    return HW_READ(REG_PIPE_STAT);
}

// Read latched RR interval (stable after qrs_det asserted)
static inline uint16_t ecg_read_rr(void) {
    return (uint16_t)(HW_READ(REG_PIPE_RR) & 0xFFFFu);
}

// Read latched rhythm class (stable after class_valid asserted)
static inline uint8_t ecg_read_rhythm(void) {
    return (uint8_t)(HW_READ(REG_PIPE_RHYTHM) & 0x3u);
}

// Read live (non-latching) BPF output for display
static inline int16_t ecg_read_bpf(void) {
    return (int16_t)(HW_READ(REG_PIPE_BPF) & 0xFFFFu);
}

// ── BPM calculation ───────────────────────────────────────────────────────────
// RR interval is in samples at 360 Hz: BPM = 60 * 360 / RR
static inline uint32_t ecg_rr_to_bpm(uint16_t rr) {
    if (rr == 0u) return 0u;
    return (60u * 360u) / (uint32_t)rr;
}

// ── Capture helper (mid-spin aware) ──────────────────────────────────────────
// Call this when status has QRS_DET set. Returns populated event.
// The STATUS read that revealed QRS_DET already cleared the latch (COR).
// ECG_RR and ECG_RHYTHM are separate latches not cleared by STATUS read.
static inline ecg_event_t ecg_capture(uint32_t status_word, uint32_t sample_idx) {
    ecg_event_t ev;
    ev.sample_idx   = sample_idx;
    ev.rr_interval  = ecg_read_rr();
    ev.rhythm_class = (status_word & STAT_CLS_VALID)
                      ? ecg_read_rhythm()
                      : 0xFFu;  // 0xFF = no classification yet (fill_cnt < 4)
    return ev;
}

#endif // ECG_HW_H