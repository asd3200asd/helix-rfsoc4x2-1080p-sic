#!/usr/bin/env python3
"""sic10: join observer records into one row per slot (and per window for continuous taps).

  python3 obs_join.py cap.bin [--csv slots.csv] [--win-csv win.csv]

Slot identity: within one epoch every TLAST boundary numbers its whole slots 0,1,2,... from the
first slot that starts after ARM.  If no slot is created or destroyed between boundaries, slot k at
B05 is slot k at B07 ... B15 (a boundary with R records per slot: records k*R .. k*R+R-1).  That assumption is CHECKED, not trusted: the latency
ts_first(Bx,k) - ts_first(B05,k) must stay within --lat-tol cycles of its median, otherwise the
row is flagged ALIGN (a slot was lost/merged/split upstream of Bx).
Missing records are classified with the identity contract: a seq gap covered by drops_since is an
observer drop (OBS_DROP: observation incomplete -> abstain); a seq beyond the boundary's last seq
is NOT_REACHED.
"""
import argparse, csv, sys
import numpy as np
from obs_records import decode, fields, TAPS, SLOT_CHAIN, CLK_HZ, FLAG_IDLE, check_identity, unwrap_ts

NAME2BID = {v[0]: k for k, v in TAPS.items()}


def load(path):
    raw = open(path, "rb").read()
    return fields(decode(raw))


def by_tap(f, epoch):
    out = {}
    for bid, (nm, cm, win) in TAPS.items():
        m = (f["bid"] == bid) & (f["epoch"] == epoch)
        if not m.any():
            continue
        idx = np.nonzero(m)[0]
        out[nm] = {k: v[idx] for k, v in f.items()}
        out[nm]["ts_first_u"] = unwrap_ts(out[nm]["ts_first"])
        out[nm]["ts_last_u"] = unwrap_ts(out[nm]["ts_last"])
    return out


def dropped_seqs(t):
    """seq numbers that the tap closed but whose record was dropped (from drops_since)."""
    s = set()
    for sq, ds in zip(t["seq"], t["drops_since"]):
        for k in range(int(sq) - int(ds), int(sq)):
            s.add(k)
    return s


def slot_table(taps, lat_tol=2000, lat_tol_multi=4000):
    """One row per slot.  A boundary may close R records per slot (B15: R=2 TB windows; 2026-11-18, T1B3):
    R = round(records at the boundary / records at B05), slot k = records seq k*R .. k*R+R-1.
    Fields (.beats/.ts/.lat/...) are those of the slot's first record; .n = records present.
    lat_tol_multi: latency tolerance for R>1 boundaries (B15 sits behind the LDPC decoder: 32616-35650 cycles in T1B3)."""
    ref = taps.get("B05_I")
    if ref is None:
        return [], {}, {}
    chain = [c for c in SLOT_CHAIN if c in taps]
    n = int(ref["seq"].max()) + 1
    nseq = {c: int(taps[c]["seq"].max()) + 1 for c in chain}
    R = {c: max(1, int(round(nseq[c] / n))) for c in chain}
    idx = {c: {int(s): i for i, s in enumerate(taps[c]["seq"])} for c in chain}
    drops = {c: dropped_seqs(taps[c]) for c in chain}
    # IDLE-closed records: only unusual ones count as TRUNC (a position that is normally closed by idle is not a fault)
    idle_norm = {}
    for c in chain:
        t = taps[c]; idl = (t["flags"] & FLAG_IDLE) != 0; pos = t["seq"] % R[c]
        idle_norm[c] = [bool(idl[pos == j].mean() > 0.5) if (pos == j).any() else False for j in range(R[c])]
    # median latency vs B05 per boundary (first record of the slot, over slots present at both)
    lat_med = {}
    for c in chain:
        common = [k for k in idx["B05_I"] if k * R[c] in idx[c]]
        if common:
            d = [taps[c]["ts_first_u"][idx[c][k * R[c]]] - ref["ts_first_u"][idx["B05_I"][k]] for k in common[:2000]]
            lat_med[c] = float(np.median(d))
    rows = []
    for k in range(n):
        row = {"seq": k}
        for c in chain:
            r = R[c]; t = taps[c]; ss = range(k * r, k * r + r)
            have = [s for s in ss if s in idx[c]]
            if r > 1: row[c + ".n"] = len(have)
            if k * r in idx[c]:
                i = idx[c][k * r]
                row[c + ".beats"] = int(t["beats"][i]); row[c + ".flags"] = int(t["flags"][i])
                row[c + ".ts"] = int(t["ts_first_u"][i]); row[c + ".stall"] = int(t["stall"][i])
                row[c + ".w6"] = int(t["w6"][i]); row[c + ".w7"] = int(t["w7"][i])
            if len(have) == r:
                st = "OK"
                if any(bool(t["flags"][idx[c][s]] & FLAG_IDLE) and not idle_norm[c][s - k * r] for s in ss): st = "TRUNC"
                if c != "B05_I" and k in idx["B05_I"] and c in lat_med:
                    lat = t["ts_first_u"][idx[c][k * r]] - ref["ts_first_u"][idx["B05_I"][k]]
                    row[c + ".lat"] = int(lat)
                    if abs(lat - lat_med[c]) > (lat_tol if r == 1 else lat_tol_multi): st = "ALIGN"
                row[c] = st
            elif all((s in idx[c]) or (s in drops[c]) for s in ss):
                row[c] = "OBS_DROP"
            elif any(s >= nseq[c] for s in ss):
                row[c] = "NOT_REACHED"
            else:
                row[c] = "ABSENT"          # never closed although later slots were: impossible by contract
        rows.append(row)
    return rows, lat_med, R


def window_table(taps):
    """continuous taps: per window power (dB rel. full scale^2 per beat) and SIC cancellation B00->B01."""
    out = {}
    for nm in ("B00_I", "B00_Q", "B01_I", "B01_Q", "B02_I", "B02_Q", "B04_0", "B04_1", "B04_2", "B04_3"):
        if nm not in taps: continue
        t = taps[nm]
        p = t["w6"].astype(np.float64) * 256.0 / np.maximum(t["beats"], 1)   # sum x^2 per beat (all lanes)
        out[nm] = dict(seq=t["seq"], pdb=10 * np.log10(np.maximum(p, 1e-9)), peak=t["w7"] >> 16, clips=t["w7"] & 0xFFFF,
                       sat=(t["w6"] == 0xFFFFFFFF))
    canc = None
    if "B00_I" in out and "B01_I" in out:
        a, b = out["B00_I"], out["B01_I"]
        common, ia, ib = np.intersect1d(a["seq"], b["seq"], return_indices=True)
        canc = dict(seq=common, db=a["pdb"][ia] - b["pdb"][ib])
    return out, canc


def summarize(f):
    eps = sorted(set(int(e) for e in f["epoch"]))
    print("records %d epochs %s" % (len(f["bid"]), eps))
    probs = check_identity(f)
    print("identity problems:", sum(len(v) for v in probs.values()), {k: v[:3] for k, v in list(probs.items())[:5]})
    return eps, probs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cap"); ap.add_argument("--epoch", type=int)
    ap.add_argument("--csv"); ap.add_argument("--win-csv"); ap.add_argument("--lat-tol", type=int, default=2000)
    ap.add_argument("--lat-tol-multi", type=int, default=4000, help="latency tolerance for boundaries with R>1 records per slot (B15)")
    a = ap.parse_args()
    f = load(a.cap)
    eps, probs = summarize(f)
    ep = a.epoch if a.epoch is not None else eps[-1]
    taps = by_tap(f, ep)
    rows, lat, R = slot_table(taps, a.lat_tol, a.lat_tol_multi)
    print("epoch %d: %d slots; median latency vs B05 (cycles): %s" % (ep, len(rows), {k: round(v) for k, v in lat.items()}))
    from collections import Counter
    for c in [c for c in SLOT_CHAIN if c in taps]:
        cnt = Counter(r.get(c, "-") for r in rows)
        bt = Counter(r.get(c + ".beats") for r in rows if c + ".beats" in r).most_common(3)
        print("  %-9s R=%d %s  beats(top)=%s" % (c, R[c], dict(cnt), bt))
    chain = [c for c in SLOT_CHAIN if c in taps]
    print("  slots %d: complete chain %d, with OBS_DROP %d, ABSENT/NOT_REACHED %d, ALIGN %d, TRUNC %d" % (
        len(rows), sum(all(r.get(c) == "OK" for c in chain) for r in rows),
        sum(any(r.get(c) == "OBS_DROP" for c in chain) for r in rows),
        sum(any(r.get(c) in ("ABSENT", "NOT_REACHED") for c in chain) for r in rows),
        sum(any(r.get(c) == "ALIGN" for c in chain) for r in rows), sum(any(r.get(c) == "TRUNC" for c in chain) for r in rows)))
    win, canc = window_table(taps)
    for nm, w in win.items():
        if len(w["pdb"]):
            print("  %-6s windows=%d  P=%.1f dB (p5 %.1f, p95 %.1f)  peak max=%d clips=%d sat=%d" % (
                nm, len(w["pdb"]), np.median(w["pdb"]), np.percentile(w["pdb"], 5), np.percentile(w["pdb"], 95),
                int(w["peak"].max()), int(w["clips"].sum()), int(w["sat"].sum())))
    if canc is not None and len(canc["db"]):
        print("  SIC cancellation B00_I/B01_I per window: median %.1f dB (p5 %.1f, p95 %.1f), n=%d" % (
            np.median(canc["db"]), np.percentile(canc["db"], 5), np.percentile(canc["db"], 95), len(canc["db"])))
        # the SIC only removes power while the local transmitter is on: most windows hold no local TX (0.0 dB).
        act = canc["db"][canc["db"] > 0.1]
        print("    windows with cancellation > 0.1 dB: %.1f %% (about the local TX duty if the SIC is on; 0 %% = SIC off)%s; < -0.1 dB: %.2f %%" % (
            100.0 * len(act) / len(canc["db"]),
            ", there median %.1f dB (p90 %.1f, max %.1f)" % (np.median(act), np.percentile(act, 90), act.max()) if len(act) else "",
            100.0 * np.mean(canc["db"] < -0.1)))
    if a.csv and rows:
        keys = sorted(set(k for r in rows for k in r), key=lambda k: (k != "seq", k))
        with open(a.csv, "w", newline="") as fh:
            w = csv.DictWriter(fh, keys); w.writeheader(); w.writerows(rows)
        print("wrote", a.csv)
    if a.win_csv and canc is not None:
        np.savetxt(a.win_csv, np.c_[canc["seq"], canc["db"]], delimiter=",", header="win_seq,cancel_db", comments="")
        print("wrote", a.win_csv)


if __name__ == "__main__":
    main()
