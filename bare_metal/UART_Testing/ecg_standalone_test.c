/* ecg_uart_test.c — Clear-on-Read AXI, Mid-Spin QRS Capture Fix
 *
 * Key changes from previous version:
 *
 *  1. Mid-spin QRS capture: if QRS fires while spinning on FIFO_FULL,
 *     capture it immediately inside the spin loop instead of OR-ing into
 *     accumulated_status and hoping the data is still valid later.
 *     Under clear-on-read, ECG_RR and ECG_RHYTHM are NOT cleared by
 *     reading STATUS — only the flag bits are. So reading RR/RHYTHM
 *     immediately after seeing QRS_DET in the spin is safe.
 *
 *  2. Removed accumulated_status entirely. It was masking the real bug:
 *     a QRS detected during iteration N could be attributed to sample N+K
 *     (whenever the spin exits), giving wrong sample_idx. Now QRS is
 *     captured at the exact iteration where STATUS_QRS_DET is first seen.
 *
 *  3. MAX_EVENTS = 4096 to cover record 213 (3247 beats) and 233 (3075).
 *
 *  4. Post-loop drain: after last sample, spin for up to 2000 us waiting
 *     for any trailing QRS (pipeline latency = WIN_SIZE=54 slow cycles =
 *     54 us; 2000 us is very conservative).
 *
 *  5. AXI clear-on-read is unchanged and correct — no software W1C write
 *     needed anywhere.
 */

#include "xil_io.h"
#include "xil_cache.h"
#include "xparameters.h"
#include "xil_printf.h"
#include "sleep.h"

extern char inbyte(void);
extern void outbyte(char c);

/* ── Register map ────────────────────────────────────────────────────── */
#define ECG_BASE          0x43C00000U
#define ECG_CTRL          (ECG_BASE + 0x00U)
#define ECG_STATUS        (ECG_BASE + 0x04U)
#define ECG_SAMPLE        (ECG_BASE + 0x08U)
#define ECG_RR            (ECG_BASE + 0x0CU)
#define ECG_RHYTHM        (ECG_BASE + 0x14U)
#define ECG_BPF           (ECG_BASE + 0x20U)

/* ── STATUS bit masks ────────────────────────────────────────────────── */
#define STATUS_QRS_DET    (1u << 0)
#define STATUS_CLS_VALID  (1u << 1)
#define STATUS_FIFO_FULL  (1u << 2)

/* ── CTRL bits ───────────────────────────────────────────────────────── */
#define CTRL_RESET_BIT    (1u << 0)

/* ── Test parameters ─────────────────────────────────────────────────── */
#define SAMPLE_BUF_BASE   0x10000000U
#define MAX_EVENTS        4096          /* covers record 213 (3247 beats) */
#define NUM_SAMPLES       650000

/* ── Event log ───────────────────────────────────────────────────────── */
typedef struct {
    uint32_t sample_idx;
    uint16_t rr_interval;
    uint8_t  rhythm_class;
} qrs_event_t;

static qrs_event_t events[MAX_EVENTS];
static uint32_t    event_count = 0;

/* ── Pipeline reset ──────────────────────────────────────────────────── */
static void ecg_reset(void)
{
    Xil_Out32(ECG_CTRL, CTRL_RESET_BIT);
    usleep(10);
    Xil_Out32(ECG_CTRL, 0U);
    usleep(10);   /* let slow domain settle */
}

/* ── capture() ─────────────────────────────────────────────────────────
 * Called immediately when STATUS_QRS_DET is seen in any STATUS read.
 * status_word  : the STATUS value that had QRS_DET=1 (already read,
 *                latch already cleared by that read).
 * sample_idx   : index of the current sample — used as event timestamp.
 *
 * ECG_RR and ECG_RHYTHM are separate holding registers; reading STATUS
 * does NOT clear them. So reading them here is safe even though the
 * flag bits in STATUS are now 0.
 * ─────────────────────────────────────────────────────────────────────*/
static void capture(uint32_t status_word, uint32_t sample_idx)
{
    if (event_count >= MAX_EVENTS) return;

    events[event_count].sample_idx  = sample_idx;
    events[event_count].rr_interval = (uint16_t)(Xil_In32(ECG_RR) & 0xFFFFu);

    /* class_latched is in the same STATUS word we already read.
     * If it was set, ECG_RHYTHM holds the valid class.
     * If not (fill_cnt < 4 or prescreener not yet ready), mark 0xFF. */
    events[event_count].rhythm_class =
        (status_word & STATUS_CLS_VALID) ?
        (uint8_t)(Xil_In32(ECG_RHYTHM) & 0x3u) : 0xFFu;

    event_count++;
}

/* ── Main ─────────────────────────────────────────────────────────────── */
int main(void)
{
    int16_t *samples = (int16_t *)SAMPLE_BUF_BASE;

    xil_printf("\r\n=== UART ECG Hardware Test (Clear-on-Read, Mid-Spin Fix) ===\r\n");

    while (1) {
        event_count = 0;
        xil_printf("READY_FOR_DATA\r\n");

        /* ── 1. Magic sync ────────────────────────────────────────────── */
        uint8_t sync[4] = {0, 0, 0, 0};
        while (1) {
            sync[0] = sync[1];
            sync[1] = sync[2];
            sync[2] = sync[3];
            sync[3] = (uint8_t)inbyte();
            if (sync[0] == 0xAAu && sync[1] == 0xBBu &&
                sync[2] == 0xCCu && sync[3] == 0xDDu) break;
        }

        /* ── 2. Ingest phase (16-byte ACK handshake) ──────────────────── */
        for (int i = 0; i < NUM_SAMPLES; i++) {
            uint8_t lsb = (uint8_t)inbyte();
            uint8_t msb = (uint8_t)inbyte();
            samples[i] = (int16_t)((msb << 8) | lsb);
            if ((i + 1) % 8 == 0) outbyte('K');
        }
        Xil_DCacheFlushRange((INTPTR)SAMPLE_BUF_BASE,
                             NUM_SAMPLES * sizeof(int16_t));

        /* ── 3. Processing phase ──────────────────────────────────────── */
        ecg_reset();

        for (int i = 0; i < NUM_SAMPLES; i++) {

            /* Spin until FIFO has space.
             *
             * FIX: capture QRS inside the spin if it fires here.
             * Under clear-on-read every Xil_In32(ECG_STATUS) is a
             * RD_FETCH on ADDR_PIPE_STAT which clears qrs_latched.
             * So we must act on QRS_DET in the SAME read that sees it —
             * do not OR-accumulate across reads, because the flag is gone
             * by the next iteration and the data registers (ECG_RR,
             * ECG_RHYTHM) may be overwritten by the next QRS.
             */
            uint32_t st;
            while (1) {
                st = Xil_In32(ECG_STATUS);          /* clears latch if QRS set */
                if (st & STATUS_QRS_DET) {
                    capture(st, (uint32_t)i);       /* grab RR+RHYTHM immediately */
                }
                if (!(st & STATUS_FIFO_FULL)) break; /* exit once space available */
            }

            /* Push sample to FIFO */
            Xil_Out32(ECG_SAMPLE, (uint32_t)(int32_t)samples[i]);

            /* Check status one more time after the push.
             * A QRS can fire on the slow-clock cycle triggered by this
             * sample arriving through the pipeline. The FIFO has space
             * (we just confirmed above) so this read won't spin — it's
             * a single check. If QRS fires here we catch it immediately.
             *
             * Note: this read also clears the latch, so the next loop
             * iteration starts with a clean slate.
             */
            st = Xil_In32(ECG_STATUS);
            if (st & STATUS_QRS_DET) {
                capture(st, (uint32_t)i);
            }
        }

        /* ── 4. Post-loop drain ─────────────────────────────────────────
         * Pipeline latency after last sample = WIN_SIZE (54) slow cycles
         * = 54 µs. Wait 500 µs to be very conservative, then poll once.
         */
        usleep(500u);
        {
            uint32_t st = Xil_In32(ECG_STATUS);
            if (st & STATUS_QRS_DET) {
                capture(st, (uint32_t)(NUM_SAMPLES - 1));
            }
        }

        /* ── 5. Exfiltration phase ────────────────────────────────────── */
        xil_printf("EVENTS_START\r\n");
        for (uint32_t i = 0; i < event_count; i++) {
            xil_printf("%lu,%u,%u\r\n",
                (unsigned long)events[i].sample_idx,
                (unsigned)events[i].rr_interval,
                (unsigned)events[i].rhythm_class);
        }
        xil_printf("EVENTS_END\r\n");

        /* Loop back → READY_FOR_DATA for next record */
    }

    return 0;
}
