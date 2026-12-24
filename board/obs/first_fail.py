#!/usr/bin/env python3
"""sic10: first failing boundary per slot (hardware version of the v107 per-stage result code).

  python3 first_fail.py cap.bin [--epoch N] [--host-tb host_tb.csv]

Per slot, walk B05 -> B07 -> B10 -> B12 -> B13 -> B14 -> B15 and report the first boundary that is
  OBS_DROP     record dropped by the observer      -> observation incomplete: ABSTAIN (no decision)
  NOT_REACHED  slot never closed at this boundary  -> lost here (or still in flight at capture end)
  TRUNC        closed by idle timeout (no TLAST)   -> truncated slot
  ALIGN        latency off its median              -> slot created/destroyed upstream
  BEATS        beat count differs from this boundary's mode in the epoch
Otherwise OK.  --host-tb (csv: tb_header_hex,crc_hex,...) marks B15 CRC mismatches as CRC (T1 closure).
"""
import argparse, csv
from collections import Counter
from obs_records import SLOT_CHAIN
from obs_join import load, by_tap, slot_table, summarize

def classify(rows, chain):
    modes = {}
    for c in chain:
        b = Counter(r.get(c + ".beats") for r in rows if r.get(c) == "OK")
        modes[c] = b.most_common(1)[0][0] if b else None
    out = []
    for r in rows:
        code, where = "OK", "-"
        for c in chain:
            st = r.get(c, "NOT_REACHED")
            if st == "OK" and modes[c] is not None and r.get(c + ".beats") != modes[c]:
                st = "BEATS"
            if st != "OK":
                code, where = st, c
                break
        out.append((r["seq"], code, where))
    return out, modes

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cap"); ap.add_argument("--epoch", type=int); ap.add_argument("--host-tb")
    ap.add_argument("--csv")
    a = ap.parse_args()
    f = load(a.cap)
    eps, probs = summarize(f)
    ep = a.epoch if a.epoch is not None else eps[-1]
    taps = by_tap(f, ep)
    rows, lat, _R = slot_table(taps)
    chain = [c for c in SLOT_CHAIN if c in taps]
    res, modes = classify(rows, chain)
    host = {}
    if a.host_tb:
        for row in csv.reader(open(a.host_tb)):
            if row and not row[0].startswith("#"):
                host[int(row[0], 16)] = int(row[1], 16)
    if host:
        for i, (sq, code, where) in enumerate(res):
            r = rows[sq]
            if code == "OK" and "B15_0.w7" in r and r["B15_0.w7"] in host and host[r["B15_0.w7"]] != r["B15_0.w6"]:
                res[i] = (sq, "CRC", "B15_0")
    print("epoch %d  slots %d  beat modes %s" % (ep, len(res), modes))
    c = Counter((code, where) for _, code, where in res)
    for (code, where), n in sorted(c.items(), key=lambda x: -x[1]):
        print("  %-12s @ %-9s %d" % (code, where, n))
    if a.csv:
        with open(a.csv, "w", newline="") as fh:
            w = csv.writer(fh); w.writerow(["seq", "first_fail", "boundary"]); w.writerows(res)
        print("wrote", a.csv)

if __name__ == "__main__":
    main()
