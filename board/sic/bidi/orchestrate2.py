"""SIC timeline for the full-duplex test (run as root while fdx_sic_claude runs as a normal user).
usage: orchestrate2.py (2026-11-12: schedule items may be t:sic:agc, agc = k | off | <Vref>; AGC restored to the library default at the end)
usage: orchestrate.py <outdir> <fdx_log> <cal_at_s> <schedule 't:state,...'> <end_s> [taps=from the SIC block]
Waits for ONEWAY_READY in the fdx log, calibrates once at cal_at (capture -> LS fit -> load, SIC still off),
then switches the SIC on/off at the scheduled times and records monotonic timestamps for every event."""
import time as _time; _W = {"start": _time.time()}   # 2026-11-22 (Claude): wall-clock stamps (s after go_at) -> events.json "wall", orch.log ORCH_T
import sys, json, time, os, numpy as np
sys.path.insert(0, '/home/xilinx/claude_nlsg_20261110')
from sic_ctl import Sic
from sic_model import quantize
from sic_fit import find_delay
import mmap as _mm
_W['imported'] = time.time()
_fd = os.open('/dev/mem', os.O_RDWR | os.O_SYNC); _agc = memoryview(_mm.mmap(_fd, 0x1000, offset=0xB0016000)).cast('I')   # receive AGC: Vref | enable<<31 (library default 800 | 1<<31)
def agc_set(tok):   # 'k' keep, 'off' = gain 1, <n> = AGC on with Vref n (>=2400 pegs the gain on the PC-side board)
    if tok == 'k': return None
    # 2026-11-17 'm<g>' = constant gain g (AGC IP 1.2, bit 30 manual, gain Q7.8 in [29:15]; ignored by IP 1.1, which then runs at Vref 1200)
    if tok.startswith('m'): v = (1 << 31) | (1 << 30) | ((int(round(float(tok[1:]) * 256)) & 0x7FFF) << 15) | 1200
    else: v = 800 if tok == 'off' else ((int(tok) & 0x7FFF) | (1 << 31))
    _agc[0] = v; return v
out, flog, cal_at, sched, end_s = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4], float(sys.argv[5])
c = lambda a: a[:, 0] + 1j * a[:, 1]
s = Sic(); s.wr(0x08, 0); s.wr(0x10, 0); s.set_coef([])
TAPS = int(sys.argv[6]) if len(sys.argv) > 6 else s.taps; PRE = 2   # 2026-11-16: default = the bit's tap count (INFO register; sic8 has 16), was fixed 8
ev = dict(events=[], cal=None, onchecks=[], wall=_W)
def _go_at():
    try: return float(open(os.path.join(out, 'go_at')).read().strip())
    except Exception: return None
def stamp(k):
    _W[k] = time.time(); g = _go_at()
    if g is not None: _W['go_at'] = g
    print('ORCH_T %s %s' % (k, 'go+%.3f s' % (_W[k] - g) if g is not None else '%.3f' % _W[k]), flush=True)
stamp('sic_ready')   # Sic() opened, coefficients cleared
for _k in ('start', 'imported'):
    _g = _go_at(); print('ORCH_T %s %s' % (_k, 'go+%.3f s' % (_W[_k] - _g) if _g is not None else '%.3f' % _W[_k]), flush=True)
def save(): json.dump(ev, open(os.path.join(out, 'events.json'), 'w'), indent=1)
for _ in range(600):
    if os.path.exists(flog) and 'ONEWAY_READY' in open(flog, errors='replace').read(): break
    time.sleep(0.05)
else: raise SystemExit('fdx never became ready')
T0 = time.monotonic_ns(); ev['t0_ns'] = T0; stamp('t0_fdx_ready')
if os.environ.get('HOLDOFF'):   # slot hold-off of helix_nlsg_sic2.bit: SSB R1[31:17] = beats/4 (0 = built-in 40550 beats = 165 us)
    _ssb = memoryview(_mm.mmap(_fd, 0x1000, offset=0xB0009000)).cast('I'); _r1 = _ssb[1]
    _ssb[1] = (_r1 & 0x1FFFF) | ((int(os.environ['HOLDOFF']) // 4) << 17); ev['ssb_r1'] = [int(_r1), int(_ssb[1])]
def wait_until(t):
    while time.monotonic_ns() < T0 + int(t * 1e9): time.sleep(0.002)
wait_until(cal_at)
# 2026-11-13: best of up to CAL_TRIES fits (stop early at CAL_MIN_DB, give up after CAL_MAX_S); one weak fit (3.8 dB predicted, run e5)
# had cost 6 % of the received TBs.  The fit with the highest predicted cancellation is loaded.
# 2026-11-16: the fit now stacks CAL_CAPS (4) captures into one least-squares problem (32 k samples instead of 8 k), and the quality used to
# pick the best fit and to stop early is the IN-BAND cancellation (|f| < BAND_MHZ = 52 MHz, the 876 used subcarriers at 245.76 MS/s).
# Measured 2026-11-16 (runs M1-M4, sic/bidi/sic_meas.py): the full-band ratio |y|^2/|res|^2 (predicted_dB, kept for comparison) was
# capped at ~11 dB by out-of-band spurs (+22..27 dB at +-80..100 MHz, present with every transmitter off) and a DAC tone at -60 MHz,
# while in band the residual was already within 0.9 dB of the noise floor (self-interference 28.5 dB above it).
BAND = float(os.environ.get('BAND_MHZ', '52')) * 1e6 / 245.76e6
def inband(v):
    F = np.fft.fft(v); f = np.fft.fftfreq(len(v)); F[np.abs(f) > BAND] = 0; return np.fft.ifft(F)
def fit_once():
    X = []; Y = []
    for _ in range(int(os.environ.get('CAL_CAPS', '4'))):
        try: xa, ya = s.capture(0, 800, timeout=5.0)
        except SystemExit:
            if X: break
            raise
        X.append(c(xa)); Y.append(c(ya))
    x, y = X[0], Y[0]
    lag = find_delay(x, y, 2048); d0 = lag - PRE
    rows = []; rhs = []
    for xi, yi in zip(X, Y):
        n = np.arange(d0 + TAPS + 8, len(xi)); rows.append(np.stack([xi[n - d0 - k] for k in range(TAPS)], axis=1)); rhs.append(yi[n])
    A = np.concatenate(rows); yv = np.concatenate(rhs)
    G = A.conj().T @ A; G += 1e-6 * np.trace(G).real / TAPS * np.eye(TAPS)
    h = np.linalg.solve(G, A.conj().T @ yv); hq = quantize(h); hc = (hq[:, 0] + 1j * hq[:, 1]) / 32768
    pf = []; pb = []
    for Ai, yi in zip(rows, rhs):
        r = yi - Ai @ hc; pf.append((np.mean(abs(yi) ** 2), np.mean(abs(r) ** 2)))
        yb, rb = inband(yi), inband(r); pb.append((np.mean(abs(yb) ** 2), np.mean(abs(rb) ** 2)))
    pred = float(10 * np.log10(sum(p[0] for p in pf) / sum(p[1] for p in pf)))
    pred_band = float(10 * np.log10(sum(p[0] for p in pb) / sum(p[1] for p in pb)))
    n = np.arange(d0 + TAPS + 8, len(x)); res = y[n] - rows[0] @ hc
    info = dict(lag=int(lag), cfg_delay=int(d0), coef_q15=hq.tolist(), ref_rms=float(np.sqrt(np.mean(abs(x[n]) ** 2))), si_power=float(np.mean(abs(y[n]) ** 2)),
                residual_power=float(np.mean(abs(res) ** 2)), predicted_dB=pred, predicted_inband_dB=pred_band, captures=len(X),
                adc_peak=int(max(abs(y.real).max(), abs(y.imag).max())))
    return pred_band, info, hq, d0, x, y
tries = []
# 2026-11-20 (Claude, HANDOFF_20261120c 3.1-1): a failed calibration (no trigger -> SystemExit) used to be logged and the schedule then
# switched the SIC on anyway, with no retry.  Now up to CAL_RETRY (2) more attempts 0.5 s apart; if all fail the SIC is kept OFF
# (cal_failed in events.json) instead of being switched on with zero / stale coefficients.
cal_ok = False
for attempt in range(1 + int(os.environ.get('CAL_RETRY', '2'))):
    try:
        best = None; tc = time.monotonic()
        for k in range(int(os.environ.get('CAL_TRIES', '4'))):
            r = fit_once(); tries.append(round(r[0], 2))
            if best is None or r[0] > best[0]: best = r
            if r[0] >= float(os.environ.get('CAL_MIN_DB', '24')) or time.monotonic() - tc > float(os.environ.get('CAL_MAX_S', '2.5')): break
        pred, info, hq, d0, x, y = best
        s.wr(0x10, d0); s.set_coef([tuple(int(v) for v in r) for r in hq])
        info['t_ns'] = time.monotonic_ns(); info['tries'] = tries; info['attempt'] = attempt; ev['cal'] = info; cal_ok = True
        np.savez(os.path.join(out, 'cal_capture.npz'), x=x, y=y)
        break
    except SystemExit as e:
        ev['cal'] = dict(error=str(e), tries=tries, attempt=attempt); save(); time.sleep(0.5)
ev['cal_failed'] = not cal_ok
stamp('cal_done')
save()
for item in sched.split(','):
    f = item.split(':'); t = float(f[0]); st = int(f[1]); ag = f[2] if len(f) > 2 else 'k'
    if st and not cal_ok: st = 0   # 2026-11-20: calibration failed -> keep the SIC off
    wait_until(t); av = agc_set(ag); s.wr(0x08, st); ev['events'].append(dict(t_s=t, t_ns=time.monotonic_ns(), sic=st, agc=ag, agc_reg=av))
    if st and 'sic_on' not in _W: stamp('sic_on'); save()
    time.sleep(0.4); caps = []
    for k in range(5):                      # raw captures for offline in-band analysis: SIC on -> (RX delayed, SIC out); off -> (reference, RX in)
        try: p, q = s.capture(1 if st else 0, 800, timeout=0.25); trig = 1
        except SystemExit:
            try: p, q = s.capture(1 if st else 0, 0, timeout=0.5); trig = 0
            except SystemExit: continue
        caps.append((c(p), c(q), trig, time.monotonic_ns())); time.sleep(0.15)
    if caps: np.savez(os.path.join(out, 'caps_%05.1f_%d.npz' % (t, st)), a=np.array([k[0] for k in caps]), b=np.array([k[1] for k in caps]), trig=np.array([k[2] for k in caps]), t_ns=np.array([k[3] for k in caps]))
    save()
wait_until(end_s); _agc[0] = 800 | (1 << 31); s.wr(0x08, 0); ev['events'].append(dict(t_s=end_s, t_ns=time.monotonic_ns(), sic=0)); save()
print('ORCH_DONE')
