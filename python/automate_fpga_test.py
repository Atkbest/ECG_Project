import serial
import time
import sys
import os
import csv
import wfdb
from collections import defaultdict

COM_PORT = 'COM6' 
BAUD_RATE = 115200

# --- Configuration ---
FS = 360
WARMUP = 756
MATCH_WIN = 54
BEAT_SYMBOLS = {'N','L','R','A','a','J','S','V','F','e','j','E','f','Q','!'}
NORMAL_SYMBOLS = {'N', 'L', 'R'}
RECORDS = ['100','103','105','111','113','117','121','123',
           '200','202','210','212','213','214','219','221',
           '222','228','231','232','233','234','108','109','207']

def evaluate_aami(det_samples, ref_samples, window=MATCH_WIN):
    det = sorted(det_samples)
    ref = sorted(ref_samples)
    used, TP = set(), 0

    for d in det:
        cands = [i for i, r in enumerate(ref) if abs(d - r) <= window and i not in used]
        if cands:
            best = min(cands, key=lambda i: abs(d - ref[i]))
            used.add(best)
            TP += 1

    FP = len(det) - TP
    FN = len(ref) - TP
    Se  = TP / (TP + FN) if TP + FN > 0 else 0.0
    PPV = TP / (TP + FP) if TP + FP > 0 else 0.0
    F1  = 2*Se*PPV / (Se+PPV) if Se+PPV > 0 else 0.0
    return TP, FP, FN, Se, PPV, F1

def main():
    os.makedirs('logs', exist_ok=True)
    results = []
    
    # QRS Aggregates
    agg_gt=agg_tp=agg_fp=agg_fn = 0
    
    # Pre-screener Aggregates
    global_valid_classifications = 0
    global_suspicious = 0
    global_arrh_normal = 0
    global_total_arrh = 0

    print(f"\n{'='*105}")
    print(f" AUTOMATED FPGA VERIFICATION (QRS + PRE-SCREENER) — AAMI EC57 (±{MATCH_WIN} samp)")
    print(f"{'='*105}")
    print(f"{'Rec':<5} {'GT':>5} {'Det':>5} | {'TP':>5} {'FP':>5} {'FN':>5} {'F1%':>7} | {'Sus%':>6} {'Misclass%':>9}")
    print("─"*105)

    try:
        with serial.Serial(COM_PORT, BAUD_RATE, timeout=2) as ser:
            for rec_id in RECORDS:
                bin_file = f'rec_{rec_id}.bin'
                if not os.path.exists(bin_file):
                    print(f"[WARNING] {bin_file} not found. Skipping...")
                    continue

                # 1. Wait for Zynq to be ready
                while True:
                    line = ser.readline().decode('utf-8', errors='ignore').strip()
                    if "READY_FOR_DATA" in line: break

                # 2. Handshake and upload data
                ser.write(b'\xAA\xBB\xCC\xDD')
                time.sleep(0.1)
                
                with open(bin_file, 'rb') as f:
                    data = f.read()
                    chunk_size = 16 
                    for i in range(0, len(data), chunk_size):
                        chunk = data[i:i+chunk_size]
                        ser.write(chunk)
                        if len(chunk) < chunk_size: break
                        
                        while True:
                            ack = ser.read()
                            if ack == b'K': break
                            elif ack == b'':
                                print(f"\n[ERROR] Deadlock on record {rec_id}!")
                                sys.exit(1)

                # 3. Capture Results
                det_events = []
                log_lines = []
                capture = False
                
                while True:
                    line = ser.readline().decode('utf-8', errors='ignore').strip()
                    if "EVENTS_START" in line:
                        capture = True
                        continue
                    if "EVENTS_END" in line:
                        break
                    if capture and line:
                        log_lines.append(line)
                        parts = line.split(',')
                        if len(parts) >= 3:
                            s_idx = int(parts[0])
                            if s_idx >= WARMUP:
                                det_events.append({
                                    'sample': s_idx, 
                                    'rr': int(parts[1]), 
                                    'class': int(parts[2])
                                })

                # Save individual record log
                with open(f'logs/uart_log_{rec_id}.txt', 'w') as log_file:
                    log_file.write("\n".join(log_lines))

                det_samples = [e['sample'] for e in det_events]

                # 4. Fetch Ground Truth using wfdb
                ann = wfdb.rdann(rec_id, 'atr', pn_dir='mitdb', sampto=650000)
                ref_samples = []
                beat_to_class = {}
                for s, sym in zip(ann.sample, ann.symbol):
                    if sym in BEAT_SYMBOLS and WARMUP <= s < 650000:
                        ref_samples.append(s)
                        beat_to_class[s] = 'normal' if sym in NORMAL_SYMBOLS else 'arrhythmia'
                
                # 5. QRS Evaluation
                TP, FP, FN, Se, PPV, F1 = evaluate_aami(det_samples, ref_samples)
                agg_gt += len(ref_samples); agg_tp += TP; agg_fp += FP; agg_fn += FN

                # 6. Pre-screener Evaluation
                used_ann = set()
                confusion = defaultdict(lambda: defaultdict(int))
                valid_class = 0
                total_susp = 0

                for event in det_events:
                    det_s = event['sample']
                    hw_state = event['class']
                    
                    if hw_state == 255: continue 
                    
                    valid_class += 1
                    if hw_state == 3: total_susp += 1

                    best_dist = MATCH_WIN + 1
                    best_ann = None
                    for ann_s in beat_to_class.keys():
                        if ann_s in used_ann: continue
                        dist = abs(det_s - ann_s)
                        if dist < best_dist:
                            best_dist = dist
                            best_ann = ann_s
                            
                    if best_ann is not None and best_dist <= MATCH_WIN:
                        used_ann.add(best_ann)
                        true_cls = beat_to_class[best_ann]
                        if hw_state == 0: pred = 'normal'
                        elif hw_state in (1, 2): pred = 'brady_tachy'
                        else: pred = 'suspicious'
                        confusion[true_cls][pred] += 1

                # Calculate Misses
                arrh_normal = confusion['arrhythmia'].get('normal', 0)
                total_arrh = (confusion['arrhythmia'].get('normal', 0) +
                              confusion['arrhythmia'].get('brady_tachy', 0) +
                              confusion['arrhythmia'].get('suspicious', 0))
                
                # Calculate Rates
                misclass_rate = (arrh_normal / total_arrh * 100) if total_arrh > 0 else 0.0
                susp_rate = (total_susp / valid_class * 100) if valid_class > 0 else 0.0

                # Accumulate for Global Stats
                global_valid_classifications += valid_class
                global_suspicious += total_susp
                global_arrh_normal += arrh_normal
                global_total_arrh += total_arrh

                # Print Row
                print(f"{rec_id:<5} {len(ref_samples):>5} {len(det_samples):>5} | "
                      f"{TP:>5} {FP:>5} {FN:>5} {F1:>7.1%} | {susp_rate:>5.1f}% {misclass_rate:>8.1f}%")
                
                results.append(dict(rec=rec_id, gt=len(ref_samples), det=len(det_samples),
                                    TP=TP, FP=FP, FN=FN, Se=Se, PPV=PPV, F1=F1,
                                    susp_rate=susp_rate, misclass_rate=misclass_rate))

    except Exception as e:
        print(f"\nConnection Error: {e}")
        sys.exit(1)

    # 7. Global Summaries
    Se_a  = agg_tp/(agg_tp+agg_fn) if agg_tp+agg_fn > 0 else 0
    PPV_a = agg_tp/(agg_tp+agg_fp) if agg_tp+agg_fp > 0 else 0
    F1_a  = 2*Se_a*PPV_a/(Se_a+PPV_a) if Se_a+PPV_a > 0 else 0
    
    global_susp_rate = (global_suspicious / global_valid_classifications * 100) if global_valid_classifications > 0 else 0.0
    global_misclass_rate = (global_arrh_normal / global_total_arrh * 100) if global_total_arrh > 0 else 0.0

    print("─"*105)
    print(f"{'ALL':<5} {agg_gt:>5} {agg_tp+agg_fp:>5} | "
          f"{agg_tp:>5} {agg_fp:>5} {agg_fn:>5} {F1_a:>7.1%} | {global_susp_rate:>5.1f}% {global_misclass_rate:>8.1f}%")
    
    with open('hardware_results_all.csv', 'w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=results[0].keys())
        w.writeheader(); w.writerows(results)
    print("\nLogs saved to /logs directory. Final results saved to hardware_results_all.csv")

if __name__ == '__main__':
    main()