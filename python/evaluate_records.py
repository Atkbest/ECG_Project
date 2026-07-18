# %% [markdown]
# # Complete MIT-BIH Evaluation with Pre‑screener + Ideal HPF Comparison
# Run this entire cell.

# %% 
!pip install wfdb scipy -q

import numpy as np
import wfdb
import time
import csv
from collections import defaultdict
from scipy.stats import ttest_rel

# ── Configuration ─────────────────────────────────────────────────────────
FS        = 360
WARMUP    = 756
REFRACT   = 72
WIN       = 54
THRESH    = 100          # squarer threshold
SHIFT     = 8
TWP_SAMP  = 130
MATCH_WIN = 54
AMP_FRAC  = 0.70
N_SAMPLES = 650000       # full 30‑min records

# Pre‑screener thresholds (matching RTL)
T_BRADY_SAMP = 360       # >1.0 s → <60 BPM
T_TACHY_SAMP = 216       # <0.6 s → >100 BPM
IRREG_THRESH = 0.15      # normalised irregularity threshold

# Beat symbols considered as valid QRS
BEAT_SYMBOLS = {'N','L','R','A','a','J','S','V','F','e','j','E','f','Q','!'}
# Normal vs arrhythmic for pre‑screener confusion matrix
NORMAL_SYMBOLS = {'N', 'L', 'R'}   # normal, LBBB, RBBB – clinically "normal" QRS

# ── Record registry ───────────────────────────────────────────────────────
RECORDS = {
    '100': ('NSR',                          'NSR', 'DS2'),
    '103': ('NSR',                          'NSR', 'DS2'),
    '105': ('NSR + PVCs + fusion',          'PVC', 'DS2'),
    '111': ('LBBB throughout',              'BBB', 'DS2'),
    '113': ('NSR + AV changes',             'NSR', 'DS2'),
    '117': ('NSR',                          'NSR', 'DS2'),
    '121': ('NSR + PVCs',                   'PVC', 'DS2'),
    '123': ('NSR',                          'NSR', 'DS2'),
    '200': ('NSR + PVCs + aberrant',        'PVC', 'DS2'),
    '202': ('NSR + SVT episodes',           'SVT', 'DS2'),
    '210': ('NSR + LBBB + PVCs',            'BBB', 'DS2'),
    '212': ('NSR + junctional beats',       'NSR', 'DS2'),
    '213': ('NSR + PVCs + AFib episodes',   'AFL', 'DS2'),
    '214': ('LBBB throughout',              'BBB', 'DS2'),
    '219': ('NSR + PVCs',                   'PVC', 'DS2'),
    '221': ('NSR + PVCs + SVT',             'SVT', 'DS2'),
    '222': ('NSR + sinus arrhythmia',       'NSR', 'DS2'),
    '228': ('NSR + PVCs + baseline noise',  'NSY', 'DS2'),
    '231': ('LBBB + paced beats',           'PAC', 'DS2'),
    '232': ('Atrial flutter + bradycardia', 'AFL', 'DS2'),
    '233': ('NSR + PVCs + VT runs',         'MIX', 'DS2'),
    '234': ('NSR',                          'NSR', 'DS2'),
    '108': ('Heavy noise + PVCs',           'NSY', 'DS1'),
    '109': ('LBBB',                         'BBB', 'DS1'),
    '207': ('VT + LBBB + paced',            'MIX', 'DS1'),
}

# ── RTL-matching pipeline (approximate HPF) ───────────────────────────────
def quantise(sig):
    return np.clip(
        np.round(sig / np.max(np.abs(sig)) * AMP_FRAC * 32767),
        -32768, 32767
    ).astype(np.int16)

def lpf_stage(sig):
    out, y = np.zeros(len(sig), np.int32), 0
    for i, x in enumerate(sig.astype(np.int32)):
        y = int(3 * x + 13 * y) >> 4
        out[i] = y
    return out.astype(np.int16)

def hpf_stage_approx(sig):
    out, y, xp = np.zeros(len(sig), np.int32), 0, 0
    for i, x in enumerate(sig.astype(np.int32)):
        y = int(np.clip(x - xp + y - (y >> 3), -32768, 32767))
        out[i] = y
        xp = x
    return out.astype(np.int16)

def bpf_approx(sig):
    return hpf_stage_approx(hpf_stage_approx(lpf_stage(lpf_stage(sig))))

def derivative(sig):
    out = np.zeros(len(sig), np.int32)
    s = sig.astype(np.int32)
    for i in range(4, len(s)):
        out[i] = int(2*s[i] + s[i-1] - s[i-3] - 2*s[i-4]) >> 3
    return out.astype(np.int16)

def square(sig, thresh=THRESH, shift=SHIFT):
    out = np.zeros(len(sig), np.uint32)
    mult_in, above_r = 0, False
    for i, x in enumerate(sig.astype(np.int32)):
        above  = abs(int(x)) > thresh
        prod   = (int(mult_in) ** 2) >> shift
        out[i] = min(prod, 65535) if above_r else 0
        mult_in, above_r = (int(x) if above else 0), above
    return out.astype(np.uint16)

def integrate(sig, win=WIN):
    out = np.zeros(len(sig), np.uint64)
    buf, ptr, acc = np.zeros(win, np.uint32), 0, 0
    for i, x in enumerate(sig.astype(np.uint32)):
        acc   += int(x) - int(buf[ptr])
        buf[ptr] = x
        ptr   = 0 if ptr == win - 1 else ptr + 1
        out[i] = acc
    return out

def run_pipeline_approx(sig_i16):
    return integrate(square(derivative(bpf_approx(sig_i16))))

# ── Ideal HPF pipeline (floating‑point, pole = 0.995) ─────────────────────
def hpf_ideal(sig, a=0.9950):
    out_f64 = np.zeros(len(sig), dtype=np.float64)
    y = 0.0
    x_prev = 0.0
    for i, x in enumerate(sig.astype(np.float64)):
        y = a * y + a * (x - x_prev)
        out_f64[i] = y
        x_prev = x
    out_int16 = np.clip(np.round(out_f64), -32768, 32767).astype(np.int16)
    return out_int16

def bpf_ideal(sig):
    lpf_out = lpf_stage(lpf_stage(sig))
    return hpf_ideal(hpf_ideal(lpf_out))

def run_pipeline_ideal(sig_i16):
    return integrate(square(derivative(bpf_ideal(sig_i16))))

# ── QRS detector (same for both pipelines) ────────────────────────────────
def detect_qrs(intg, alpha=3, npki_decay_shift=9, sb_factor=2.0):
    detections = []
    d1 = rising_d = 0
    SPKI = NPKI = 0
    rr_buf  = [360] * 8
    rr_ptr  = rr_cnt = warmup_cnt = blank_cnt = 0
    rr_sum  = 360 * 8
    ALPHA_SHIFT = 3
    NPKI_DECAY_SHIFT = npki_decay_shift

    for i, val in enumerate(intg.astype(np.int64)):
        val      = int(val)
        warmed   = warmup_cnt >= WARMUP
        if not warmed:
            warmup_cnt += 1

        peak_det = bool(rising_d) and (val <= d1)
        peak_val = int(d1)
        rising_d = int(val > d1)
        d1       = val

        in_refract = blank_cnt > TWP_SAMP
        in_twp     = 0 < blank_cnt <= TWP_SAMP
        if blank_cnt > 0:
            blank_cnt -= 1

        THRI1    = NPKI + ((SPKI - NPKI) >> 2) if SPKI >= NPKI else NPKI
        THRI2    = THRI1 >> 1
        THRI_TWP = THRI1 + (THRI1 >> 1)
        rr_avg   = rr_sum >> 3
        if sb_factor == 2.0:
            rr_miss = rr_avg << 1
        else:
            rr_miss = rr_avg + (rr_avg >> 1) + (rr_avg >> 3)
        sb       = warmed and (rr_cnt > rr_miss) and (rr_avg > 0)

        qrs_now = False
        if peak_det and not in_refract:
            thr   = THRI_TWP if in_twp else THRI1
            above = (peak_val > thr) or (sb and peak_val > THRI2)
            if above:
                SPKI = SPKI - (SPKI >> ALPHA_SHIFT) + (peak_val >> ALPHA_SHIFT)
                if warmed:
                    detections.append((i, rr_cnt))
                    rr_sum         = rr_sum - rr_buf[rr_ptr] + rr_cnt
                    rr_buf[rr_ptr] = rr_cnt
                    rr_ptr         = (rr_ptr + 1) % 8
                    rr_cnt         = 0
                    blank_cnt      = REFRACT + TWP_SAMP
                    qrs_now        = True
            else:
                NPKI = NPKI - (NPKI >> ALPHA_SHIFT) + (peak_val >> ALPHA_SHIFT)

        if not qrs_now:
            rr_cnt = min(rr_cnt + 1, 65535)
            if not in_refract and peak_det == False:
                NPKI = NPKI - (NPKI >> NPKI_DECAY_SHIFT) if NPKI > 0 else 0

    return detections

# ── Evaluation of QRS detection ──────────────────────────────────────────
def evaluate(det_samples, ref_samples):
    det, ref = sorted(det_samples), sorted(ref_samples)
    used, TP = set(), 0
    for d in det:
        cands = [i for i, r in enumerate(ref)
                 if abs(d - r) <= MATCH_WIN and i not in used]
        if cands:
            used.add(min(cands, key=lambda i: abs(d - ref[i])))
            TP += 1
    FP = len(det) - TP
    FN = len(ref) - TP
    Se  = TP / (TP + FN) if TP + FN > 0 else 0.0
    PPV = TP / (TP + FP) if TP + FP > 0 else 0.0
    F1  = 2 * Se * PPV / (Se + PPV) if Se + PPV > 0 else 0.0
    return TP, FP, FN, Se, PPV, F1

# ── Pre‑screener evaluation (hardware‑identical logic) ───────────────────
from collections import deque

def evaluate_prescreener(detections, cv_thresh=0.1, min_rr=200, max_rr=2000):
    """
    Improved pre‑screener: 8‑beat median, coefficient of variation (CV),
    absolute RR limits.
    """
    states = []
    rr_buffer = deque(maxlen=8)
    
    for (det_sample, rr) in detections:
        rr_buffer.append(rr)
        if len(rr_buffer) < 4:   # need at least 4 beats to classify (same as original)
            continue
        
        rr_arr = np.array(rr_buffer)
        median_rr = np.median(rr_arr)
        std_rr = np.std(rr_arr)
        cv = std_rr / median_rr if median_rr > 0 else 0
        
        any_too_short = any(r < min_rr for r in rr_buffer)
        any_too_long  = any(r > max_rr for r in rr_buffer)
        
        if any_too_short or any_too_long or cv > cv_thresh:
            state = 3          # SUSPICIOUS
        elif median_rr > 360:  # bradycardia
            state = 1
        elif median_rr < 216:  # tachycardia
            state = 2
        else:
            state = 0          # NORMAL
        states.append(state)
    
    suspicious_rate = sum(1 for s in states if s == 3) / len(states) * 100 if states else 0
    return states, suspicious_rate

# ── Pre‑screener confusion matrix with absolute counts ───────────────────
def evaluate_prescreener_confusion(detections, ann_samples, ann_symbols):
    """
    Returns:
        misclass_rate (float): percentage of true arrhythmic beats labelled NORMAL
        total_arrh (int): total number of true arrhythmic beats
        arrh_normal (int): number of arrhythmic beats misclassified as NORMAL
    """
    beat_to_class = {}
    for s, sym in zip(ann_samples, ann_symbols):
        if sym in NORMAL_SYMBOLS:
            cls = 'normal'
        else:
            cls = 'arrhythmia'
        beat_to_class[s] = cls

    pres_states, _ = evaluate_prescreener(detections)
    used_ann = set()
    confusion = defaultdict(lambda: defaultdict(int))

    for (det_sample, _), state in zip(detections, pres_states):
        best_dist = MATCH_WIN + 1
        best_ann = None
        for ann_s in beat_to_class.keys():
            if ann_s in used_ann:
                continue
            dist = abs(det_sample - ann_s)
            if dist < best_dist:
                best_dist = dist
                best_ann = ann_s
        if best_ann is not None and best_dist <= MATCH_WIN:
            used_ann.add(best_ann)
            true_cls = beat_to_class[best_ann]
            if state == 0:
                pred = 'normal'
            elif state in (1, 2):
                pred = 'brady_tachy'
            else:
                pred = 'suspicious'
            confusion[true_cls][pred] += 1

    all_ann = set(beat_to_class.keys())
    missed = all_ann - used_ann
    for ann_s in missed:
        true_cls = beat_to_class[ann_s]
        confusion[true_cls]['missed'] += 1

    arrh_normal = confusion['arrhythmia'].get('normal', 0)
    total_arrh = (confusion['arrhythmia'].get('normal', 0) +
                  confusion['arrhythmia'].get('brady_tachy', 0) +
                  confusion['arrhythmia'].get('suspicious', 0) +
                  confusion['arrhythmia'].get('missed', 0))
    misclass_rate = (arrh_normal / total_arrh * 100) if total_arrh else 0
    return misclass_rate, total_arrh, arrh_normal

# ── Main ─────────────────────────────────────────────────────────────────
def main():
    print(f"\n{'='*90}")
    print(f" MIT‑BIH Evaluation + Pre‑screener + Ideal HPF Comparison")
    print(f" THRESH={THRESH}  WARMUP={WARMUP}  N={N_SAMPLES} samples")
    print(f"{'='*90}")

    # Table header (detection + pre‑screener misclass rate)
    print(f"\n{'Rec':<5} {'Dataset':<5} {'Cat':<5} {'Description':<28} "
          f"{'GT':>5} {'TP':>5} {'FP':>5} {'FN':>5} "
          f"{'Se':>7} {'PPV':>7} {'F1':>7} {'Sus%':>6} {'Mis%':>6} {'t(s)':>5}")
    print("─" * 115)

    results = []
    agg = {'DS2': [0]*4, 'DS1': [0]*4, 'ALL': [0]*4}
    cat_agg = {}
    failed = []
    f1_approx_list = []   # for t‑test
    f1_ideal_list = []   # for t‑test

    for rec_id, (desc, cat, dataset) in RECORDS.items():
        t0 = time.time()
        try:
            record = wfdb.rdrecord(rec_id, pn_dir='mitdb', sampto=N_SAMPLES)
            sig_mv = record.p_signal[:, 0]

            ann = wfdb.rdann(rec_id, 'atr', pn_dir='mitdb', sampto=N_SAMPLES)
            ref_all = [s for s, sym in zip(ann.sample, ann.symbol)
                       if sym in BEAT_SYMBOLS and s < len(sig_mv)]
            ref_active = [s for s in ref_all if s >= WARMUP]

            sig_i16 = quantise(sig_mv)

            # ---- Approximate HPF pipeline ----
            intg_approx = run_pipeline_approx(sig_i16)
            detections_approx = detect_qrs(intg_approx)
            det_s_approx = [d for d, _ in detections_approx]
            TP_a, FP_a, FN_a, Se_a, PPV_a, F1_a = evaluate(det_s_approx, ref_active)

            # ---- Ideal HPF pipeline ----
            intg_ideal = run_pipeline_ideal(sig_i16)
            detections_ideal = detect_qrs(intg_ideal)
            det_s_ideal = [d for d, _ in detections_ideal]
            TP_i, FP_i, FN_i, Se_i, PPV_i, F1_i = evaluate(det_s_ideal, ref_active)

            f1_approx_list.append(F1_a)
            f1_ideal_list.append(F1_i)

            # Pre‑screener (using approximate detections)
            pres_states, susp_rate = evaluate_prescreener(detections_approx)
            mis_rate, total_arrh, arrh_normal = evaluate_prescreener_confusion(
                detections_approx, ann.sample, ann.symbol
            )

            elapsed = time.time() - t0
            gt = len(ref_active)

            print(f"{rec_id:<5} {dataset:<5} {cat:<5} {desc:<28} "
                  f"{gt:>5} {TP_a:>5} {FP_a:>5} {FN_a:>5} "
                  f"{Se_a:>6.1%} {PPV_a:>6.1%} {F1_a:>6.1%} {susp_rate:>5.1f}% {mis_rate:>5.1f}% {elapsed:>5.1f}")

            row = dict(rec=rec_id, dataset=dataset, cat=cat, desc=desc,
                       gt=gt, TP=TP_a, FP=FP_a, FN=FN_a,
                       Se=Se_a, PPV=PPV_a, F1=F1_a,
                       suspicious_rate=susp_rate,
                       prescreener_misclass_rate=mis_rate,
                       total_arrh=total_arrh,
                       arrh_normal=arrh_normal,
                       F1_ideal=F1_i)
            results.append(row)

            for key in (dataset, 'ALL'):
                agg[key][0] += gt
                agg[key][1] += TP_a
                agg[key][2] += FP_a
                agg[key][3] += FN_a

            if cat not in cat_agg:
                cat_agg[cat] = [0, 0, 0, 0]
            for j, v in enumerate([gt, TP_a, FP_a, FN_a]):
                cat_agg[cat][j] += v

        except Exception as e:
            print(f"{rec_id:<5} {dataset:<5} {cat:<5} {desc:<28}  ERROR: {e}")
            failed.append(rec_id)

    # ── Aggregate summaries ───────────────────────────────────────────────
    def print_agg_row(label, counts):
        gt, tp, fp, fn = counts
        Se  = tp / (tp + fn) if tp + fn > 0 else 0
        PPV = tp / (tp + fp) if tp + fp > 0 else 0
        F1  = 2*Se*PPV / (Se+PPV) if Se+PPV > 0 else 0
        print(f"{'─'*115}")
        print(f"{label:<5} {'':5} {'':5} {'':28} "
              f"{gt:>5} {tp:>5} {fp:>5} {fn:>5} "
              f"{Se:>6.1%} {PPV:>6.1%} {F1:>6.1%}")

    print_agg_row('DS2',  agg['DS2'])
    print_agg_row('DS1',  agg['DS1'])
    print_agg_row('ALL',  agg['ALL'])

    # ── Pre‑screener aggregate ────────────────────────────────────────────
    all_susp_rates = [r['suspicious_rate'] for r in results]
    overall_susp_rate = np.mean(all_susp_rates) if all_susp_rates else 0
    all_mis_rates = [r['prescreener_misclass_rate'] for r in results]
    overall_mis_rate = np.mean(all_mis_rates) if all_mis_rates else 0
    print(f"\n{'─'*50}")
    print(f" Pre‑screener aggregate SUSPICIOUS rate: {overall_susp_rate:.1f}%")
    print(f" Pre‑screener aggregate ARRHYTHMIC→NORMAL misclassification rate: {overall_mis_rate:.1f}%")
    print(f" (Averages across {len(results)} records)")

    # ── Detailed pre‑screener confusion table (absolute counts) ──────────
    print(f"\n{'─'*60}")
    print(" Pre‑screener detailed confusion (arrhythmic beats only)")
    print(f"{'Record':<6} {'Total Arrhy':>12} {'Misclass as NORMAL':>18} {'Misclass Rate':>14}")
    print("─" * 60)
    for r in results:
        tot = r['total_arrh']
        mis = r['arrh_normal']
        rate = (mis / tot * 100) if tot else 0
        print(f"{r['rec']:<6} {tot:>12} {mis:>18} {rate:>13.1f}%")

    # ── Ideal HPF comparison and paired t‑test ───────────────────────────
    if len(f1_approx_list) == len(f1_ideal_list) and len(f1_approx_list) > 1:
        f1_approx_arr = np.array(f1_approx_list)
        f1_ideal_arr = np.array(f1_ideal_list)
        diff = f1_ideal_arr - f1_approx_arr
        mean_diff = np.mean(diff)
        std_diff = np.std(diff)
        t_stat, p_value = ttest_rel(f1_approx_arr, f1_ideal_arr)
        print(f"\n{'─'*60}")
        print(" Ideal vs Approximate HPF comparison (F1 score)")
        print(f" Mean F1_ideal - F1_approx = {mean_diff:.4f}  (std={std_diff:.4f})")
        print(f" Paired t-test: t = {t_stat:.4f}, p = {p_value:.4f}")
        if p_value < 0.05:
            print(" → Statistically significant difference (p < 0.05)")
        else:
            print(" → No statistically significant difference (p ≥ 0.05)")
    else:
        print("\n Warning: insufficient paired data for t-test.")

    # ── Category breakdown ────────────────────────────────────────────────
    print(f"\n{'─'*55}")
    print(" Results by arrhythmia category")
    print(f"{'─'*55}")
    print(f"{'Category':<8} {'GT':>6} {'TP':>6} {'FP':>6} {'FN':>6} "
          f"{'Se':>7} {'PPV':>7} {'F1':>7}")
    print("─" * 55)
    for cat, (gt, tp, fp, fn) in sorted(cat_agg.items()):
        Se  = tp/(tp+fn) if tp+fn > 0 else 0
        PPV = tp/(tp+fp) if tp+fp > 0 else 0
        F1  = 2*Se*PPV/(Se+PPV) if Se+PPV > 0 else 0
        print(f"{cat:<8} {gt:>6} {tp:>6} {fp:>6} {fn:>6} "
              f"{Se:>6.1%} {PPV:>6.1%} {F1:>6.1%}")

    # ── Best and worst ────────────────────────────────────────────────────
    if results:
        best  = max(results, key=lambda r: r['F1'])
        worst = min(results, key=lambda r: r['F1'])
        print(f"\n Best F1 : Record {best['rec']}  "
              f"({best['desc']})  F1={best['F1']:.1%}")
        print(f" Worst F1: Record {worst['rec']}  "
              f"({worst['desc']})  F1={worst['F1']:.1%}")

    # ── Export CSV ────────────────────────────────────────────────────────
    if results:
        fname = f"results_thresh{THRESH}_N{N_SAMPLES}_full.csv"
        with open(fname, 'w', newline='') as f:
            writer = csv.DictWriter(f, fieldnames=results[0].keys())
            writer.writeheader()
            writer.writerows(results)
        print(f"\n Results saved to {fname}")

    if failed:
        print(f"\n Failed records: {', '.join(failed)}")

    print(f"\n Config: THRESH={THRESH}  WARMUP={WARMUP}  "
          f"TWP={TWP_SAMP}  WIN={WIN}  SHIFT={SHIFT}")
    print(f" Matching: ±{MATCH_WIN} samples = ±{MATCH_WIN/FS*1000:.0f} ms  "
          f"(AAMI EC57)\n")

if __name__ == "__main__":
    main()