#!/usr/bin/env python3
"""rfknob: software-only RFDC knob sweep on the running PC-side board (Claude 2026-11-18).

Run ONLY after T0 passed (sic10 observer bit = sic9obs, functionally identical to sic9).  Started by rfknob.sh while one
fdx_bidi_claude instance sends filler bursts (Mac-side board silent, like fb.sh stage S).  For every step:
  set ONE RFDC knob (every other knob stays at the baseline read at start) -> settle -> fresh SIC LS fit (same fit as
  orchestrate2.py) -> load + enable SIC -> measure -> SIC off -> RFDC readback + ADC calibration coefficients.
Each knob value is bracketed by baseline steps (B V B V ... B), so it is compared with its two neighbouring baselines
(drift-paired), never with a baseline taken minutes earlier.
Touches only knobs the RFDC driver applies on a running tile: no bitstream load, no tile reset/startup, no NCO/mixer,
no Nyquist zone, no datapath/interpolation/decimation change.  The baseline is restored at the end and on any
exception, Ctrl-C or SIGTERM (restore.json + RESTORE_OK / RESTORE_MISMATCH).

Per step (steps.jsonl):
  fit_inband_dB / fit_full_dB  predicted cancellation of the fit (definition of orchestrate2.py cal)
  meas_inband_dB               hardware, SIC on: capture src 1 (RX delayed vs SIC output), in-band power ratio
  hw_cancel_dB, hw_clips       SIC block power monitor (full band), mean over --hw-windows windows
  si_dBfs, res_dBfs            in-band SI / fit residual power re int16 full scale (DSA/VOP change the absolute
                               level, so the residual level matters, not only the ratio); meas_res_dBfs: measured
  adc_peak                     max |I|,|Q| in the fit captures (int16 full scale 32767)
  aged_inband_dB, drift_dB     calfreeze group only: the same coefficients re-measured after --age-s, no refit
  obs                          observer power taps: per-window mean / sd dB, peak, clip windows, drops,
                               B00-B01 power difference (dB)
  rfdc, calcoef                readback of every knob, mixers, block status, PLL lock; ADC OCB1/OCB2/GCB/TSCB

usage (board, root, PYNQ env):
  sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY -B -u rfknob_sweep.py --probe --out DIR      read-only check
  sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY -B -u rfknob_sweep.py --t0-passed --out DIR [--knobs ...] [--reps 3]
  python3 rfknob_sweep.py --dry-run [--knobs ...]          step plan + time estimate, no hardware
  python3 rfknob_sweep.py --summarize DIR                  re-print the summary from DIR/steps.jsonl
  python3 rfknob_sweep.py --selftest                       offline check of fit + summary on synthetic data
"""
import argparse, csv, json, math, os, signal, subprocess, sys, time
import numpy as np

W = '/home/xilinx/claude_nlsg_20261110'
sys.path.insert(0, W); sys.path.insert(0, os.path.join(W, 'obs'))

FS2 = 32768.0 ** 2
BAND = float(os.environ.get('BAND_MHZ', '52')) * 1e6 / 245.76e6      # same in-band definition as orchestrate2.py
THR, PRE = 800, 2                                                   # capture trigger on own TX reference, fit pre-taps
DAC_T, DAC_B, ADC_T, ADC_B = 0, 0, 2, 0                             # helix_ctrl_service.py: DAC tile 0 / ADC tile 2
# driver constants (xrfdc_hw.h): decoder 1 = max SNR, 2 = max linearity; cal blocks OCB1 0, OCB2 1, GCB 2, TSCB 3
CAL_BLOCKS = (('OCB1', 0), ('OCB2', 1), ('GCB', 2), ('TSCB', 3))

#  name         default values                 settle s  description
KNOBS = {
    'decoder':    ([1, 2],                       0.3, 'DAC DecoderMode (1 max SNR, 2 max linearity)'),
    'vop':        ([40500, 30000, 20000, 10000], 0.5, 'DAC VOP output current uA (2250..40500)'),
    'dsa':        ([0, 3, 6, 9, 12],             0.3, 'ADC DSA attenuation dB (0..27), RTS disabled'),
    'dither':     ([0, 1],                       2.0, 'ADC dither off/on (background cal re-converges)'),
    'invsinc':    ([0, 1],                       0.3, 'DAC inverse-sinc FIR 0 off / 1 first Nyquist'),
    'calfreeze':  ([1],                          1.0, 'ADC background-cal freeze; aged re-measurement (--age-s)'),
    'adc_cdelay': ([0, 2, 4],                    0.3, 'ADC coarse delay (opt-in; the fit re-finds the lag)'),
    'dac_cdelay': ([0, 2, 4],                    0.3, 'DAC coarse delay (opt-in)'),
}
DEFAULT_KNOBS = 'decoder,vop,dsa,dither,invsinc,calfreeze'
TOL = {'vop': 300, 'dsa': 0.25}


def same(k, a, b):
    try: return abs(float(a) - float(b)) <= TOL.get(k, 0)
    except (TypeError, ValueError): return a == b


def plain(v):
    if isinstance(v, dict): return {str(k): plain(x) for k, x in v.items()}
    if isinstance(v, (list, tuple)): return [plain(x) for x in v]
    if isinstance(v, (np.integer,)): return int(v)
    if isinstance(v, (float, np.floating)): return None if not math.isfinite(float(v)) else round(float(v), 6)
    return v


def db(p):
    return 10 * math.log10(p) if p and p > 0 else float('nan')


def dbfs(p):
    return db(p / FS2) if p else float('nan')


def c(a):
    return a[:, 0] + 1j * a[:, 1]


def inband(v):
    F = np.fft.fft(v); f = np.fft.fftfreq(len(v)); F[np.abs(f) > BAND] = 0
    return np.fft.ifft(F)


# ----------------------------------------------------------------------------------------------- RFDC
class Rf:
    def __init__(self, bit):
        import xrfdc               # must be imported BEFORE Overlay() so the RFDC driver binds (helix_ctrl_service.py)
        from pynq import Overlay
        self.x = xrfdc
        self.rf = Overlay(bit, download=False).usp_rf_data_converter_0
        self.dac = self.rf.dac_tiles[DAC_T].blocks[DAC_B]
        self.adc = self.rf.adc_tiles[ADC_T].blocks[ADC_B]
        self.freeze_pin = None     # DisableFreezePin at baseline, restored with the freeze

    def get(self, k):
        if k == 'decoder': return int(self.dac.DecoderMode)
        if k == 'vop':                 # PYNQ xrfdc declares OutputCurr as int*, the C API wants u32*
            v = self.x._ffi.new('u32*'); self.dac._call_function_implicit('GetOutputCurr', v); return int(v[0])
        if k == 'dsa': return float(self.adc.DSA['Attenuation'])
        if k == 'dither': return int(self.adc.Dither)
        if k == 'invsinc': return int(self.dac.InvSincFIR)
        if k == 'calfreeze': return int(self.adc.CalFreeze['CalFrozen'])
        if k == 'adc_cdelay': return int(self.adc.CoarseDelaySettings['CoarseDelay'])
        if k == 'dac_cdelay': return int(self.dac.CoarseDelaySettings['CoarseDelay'])
        raise KeyError(k)

    def set(self, k, v):
        if k == 'decoder': self.dac.DecoderMode = int(v)
        elif k == 'vop': self.dac.SetDACVOP(int(min(40500, max(2250, round(v)))))
        elif k == 'dsa': self.adc.DSA = {'DisableRTS': 1, 'Attenuation': float(v)}
        elif k == 'dither': self.adc.Dither = int(v)
        elif k == 'invsinc': self.dac.InvSincFIR = int(v)
        elif k == 'calfreeze':
            if self.freeze_pin is None: self.freeze_pin = int(self.adc.CalFreeze['DisableFreezePin'])
            pin = 1 if int(v) else self.freeze_pin             # freeze by register (no freeze port in this bit)
            self.adc.CalFreeze = {'CalFrozen': 0, 'DisableFreezePin': pin, 'FreezeCalibration': int(v)}
        elif k == 'adc_cdelay': self.adc.CoarseDelaySettings = {'CoarseDelay': int(v), 'EventSource': self.x.EVNT_SRC_IMMEDIATE}
        elif k == 'dac_cdelay': self.dac.CoarseDelaySettings = {'CoarseDelay': int(v), 'EventSource': self.x.EVNT_SRC_IMMEDIATE}
        else: raise KeyError(k)

    def pll(self):
        return int(self.rf.adc_tiles[ADC_T].PLLLockStatus), int(self.rf.dac_tiles[DAC_T].PLLLockStatus)

    def snapshot(self):
        items = [('dac.DecoderMode', lambda: self.dac.DecoderMode), ('dac.OutputCurr', lambda: self.get('vop')),
                 ('dac.InvSincFIR', lambda: self.dac.InvSincFIR), ('dac.CoarseDelay', lambda: dict(self.dac.CoarseDelaySettings)),
                 ('dac.Mixer', lambda: dict(self.dac.MixerSettings)), ('dac.NyquistZone', lambda: self.dac.NyquistZone),
                 ('dac.InterpolationFactor', lambda: self.dac.InterpolationFactor), ('dac.DataPathMode', lambda: self.dac.DataPathMode),
                 ('dac.BlockStatus', lambda: dict(self.dac.BlockStatus)),
                 ('adc.DSA', lambda: dict(self.adc.DSA)), ('adc.Dither', lambda: self.adc.Dither),
                 ('adc.CalFreeze', lambda: dict(self.adc.CalFreeze)), ('adc.CalibrationMode', lambda: self.adc.CalibrationMode),
                 ('adc.CoarseDelay', lambda: dict(self.adc.CoarseDelaySettings)), ('adc.Mixer', lambda: dict(self.adc.MixerSettings)),
                 ('adc.NyquistZone', lambda: self.adc.NyquistZone), ('adc.DecimationFactor', lambda: self.adc.DecimationFactor),
                 ('adc.BlockStatus', lambda: dict(self.adc.BlockStatus)),
                 ('adc.PLLLockStatus', lambda: self.rf.adc_tiles[ADC_T].PLLLockStatus),
                 ('dac.PLLLockStatus', lambda: self.rf.dac_tiles[DAC_T].PLLLockStatus)]
        out = {}
        for name, fn in items:
            try: out[name] = plain(fn())
            except Exception as e: out[name] = 'ERR %s' % str(e)[:100]
        return out

    def calcoef(self):
        out = {}
        for nm, cb in CAL_BLOCKS:
            try:
                p = self.x._ffi.new('XRFdc_Calibration_Coefficients*')
                self.adc.GetCalCoefficients(cb, p)
                out[nm] = [int(getattr(p, 'Coeff%d' % i)) for i in range(8)]
            except Exception as e:
                out[nm] = 'ERR %s' % str(e)[:100]
        return out


# ----------------------------------------------------------------------------------------------- SIC fit / measurement
def fit_ls(X, Y, taps, pre, quantize, find_delay):
    """orchestrate2.py fit_once() on given captures: stacked LS over all captures, lag from the first one."""
    lag = find_delay(X[0], Y[0], 2048); d0 = lag - pre
    if d0 < 0: raise ValueError('lag %d < pre %d' % (lag, pre))
    rows, rhs = [], []
    for xi, yi in zip(X, Y):
        n = np.arange(d0 + taps + 8, len(xi))
        rows.append(np.stack([xi[n - d0 - k] for k in range(taps)], axis=1)); rhs.append(yi[n])
    A = np.concatenate(rows); yv = np.concatenate(rhs)
    G = A.conj().T @ A; G += 1e-6 * np.trace(G).real / taps * np.eye(taps)
    h = np.linalg.solve(G, A.conj().T @ yv); hq = quantize(h); hc = (hq[:, 0] + 1j * hq[:, 1]) / 32768
    sf = rf_ = sb = rb = 0.0
    for Ai, yi in zip(rows, rhs):
        r = yi - Ai @ hc
        sf += np.mean(abs(yi) ** 2); rf_ += np.mean(abs(r) ** 2)
        sb += np.mean(abs(inband(yi)) ** 2); rb += np.mean(abs(inband(r)) ** 2)
    k = len(rows)
    return dict(lag=int(lag), cfg_delay=int(d0), coef_q15=np.asarray(hq).tolist(), fit_full_dB=db(sf / rf_), fit_inband_dB=db(sb / rb),
                si_dBfs=dbfs(sb / k), res_dBfs=dbfs(rb / k), captures=k,
                adc_peak=int(max(max(abs(y.real).max(), abs(y.imag).max()) for y in Y)))


class SicHw:
    def __init__(self):
        from sic_ctl import Sic
        from sic_model import quantize
        from sic_fit import find_delay
        self.s, self.quantize, self.find_delay = Sic(), quantize, find_delay

    def caps(self, src, n, timeout):
        A, B = [], []
        for _ in range(n):
            try: a, b = self.s.capture(src, THR, timeout=timeout)
            except SystemExit: continue
            A.append(c(a)); B.append(c(b)); time.sleep(0.02)
        return A, B

    def fit(self, ncap, tries):
        # capture src 0 returns the reference AFTER sic_ref_align: clear the delay first (as orchestrate2.py does),
        # otherwise the previous step's cfg_delay is already applied and the lag comes out ~0 (found 2026-11-18, run r2)
        self.s.wr(0x08, 0); self.s.wr(0x10, 0)
        best, errs = None, []
        for _ in range(tries):
            X, Y = self.caps(0, ncap, 5.0)
            if not X: errs.append('no trigger'); continue
            try: r = fit_ls(X, Y, self.s.taps, PRE, self.quantize, self.find_delay)
            except Exception as e: errs.append(str(e)[:80]); continue
            if best is None or r['fit_inband_dB'] > best['fit_inband_dB']: best = r
        if best is None: raise RuntimeError('SIC fit failed: %s' % errs)
        best['fit_errors'] = errs
        return best

    def load(self, f):
        s = self.s; s.wr(0x08, 0); s.wr(0x10, f['cfg_delay']); s.set_coef([tuple(int(v) for v in r) for r in f['coef_q15']])

    def enable(self, on): self.s.wr(0x08, 1 if on else 0)

    def meas_inband(self, n):
        A, B = self.caps(1, n, 1.0)                      # SIC on: (RX delayed, SIC output)
        if not A: return dict(meas_error='no trigger')
        pa = np.mean([np.mean(abs(inband(a)) ** 2) for a in A]); pb = np.mean([np.mean(abs(inband(b)) ** 2) for b in B])
        return dict(meas_inband_dB=db(pa / pb), meas_in_dBfs=dbfs(pa), meas_res_dBfs=dbfs(pb), meas_n=len(A))

    def hw_windows(self, n):
        s, out = self.s, []
        for _ in range(n):
            last, t = s.rd(0x18) & 1, time.time()
            while s.rd(0x18) & 1 == last and time.time() - t < 1.0: time.sleep(0.002)
            out.append(s.monitor())
        pin = np.mean([p for p, _, _ in out]); pout = np.mean([q for _, q, _ in out])
        return dict(hw_cancel_dB=db(pin / pout) if pout else float('nan'), hw_clips=int(sum(k for _, _, k in out)), hw_n=len(out))


# ----------------------------------------------------------------------------------------------- observer
def obs_summary(hub, seconds):
    from obs_records import decode, fields, TAPS, check_identity
    raw, s0, s1 = hub.capture(seconds)
    out = dict(drops_reg=[int(s0['DROPS']), int(s1['DROPS'])], epoch=int(s1['EPOCH']))
    if not raw: out['records'] = 0; return out
    f = fields(decode(raw)); ep = f['epoch'] == (int(s1['EPOCH']) & 0xFF)
    out['records'] = int(ep.sum()); out['drops_in_records'] = int(f['drops_since'][ep].sum())
    sub = {k: v[ep] for k, v in f.items()}
    out['identity_problems'] = len(check_identity(sub)) if out['records'] else 0
    P = {}
    for bid, (nm, cm, win) in TAPS.items():
        m = ep & (f['bid'] == bid) & (f['beats'] > 0)
        if cm != 1 or not m.any(): continue
        p = f['w6'][m].astype(np.float64) * 256 / f['beats'][m]; P[nm] = p
        w7 = f['w7'][m]
        out[nm] = dict(n=int(m.sum()), mean_dB=db(p.mean()), sd_dB=float(np.std(10 * np.log10(p + 1e-30))),
                       peak=int((w7 >> 16).max()), clip_windows=int(((w7 & 0xFFFF) > 0).sum()), clips=int((w7 & 0xFFFF).sum()))
    if all(k in P for k in ('B00_I', 'B00_Q', 'B01_I', 'B01_Q')):
        n = min(len(P[k]) for k in ('B00_I', 'B00_Q', 'B01_I', 'B01_Q'))
        a = P['B00_I'][:n] + P['B00_Q'][:n]; b = P['B01_I'][:n] + P['B01_Q'][:n]
        out['B00_minus_B01_dB'] = db(a.mean() / b.mean()) if b.mean() else float('nan')
        ok = (a > 0) & (b > 0)
        out['B00_minus_B01_win_median_dB'] = float(np.median(10 * np.log10(a[ok] / b[ok]))) if ok.any() else float('nan')
    return out


# ----------------------------------------------------------------------------------------------- plan / summary
def knob_values(k, a):
    ov = getattr(a, 'v_' + k, None)
    return [float(x) if k == 'dsa' else int(x) for x in ov.split(',')] if ov else list(KNOBS[k][0])


def make_plan(knobs, base, a):
    """per knob: B, (V, B) for every value and repetition -> every V has a baseline on both sides."""
    steps = []
    for k in knobs:
        vals = [v for v in knob_values(k, a) if not same(k, v, base.get(k))]
        if not vals: continue
        steps.append(('base', k, base.get(k), 0))
        for r in range(a.reps):
            for v in vals:
                steps += [('val', k, v, r), ('base', k, base.get(k), r)]
    return steps


def est_seconds(steps, a):
    t = 0.0
    for kind, k, v, r in steps:
        t += KNOBS[k][1] * a.settle_scale + 0.4 * a.cal_caps * a.cal_tries + 0.3 + 0.02 * a.hw_windows + a.obs_s + 1.0
        if k == 'calfreeze': t += a.age_s
    return t


METRICS = ['meas_inband_dB', 'fit_inband_dB', 'hw_cancel_dB', 'si_dBfs', 'res_dBfs', 'meas_res_dBfs', 'obs_B00_minus_B01_dB', 'drift_dB']


def flat(rec):
    m = {k: rec.get(k) for k in METRICS}
    m['obs_B00_minus_B01_dB'] = (rec.get('obs') or {}).get('B00_minus_B01_dB')
    return {k: (float(v) if isinstance(v, (int, float)) and v is not None and math.isfinite(float(v)) else None) for k, v in m.items()}


def summarize(steps):
    """paired deltas: value step minus the mean of its two neighbouring baseline steps (same knob)."""
    groups = {}
    for i, rec in enumerate(steps):
        if rec.get('kind') != 'val': continue
        nb = [steps[j] for j in (i - 1, i + 1) if 0 <= j < len(steps) and steps[j].get('kind') == 'base' and steps[j].get('knob') == rec['knob']]
        fv, fb = flat(rec), [flat(b) for b in nb]
        g = groups.setdefault((rec['knob'], rec['value']), dict(n=0, d={m: [] for m in METRICS}, v={m: [] for m in METRICS},
                                                                peak=0, clips=0, readback=set()))
        g['n'] += 1; g['peak'] = max(g['peak'], rec.get('adc_peak') or 0); g['clips'] += rec.get('hw_clips') or 0
        g['readback'].add(str(rec.get('readback')))
        for m in METRICS:
            if fv[m] is None: continue
            g['v'][m].append(fv[m])
            bv = [b[m] for b in fb if b[m] is not None]
            if bv: g['d'][m].append(fv[m] - float(np.mean(bv)))
    base = {}
    for rec in steps:
        if rec.get('kind') == 'base':
            b = base.setdefault(rec['knob'], dict(value=rec['value'], v={m: [] for m in METRICS}, peak=0, clips=0))
            fv = flat(rec); b['peak'] = max(b['peak'], rec.get('adc_peak') or 0); b['clips'] += rec.get('hw_clips') or 0
            for m in METRICS:
                if fv[m] is not None: b['v'][m].append(fv[m])
    rows = []
    for k, b in base.items():
        rows.append(dict(knob=k, value='BASE %s' % b['value'], n=len(b['v']['meas_inband_dB']), peak=b['peak'], clips=b['clips'],
                         **{m: (float(np.mean(b['v'][m])) if b['v'][m] else None) for m in METRICS},
                         **{'sd_' + m: (float(np.std(b['v'][m])) if len(b['v'][m]) > 1 else None) for m in ('meas_inband_dB',)}))
        for (kk, v), g in sorted(((kv, g) for kv, g in groups.items() if kv[0] == k), key=lambda t: float(t[0][1])):
            r = dict(knob=k, value=v, n=g['n'], peak=g['peak'], clips=g['clips'], readback='|'.join(sorted(g['readback'])))
            for m in METRICS:
                r[m] = float(np.mean(g['v'][m])) if g['v'][m] else None
                r['d_' + m] = float(np.mean(g['d'][m])) if g['d'][m] else None
                r['dsd_' + m] = float(np.std(g['d'][m])) if len(g['d'][m]) > 1 else None
            rows.append(r)
    return rows


def fmt(v, w=6, p=2):
    return ('%*.*f' % (w, p, v)) if isinstance(v, float) else ('%*s' % (w, '-' if v is None else v))


def print_summary(rows, fo=sys.stdout):
    print('knob       value      n | meas_inband dB  (delta+-sd)  | fit_inband delta | res_dBfs delta | si_dBfs delta | '
          'hw_cancel delta | obs B00-B01 delta | drift dB | peak  clips', file=fo)
    for r in rows:
        if str(r['value']).startswith('BASE'):
            print('%-10s %-10s %2d | %s +-%s %s | %s | %s | %s | %s | %s | %s | %5d %5d' % (
                r['knob'], str(r['value'])[:10], r['n'], fmt(r['meas_inband_dB']), fmt(r.get('sd_meas_inband_dB'), 4),
                ' ' * 12, fmt(r['fit_inband_dB'], 16), fmt(r['res_dBfs'], 14), fmt(r['si_dBfs'], 13), fmt(r['hw_cancel_dB'], 15),
                fmt(r['obs_B00_minus_B01_dB'], 17), fmt(r['drift_dB'], 8), r['peak'], r['clips']), file=fo)
        else:
            d = lambda m: '%s+-%s' % (fmt(r['d_' + m], 6), fmt(r['dsd_' + m], 4))
            print('%-10s %-10s %2d | %s (%s) | %16s | %14s | %13s | %15s | %17s | %s | %5d %5d' % (
                '', str(r['value'])[:10], r['n'], fmt(r['meas_inband_dB']), d('meas_inband_dB'), d('fit_inband_dB'), d('res_dBfs'),
                d('si_dBfs'), d('hw_cancel_dB'), d('obs_B00_minus_B01_dB'), fmt(r['d_drift_dB'], 8), r['peak'], r['clips']), file=fo)


def write_summary(out, steps):
    rows = summarize(steps)
    with open(os.path.join(out, 'summary.txt'), 'w') as fo: print_summary(rows, fo)
    keys = sorted({k for r in rows for k in r}, key=lambda k: (k not in ('knob', 'value', 'n'), k))
    with open(os.path.join(out, 'summary.csv'), 'w', newline='') as fo:
        w = csv.DictWriter(fo, fieldnames=keys); w.writeheader(); [w.writerow(r) for r in rows]
    print_summary(rows)


def load_steps(out):
    return [json.loads(l) for l in open(os.path.join(out, 'steps.jsonl')) if l.strip()]


# ----------------------------------------------------------------------------------------------- hardware run
def fdx_alive():
    return subprocess.run(['pgrep', '-f', '^build/fdx_bidi_claude'], capture_output=True).returncode == 0


def jdump(o):
    return json.dumps(plain(o), default=lambda x: x.item() if hasattr(x, 'item') else str(x))


def probe(a):
    rec = dict(t=time.time(), fdx_alive_before=fdx_alive())
    rf = Rf(a.bit); rec['rfdc'] = rf.snapshot(); rec['calcoef'] = rf.calcoef()
    rec['knobs'] = {}
    for k in KNOBS:
        try: rec['knobs'][k] = rf.get(k)
        except Exception as e: rec['knobs'][k] = 'ERR %s' % str(e)[:80]
    hw = SicHw(); rec['sic_enable_reg'] = hw.s.rd(0x08) & 1
    try: rec['fit'] = hw.fit(a.cal_caps, 1)             # computed only, NOT loaded
    except Exception as e: rec['fit'] = 'ERR %s' % e
    if not a.no_obs:
        try:
            from obs_reader import ObsHub
            rec['obs'] = ObsHub().status()
        except Exception as e: rec['obs'] = 'ERR %s' % str(e)[:100]
    rec['fdx_alive_after'] = fdx_alive()
    os.makedirs(a.out, exist_ok=True)
    open(os.path.join(a.out, 'probe.json'), 'w').write(jdump(rec))
    print(json.dumps(plain(rec), indent=1, default=str))
    ok = rec['fdx_alive_before'] and rec['fdx_alive_after'] and isinstance(rec['fit'], dict)
    print('PROBE_OK' if ok else 'PROBE_FAIL'); return 0 if ok else 1


def sweep(a):
    knobs = [k for k in a.knobs.split(',') if k]
    for k in knobs:
        if k not in KNOBS: raise SystemExit('unknown knob %s (known: %s)' % (k, ','.join(KNOBS)))
    os.makedirs(a.out, exist_ok=True)
    if not fdx_alive(): raise SystemExit('fdx_bidi_claude is not running (start it with rfknob.sh)')
    rf = Rf(a.bit); hw = SicHw()
    hub = None
    if not a.no_obs:
        from obs_reader import ObsHub
        from obs_records import TAPS
        hub = ObsHub()
        hub.config(en_mask=(1 << len(TAPS)) - 1)          # every tap on (default EN_MASK recorded nothing in run r2)
    base = {k: rf.get(k) for k in knobs}
    base_snap, base_cc, base_pll = rf.snapshot(), rf.calcoef(), rf.pll()
    steps_plan = make_plan(knobs, base, a)
    json.dump(plain(dict(args=vars(a), base=base, rfdc=base_snap, calcoef=base_cc, pll=base_pll, plan=steps_plan,
                         est_s=est_seconds(steps_plan, a))), open(os.path.join(a.out, 'base.json'), 'w'), indent=1, default=str)
    print('BASE', base, 'PLL', base_pll, 'steps', len(steps_plan), 'est %.0f s' % est_seconds(steps_plan, a), flush=True)
    touched, steps, fails = set(), [], 0
    fo = open(os.path.join(a.out, 'steps.jsonl'), 'a')

    def _term(*_): raise SystemExit('SIGTERM')
    signal.signal(signal.SIGTERM, _term)
    try:
        for i, (kind, k, v, r) in enumerate(steps_plan):
            t0 = time.time(); rec = dict(i=i, kind=kind, knob=k, value=v, rep=r, t=t0)
            hw.enable(False)
            rf.set(k, v); touched.add(k)
            time.sleep(KNOBS[k][1] * a.settle_scale)
            try: rec['readback'] = rf.get(k)
            except Exception as e: rec['readback'] = 'ERR %s' % str(e)[:60]
            rec['readback_ok'] = same(k, rec['readback'], v)
            try:
                f = hw.fit(a.cal_caps, a.cal_tries); rec.update(f); fails = 0
                hw.load(f); hw.enable(True); time.sleep(0.15)
                rec.update(hw.meas_inband(a.meas_caps)); rec.update(hw.hw_windows(a.hw_windows))
                if hub: rec['obs'] = obs_summary(hub, a.obs_s)
                if k == 'calfreeze' and a.age_s > 0:
                    time.sleep(a.age_s); m2 = hw.meas_inband(a.meas_caps)
                    rec['aged_inband_dB'] = m2.get('meas_inband_dB')
                    if rec.get('meas_inband_dB') is not None and rec['aged_inband_dB'] is not None:
                        rec['drift_dB'] = rec['meas_inband_dB'] - rec['aged_inband_dB']
            except Exception as e:
                rec['error'] = str(e)[:200]; fails += 1
            hw.enable(False)
            rec['rfdc'] = rf.snapshot(); rec['calcoef'] = rf.calcoef(); rec['pll'] = rf.pll(); rec['dt'] = time.time() - t0
            fo.write(jdump(rec) + '\n'); fo.flush(); steps.append(json.loads(jdump(rec)))
            print('%3d/%d %-4s %-10s %-8s mi=%s fi=%s hw=%s res=%s pk=%s %s' % (
                i + 1, len(steps_plan), kind, k, v, fmt(rec.get('meas_inband_dB')), fmt(rec.get('fit_inband_dB')),
                fmt(rec.get('hw_cancel_dB')), fmt(rec.get('res_dBfs'), 7), rec.get('adc_peak'), rec.get('error', '')), flush=True)
            if tuple(rec['pll']) != tuple(base_pll): raise SystemExit('PLL lock status changed %s -> %s' % (base_pll, rec['pll']))
            if not fdx_alive(): raise SystemExit('fdx_bidi_claude died')
            if fails >= 3: raise SystemExit('3 consecutive failed steps')
    finally:
        fo.close()
        try: hw.enable(False)
        except Exception: pass
        res = dict(touched=sorted(touched), ok=True, mismatch={})
        for k in sorted(touched):
            try:
                rf.set(k, base[k]); time.sleep(0.1); now = rf.get(k)
                if not same(k, now, base[k]): res['ok'] = False; res['mismatch'][k] = [base[k], now]
            except Exception as e:
                res['ok'] = False; res['mismatch'][k] = 'ERR %s' % e
        if 'calfreeze' in touched and isinstance(base_snap.get('adc.CalFreeze'), dict):
            try:
                rf.adc.CalFreeze = {'CalFrozen': 0, 'DisableFreezePin': int(base_snap['adc.CalFreeze']['DisableFreezePin']), 'FreezeCalibration': 0}
            except Exception as e: res['ok'] = False; res['mismatch']['calfreeze_pin'] = str(e)
        res['rfdc'] = rf.snapshot(); res['pll'] = rf.pll()
        for key in ('dac.Mixer', 'adc.Mixer', 'dac.NyquistZone', 'adc.NyquistZone', 'adc.DecimationFactor', 'dac.InterpolationFactor'):
            if res['rfdc'].get(key) != base_snap.get(key): res['ok'] = False; res['mismatch'][key] = [base_snap.get(key), res['rfdc'].get(key)]
        open(os.path.join(a.out, 'restore.json'), 'w').write(jdump(res))
        print('RESTORE_OK' if res['ok'] else 'RESTORE_MISMATCH %s' % res['mismatch'], flush=True)
        if steps: write_summary(a.out, steps)
    return 0


# ----------------------------------------------------------------------------------------------- selftest
def selftest():
    rng = np.random.default_rng(1)
    try:
        from sic_model import quantize
        from sic_fit import find_delay
    except Exception:
        def quantize(h): return np.clip(np.stack([np.round(h.real * 32768), np.round(h.imag * 32768)], 1).astype(np.int64), -32768, 32767)
        def find_delay(x, y, md):
            n = 1 << int(np.ceil(np.log2(len(x) + md))); cc = np.fft.ifft(np.fft.fft(y, n) * np.conj(np.fft.fft(x, n)))
            return int(np.argmax(np.abs(cc[:md])))
    h = np.array([0.0, 0.0, 0.31 - 0.12j, 0.06j, -0.02, 0.01 + 0.01j])
    X, Y = [], []
    for _ in range(4):
        x = (rng.normal(size=8192) + 1j * rng.normal(size=8192)) * 3000
        x = inband(x)                                           # band-limited like the real TX
        y = np.convolve(x, h)[:8192]; y = np.roll(y, 35) + (rng.normal(size=8192) + 1j * rng.normal(size=8192)) * 3
        X.append(x); Y.append(y)
    f = fit_ls(X, Y, 16, PRE, quantize, find_delay)
    ok1 = f['fit_inband_dB'] > 30 and f['lag'] == 37
    print('fit: lag %d (expect 37)  fit_inband %.1f dB  fit_full %.1f dB  si %.1f dBFS  res %.1f dBFS' % (
        f['lag'], f['fit_inband_dB'], f['fit_full_dB'], f['si_dBfs'], f['res_dBfs']))
    steps = []
    for i, (kind, val, m) in enumerate([('base', 1, 30.0), ('val', 2, 33.0), ('base', 1, 31.0), ('val', 2, 34.0), ('base', 1, 31.0)]):
        steps.append(dict(kind=kind, knob='decoder', value=val, meas_inband_dB=m, adc_peak=1000, hw_clips=0))
    rows = summarize(steps); print_summary(rows)
    v = [r for r in rows if r['value'] == 2][0]
    ok2 = abs(v['d_meas_inband_dB'] - 2.75) < 1e-9 and v['n'] == 2
    class A: reps = 2; v_dsa = None; v_vop = None; v_decoder = None
    p = make_plan(['decoder', 'dsa'], {'decoder': 1, 'dsa': 0.0}, A)
    ok3 = all(p[j][0] == 'base' for j in range(len(p)) if j == 0 or p[j - 1][0] == 'val') and all(
        p[j - 1][0] == 'base' and p[j + 1][0] == 'base' for j in range(len(p)) if p[j][0] == 'val')
    print('plan decoder+dsa reps 2: %d steps, every value bracketed by baselines: %s' % (len(p), ok3))
    print('SELFTEST_OK' if ok1 and ok2 and ok3 else 'SELFTEST_FAIL', ok1, ok2, ok3)
    return 0 if ok1 and ok2 and ok3 else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--out', default='/dev/shm/rfknob/manual')
    ap.add_argument('--bit', default=os.path.join(W, 'helix_nlsg_sic9obs.bit'))
    ap.add_argument('--knobs', default=DEFAULT_KNOBS, help='comma list of %s' % ','.join(KNOBS))
    for k in KNOBS: ap.add_argument('--v-' + k.replace('_', '-'), dest='v_' + k, help='override values, e.g. 0,6,12')
    ap.add_argument('--reps', type=int, default=3)
    ap.add_argument('--settle-scale', type=float, default=1.0)
    ap.add_argument('--cal-caps', type=int, default=4); ap.add_argument('--cal-tries', type=int, default=2)
    ap.add_argument('--meas-caps', type=int, default=3); ap.add_argument('--hw-windows', type=int, default=8)
    ap.add_argument('--obs-s', type=float, default=2.0); ap.add_argument('--no-obs', action='store_true')
    ap.add_argument('--age-s', type=float, default=20.0, help='calfreeze group: re-measure after this many s without refit')
    ap.add_argument('--t0-passed', action='store_true', help='required for the sweep: confirms T0 passed')
    g = ap.add_mutually_exclusive_group()
    g.add_argument('--probe', action='store_true'); g.add_argument('--dry-run', action='store_true')
    g.add_argument('--summarize', metavar='DIR'); g.add_argument('--selftest', action='store_true')
    a = ap.parse_args()
    if a.selftest: return selftest()
    if a.summarize: print_summary(summarize(load_steps(a.summarize))); return 0
    if a.dry_run:
        knobs = [k for k in a.knobs.split(',') if k]
        p = make_plan(knobs, {k: 'BASE' for k in knobs}, a)
        for s in p: print(*s)
        print('%d steps, est %.1f min (values equal to the baseline are dropped on the board)' % (len(p), est_seconds(p, a) / 60)); return 0
    if os.geteuid() != 0: raise SystemExit('run as root (sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY ...)')
    if a.probe: return probe(a)
    if not a.t0_passed: raise SystemExit('refusing: add --t0-passed only after T0 passed')
    return sweep(a)


if __name__ == '__main__':
    sys.exit(main())
