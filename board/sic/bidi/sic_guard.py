#!/usr/bin/env python3
"""SIC guard: fast recovery after converter events, for the normal two-way flow.  Claude 2026-11-20 (HANDOFF_20261120c 3.1-2).
  sudo <pynq python> sic_guard.py --obs <capture being written by obs_reader (needs BID 0x0C, EN_MASK bit 24, i.e. BIT=sic9xc)>
                                  --log <jsonl> [--dry] [--refit-min-s 10] [--s2-db -20] [--eps-db -20]
Decision rule: sic_guard_core.Guard (S2 trigger -> g / eps -> 'gain' | 'noop' | 'refit'); validated offline on E1T1 (guard_replay.py).
  gain : coefficients <- g * coefficients, committed with the SIC on (E1T1: 0.02-0.4 s, 4-6x fewer bad slots than a refit)
  refit: SicHw.fit + load + enable (SIC off ~1.3 s), at most once per --refit-min-s; on failure the old delay is restored, SIC on
  noop : logged only
Single writer: every loop reads the coefficient registers back; a change not made here (orchestrate2 calibration, sic_api track,
manual) blocks the guard for HOLD_S, and nothing happens while the SIC is off.  --dry: decisions are logged, nothing is written.
SAFETY (as sic_api.py): touches the PL only while fdx_bidi_claude runs, exits 15 s after it ends; recover.sh stops it before a reload
(pattern [s]ic_guard in OBSP) and restarts it afterwards on the new capture."""
import argparse, json, os, subprocess, sys, time
import numpy as np
W = '/home/xilinx/claude_nlsg_20261110'; HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, W); sys.path.insert(0, os.path.join(W, 'rfknob')); sys.path.insert(0, HERE)
import sic_guard_core as G
K, SH, SHX = 8, 10, 16


def tsdiff(a, b): return G.tsdiff(a, b)


def solve_v3(rd, rx, nmin, re=None):
    if nmin < 5000 or rx[0].real <= 0: return None
    R = np.array([[rx[i - j] if i >= j else np.conj(rx[j - i]) for j in range(K)] for i in range(K)]) + 1e-2 * rx[0].real * np.eye(K)
    return np.linalg.solve(R, rd), (np.linalg.solve(R, re) if re is not None else None)


class XcTail:
    """tail the capture file; complete BID 0x0C v3 window triples -> (ts, h, dh).  Same parsing as feat/obs/e1_events.py (E1T1)."""
    def __init__(self, path):
        self.path, self.win, self.v3 = path, [], {}
        try: self.off = os.path.getsize(path) // 32 * 32
        except OSError: self.off = 0
        self.buf = np.zeros((0, 8), dtype=np.uint32)

    def poll(self):
        """-> list of new (ts, h, dh)"""
        out = []
        try: sz = os.path.getsize(self.path)
        except OSError: return out
        if sz < self.off: return out                           # trimmed by bidi_run.sh (truncate -s 0): the writer continues at its offset
        n = min((sz - self.off) // 32 * 32, 4 << 20)
        if n <= 0: return out
        with open(self.path, 'rb') as f:
            f.seek(self.off); b = f.read(n)
        self.off += n
        a = np.frombuffer(b, dtype='<u4').reshape(-1, 8); a = a[(a[:, 0] & 0xFF) == 0x0C]
        a = np.concatenate([self.buf, a]) if len(self.buf) else a
        if not len(a): return out
        seq = a[:, 1].astype(np.int64); item = (a[:, 4] >> 16) & 0xFF
        o = np.lexsort((item, seq)); a, seq, item = a[o], seq[o], item[o]
        us, st, cn = np.unique(seq, return_index=True, return_counts=True)
        done = cn == K + 2; last = us.max()
        self.buf = a[np.isin(seq, us[(~done) & (us >= last - 1)])]
        st, us = st[done], us[done]
        if len(us):
            A = a[st[:, None] + np.arange(K + 2)[None, :]]
            sel = ((A[:, 0, 4] >> 8) & 3).astype(int)
            w6 = A[:, :K, 6].astype(np.int64); w6 = w6 - ((w6 & 0x80000000) << 1)
            w7 = A[:, :K, 7].astype(np.int64); w7 = w7 - ((w7 & 0x80000000) << 1)
            nw = A[:, K + 1, 6].astype(np.int64)
            V = (w6 + 1j * w7) * np.where(sel == 2, 2.0 ** SHX, 2.0 ** SH)[:, None] / np.maximum(nw, 1)[:, None] * 65536.0
            for j in range(len(us)):
                q = int(us[j]); self.v3[q] = (int(sel[j]), V[j], int(nw[j]), int(A[j, 0, 2]))
                if sel[j] == 2:
                    a1, a2 = self.v3.get(q - 1), self.v3.get(q - 2)
                    if a1 and a2 and a1[0] == 1 and a2[0] == 0:
                        hd = solve_v3(a1[1], V[j], min(a1[2], a2[2], int(nw[j])), a2[1])
                        if hd is not None and hd[1] is not None: out.append((a1[3], hd[0], hd[1]))
            for q in [q for q in self.v3 if q < last - 4]: del self.v3[q]
        return out


def fdx(): return subprocess.run(['pgrep', '-f', 'build/[f]dx_bidi_claude'], capture_output=True).returncode == 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--obs', required=True); ap.add_argument('--log', required=True); ap.add_argument('--dry', action='store_true')
    ap.add_argument('--refit-min-s', type=float, default=10.0); ap.add_argument('--s2-db', type=float, default=G.S2_TRIG_DB)
    ap.add_argument('--eps-db', type=float, default=G.EPS_DB); ap.add_argument('--hold-s', type=float, default=G.HOLD_S)
    # 2026-11-20 (adaptation study): refit in the background when the median S2 of the last --bg-win-s stays above --bg-refit-db
    # (default off).  The gain-only path leaves ~3 dB (eps); this takes it back at the price of ~1.3 s with the SIC off.
    ap.add_argument('--bg-refit-db', type=float, default=None); ap.add_argument('--bg-win-s', type=float, default=3.0)
    a = ap.parse_args()
    from sic_ctl import Sic
    from rfknob_sweep import SicHw
    f = open(a.log, 'a')
    def L(o): o['t'] = round(time.time(), 3); o['mono_ns'] = time.monotonic_ns(); f.write(json.dumps(o) + '\n'); f.flush()
    s = Sic(); hw = SicHw(); lim = (1 << (s.cw - 1)) - 1
    def coef(): return [(s._s(s.rd(0x100 + 8 * k)), s._s(s.rd(0x104 + 8 * k))) for k in range(s.taps)]
    g = G.Guard(S2_TRIG_DB=a.s2_db, EPS_DB=a.eps_db, HOLD_S=a.hold_s)
    xt = None; last = None; off_since = time.monotonic(); last_refit = -1e9; was_en = 0; n = dict(win=0, gain=0, noop=0, refit=0, ext=0)
    L(dict(start=True, obs=a.obs, dry=a.dry, p=g.p, refit_min_s=a.refit_min_s, bg_refit_db=a.bg_refit_db, bg_win_s=a.bg_win_s))
    t_stat = time.monotonic(); t_s2 = time.monotonic(); s2buf = []; bgq = []
    while True:
        if not fdx():
            if time.monotonic() - off_since > 15: L(dict(exit='fdx gone', n=n)); return
            time.sleep(0.5); continue
        off_since = time.monotonic()
        if xt is None:
            if not os.path.exists(a.obs): time.sleep(0.5); continue
            xt = XcTail(a.obs)
        new = xt.poll()
        en = s.rd(0x08) & 1; c = coef()
        if last is not None and c != last:
            n['ext'] += 1; g.block(a.hold_s); L(dict(ext_write=True, sic=en))
        last = c
        if not en:
            was_en = 0; s2buf = []; time.sleep(0.05); continue
        if not was_en: g.block(a.hold_s); was_en = 1          # just switched on: let the new state settle
        for (ts, h, dh) in new:
            n['win'] += 1; v2 = G.s2_db(h, dh); s2buf.append(v2); bgq.append((time.monotonic(), v2))
            r = g.feed(ts, h, dh)
            if not r: continue
            act = r['action']; gc = r.pop('g'); ev = dict(r, win_ts=int(ts))
            if act == 'refit' and time.monotonic() - last_refit < a.refit_min_s:
                ev['action'] = act = 'refit_deferred'; g.block(a.hold_s)
            if a.dry or act in ('noop', 'refit_deferred'):
                if act in n: n[act] += 1
                ev['dry'] = a.dry; L(ev); continue
            if act == 'gain':
                nc = [(int(max(-lim, min(lim, round((gc * complex(re, im)).real)))), int(max(-lim, min(lim, round((gc * complex(re, im)).imag))))) for re, im in c]
                m0 = time.monotonic_ns(); s.set_coef(nc); ev['upd_ms'] = (time.monotonic_ns() - m0) / 1e6
                ev['coef_old'] = c; ev['coef_new'] = nc; n['gain'] += 1
            else:
                d0 = s.rd(0x10); m0 = time.monotonic_ns()
                try:
                    fr = hw.fit(4, 2); hw.load(fr); hw.enable(True); ev.update(fit_inband_dB=fr.get('fit_inband_dB'), cfg_delay=fr.get('cfg_delay'))
                except Exception as e:
                    s.wr(0x10, d0); s.set_coef(c); s.wr(0x08, 1); ev.update(err=str(e)[:120])
                ev['refit_ms'] = (time.monotonic_ns() - m0) / 1e6; last_refit = time.monotonic(); n['refit'] += 1
            last = coef(); g.block(a.hold_s); L(ev)
            break                                              # windows after a write describe the old state: drop the rest
        tm = time.monotonic(); bgq[:] = [q for q in bgq if tm - q[0] < a.bg_win_s]
        if (a.bg_refit_db is not None and not a.dry and len(bgq) >= 20 and tm - bgq[0][0] > 0.8 * a.bg_win_s and tm - last_refit > a.refit_min_s
                and float(np.median([q[1] for q in bgq])) > a.bg_refit_db and g.block_until is not None and g.mono >= g.block_until):
            ev = dict(action='bg_refit', s2_med_db=round(float(np.median([q[1] for q in bgq])), 2), n=len(bgq)); c = coef(); d0 = s.rd(0x10); m0 = time.monotonic_ns()
            try:
                fr = hw.fit(4, 2); hw.load(fr); hw.enable(True); ev.update(fit_inband_dB=fr.get('fit_inband_dB'), cfg_delay=fr.get('cfg_delay'))
            except Exception as e:
                s.wr(0x10, d0); s.set_coef(c); s.wr(0x08, 1); ev.update(err=str(e)[:120])
            ev['refit_ms'] = (time.monotonic_ns() - m0) / 1e6; last_refit = time.monotonic(); n['refit'] += 1
            last = coef(); g.block(a.hold_s); bgq[:] = []; L(ev)
        if time.monotonic() - t_s2 > 10 and s2buf:   # 2026-11-20: xc cancellation series for the step study (HANDOFF_20261120c 3.1-3)
            v = np.array(s2buf); L(dict(s2=dict(n=len(v), med=round(float(np.median(v)), 2), p10=round(float(np.percentile(v, 10)), 2),
                                             p90=round(float(np.percentile(v, 90)), 2), max=round(float(v.max()), 2)), sic=int(en)))
            s2buf = []; t_s2 = time.monotonic()
        if time.monotonic() - t_stat > 30: L(dict(stat=n)); t_stat = time.monotonic()
        time.sleep(0.05)


if __name__ == '__main__':
    main()
