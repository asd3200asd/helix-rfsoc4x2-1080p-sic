#!/usr/bin/env python3
"""SIC guard: decision core shared by the on-board service and the offline replay.  Claude 2026-11-20 (HANDOFF_20261120c 3.1-2).
Input per xc window (sic9xc, BID 0x0C, three-window v3 solve as in feat/obs/e1_events.py): ts (FPGA TS ticks), h (SI channel at the SIC
input), dh (what the SIC leaves).  h_sic = h - dh is what the loaded coefficients cancel.
  S2  = |dh|^2 / |h|^2                      (E1T1: steady -24..-30 dB, after a DSA/VOP event -7..-11 dB, SIC off ~0 dB)
  g   = <h_sic, h> / <h_sic, h_sic>         (complex: covers gain AND common phase, i.e. DSA/VOP and NCO-reset events alike)
  eps = |h - g h_sic|^2 / |h|^2             (what is left after the gain/phase-only correction)
Rule:
  - ignore windows while the guard is blocked (SIC off, calibration / another writer active, < HOLD_S after an own write, after a reload)
  - trigger when the median S2 of the last TRIG_N windows > S2_TRIG_DB
  - then collect >= FIT_N windows newer than the trigger (+ SETTLE_S); if too few within WAIT_S: keep waiting (no blind refit)
  - eps < EPS_DB -> action 'gain' (coef *= g), or 'noop' when g is within NOOP_DB / NOOP_DEG of 1; else 'refit' (propagation changed)
"""
import numpy as np

S2_TRIG_DB, TRIG_N, FIT_N, SETTLE_S, WAIT_S, HOLD_S, EPS_DB = -20.0, 3, 3, 0.005, 1.0, 0.5, -20.0
NOOP_DB, NOOP_DEG = 0.3, 2.0   # |g| within +-0.3 dB and +-2 deg -> 'noop' (E1T1 replay: the 7 false triggers all had |g| < 0.2 dB, < 1.2 deg)
FS_TICK = 245.76e6


def tsdiff(a, b):
    d = (int(a) - int(b)) & 0xFFFFFFFF
    return d - (1 << 32) if d & 0x80000000 else d


def db(x): return float(10 * np.log10(max(float(x), 1e-15)))


def s2_db(h, dh): return db(np.sum(abs(dh) ** 2) / max(np.sum(abs(h) ** 2), 1e-30))


def gain_eps(wins):
    """wins: list of (h, dh) -> (g, eps_db) from the median h and dh"""
    H = np.array([w[0] for w in wins]); D = np.array([w[1] for w in wins])
    ha = np.median(H.real, 0) + 1j * np.median(H.imag, 0); da = np.median(D.real, 0) + 1j * np.median(D.imag, 0)
    hs = ha - da
    g = np.vdot(hs, ha) / np.vdot(hs, hs)
    return complex(g), db(np.sum(abs(ha - g * hs) ** 2) / np.sum(abs(ha) ** 2))


class Guard:
    def __init__(self, **kw):
        self.p = dict(S2_TRIG_DB=S2_TRIG_DB, TRIG_N=TRIG_N, FIT_N=FIT_N, SETTLE_S=SETTLE_S, WAIT_S=WAIT_S, HOLD_S=HOLD_S, EPS_DB=EPS_DB)
        self.p.update(kw)
        self.recent, self.trig_ts, self.after, self.block_until, self.mono, self.last_ts = [], None, [], None, 0, None

    def block(self, seconds):
        """owner calls this for its own write, a calibration, a reload ...: ignore windows for `seconds` from the newest seen"""
        self.block_until = self.mono + int(seconds * FS_TICK); self.recent = []; self.trig_ts = None; self.after = []

    def feed(self, ts, h, dh):
        """one window -> None or dict(action='gain'|'refit', g, eps_db, s2_db, n, wait_s)"""
        if self.last_ts is not None: self.mono += max(tsdiff(ts, self.last_ts), 0)
        self.last_ts = ts
        if self.block_until is not None and self.mono < self.block_until: return None
        s2 = s2_db(h, dh); p = self.p
        if self.trig_ts is None:
            self.recent = (self.recent + [s2])[-p['TRIG_N']:]
            if len(self.recent) == p['TRIG_N'] and float(np.median(self.recent)) > p['S2_TRIG_DB']:
                self.trig_ts = self.mono; self.after = []; self.trig_s2 = float(np.median(self.recent))
            return None
        dt = (self.mono - self.trig_ts) / FS_TICK
        if dt >= p['SETTLE_S']: self.after.append((h, dh))
        if len(self.after) < p['FIT_N']:
            if dt > p['WAIT_S']: self.after = self.after[-p['FIT_N']:]     # keep waiting, never a blind refit
            return None
        g, eps = gain_eps(self.after[-p['FIT_N']:])
        act = 'gain' if eps < p['EPS_DB'] else 'refit'
        if act == 'gain' and abs(20 * np.log10(abs(g))) < NOOP_DB and abs(np.degrees(np.angle(g))) < NOOP_DEG: act = 'noop'
        out = dict(action=act, g=g, g_db=round(20 * np.log10(abs(g)), 2),
                   g_deg=round(float(np.degrees(np.angle(g))), 2), eps_db=round(eps, 2), s2_db=round(self.trig_s2, 2),
                   n=len(self.after), wait_s=round(dt, 4))
        self.block(p['HOLD_S'])
        return out
