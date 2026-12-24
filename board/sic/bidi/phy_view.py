"""Receive-side PHY view for the demo page (Claude, 2026-11-15): sync, CFO and a QPSK constellation from one SIC-block capture.
analyse(r): r = 8192 complex samples at the SIC block (RF-ADC after the DDC, 245.76 MS/s; use the SIC output so the own transmitter is
mostly removed).  Numerology of the run (radio_control.cpp update_config_parameters): FFT 2048, 120 kHz subcarriers, CP 400 (first
symbol of the slot) / 144, 14 symbols per slot, 73 RB = 876 subcarriers around DC (fftshift bins 586..1461, measured on the own signal).
  1. band-pass to the 876 subcarriers (the ADC also sees a strong signal ~70-110 MHz above the carrier, outside the band)
  2. sync: CP correlation over 144 samples at lag 2048, normalised (1 = perfect OFDM cyclic prefix); CFO from its phase (+-60 kHz)
  3. CFO correction, FFT of the whole symbols in the capture (~3), blind equalisation: magnitude smoothed over 17 subcarriers,
     linear phase over subcarriers (timing), then phase per symbol and subcarrier from the 4th power smoothed over 49 subcarriers (QPSK; DMRS/PTRS/SSB carry QPSK/BPSK too)
  4. EVM to the nearest QPSK point -> SNR estimate.  No DMRS channel estimate: an illustration, not the receiver's own metric.
Checked offline 2026-11-15 on run k8 captures: own transmit signal sync 0.999, EVM 23 %; one of five post-SIC windows had the remote
signal (sync 0.945, CFO -8.3 kHz, SNR 6.4 dB), the others only noise and residual (sync < 0.4), hence the sync >= 0.6 gate."""
import numpy as np
FS, N, CP, BAND = 245.76e6, 2048, 144, (586, 1462)
QP = np.array([1 + 1j, 1 - 1j, -1 + 1j, -1 - 1j]) / np.sqrt(2)
SYNC_MIN = 0.6                                                           # constellation
CFO_SYNC_MIN = 0.85                                                     # CFO (low sync: biased by noise/residual)
PH_WIN = 49


def analyse(r, npts=500):
    r = np.asarray(r, complex); L = len(r); out = dict(present=False)
    if L < N + CP + 64:
        return out
    F = np.fft.fft(r); f = np.fft.fftfreq(L) * N                       # in 120 kHz subcarrier units
    inb = np.abs(f + 0.5) <= 438.5; oob = (np.abs(f) > 470) & (np.abs(f) < 560)
    out['inband_over_floor_dB'] = round(float(10 * np.log10(np.mean(np.abs(F[inb]) ** 2) / max(np.mean(np.abs(F[oob]) ** 2), 1e-9))), 1)
    F[~inb] = 0; r = np.fft.ifft(F)
    c = r[:-N] * np.conj(r[N:]); e = (np.abs(r[:-N]) ** 2 + np.abs(r[N:]) ** 2) / 2
    k = np.ones(CP); P = np.convolve(c, k, 'valid'); R = np.convolve(e, k, 'valid')
    M = np.abs(P) / np.maximum(R, 1e-9)
    n0 = int(np.argmax(M[:min(len(M), N + CP)])); m0 = float(M[n0])
    # CFO from the CP correlation summed over every symbol of the capture (the next CP starts N + CP later; +-3 samples search)
    Pt = 0j; k = n0
    while k < len(M):
        j = k + int(np.argmax(M[max(k - 3, 0):k + 4])) - min(k, 3) if k > n0 else k
        if M[j] > 0.5: Pt += P[j]
        k = j + N + CP
    out.update(sync=round(m0, 3))
    if m0 >= CFO_SYNC_MIN:
        out['cfo_hz'] = int(round(float(-np.angle(Pt) * FS / (2 * np.pi * N))))
    if m0 < SYNC_MIN:
        return out
    rc = r * np.exp(-2j * np.pi * out.get('cfo_hz', 0) / FS * np.arange(L))
    syms = []; s = n0 + CP - 8
    while s + N <= L:
        syms.append(np.fft.fftshift(np.fft.fft(rc[s:s + N]))); s += N + CP
    if not syms:
        return out
    Z = np.array(syms)[:, BAND[0]:BAND[1]]
    Z = Z / np.sqrt(np.convolve(np.mean(np.abs(Z) ** 2, 0), np.ones(17) / 17, 'same'))
    Z4 = Z ** 4                                                         # first the linear phase over subcarriers (timing offset)
    Z = Z * np.exp(-1j * np.angle(np.sum(Z4[:, 1:] * np.conj(Z4[:, :-1]))) / 4 * np.arange(Z.shape[1]))
    for i in range(len(Z)):                                             # then phase per symbol and subcarrier from the 4th power smoothed over
        h4 = np.convolve(Z[i] ** 4, np.ones(PH_WIN), 'same')            # PH_WIN subcarriers (QPSK: a 90 deg ambiguity does not matter)
        Z[i] *= np.exp(-1j * np.angle(h4) / 4 + 1j * np.pi / 4)
    d = np.min(np.abs(Z.reshape(-1, 1) - QP), axis=1); evm = float(np.sqrt(np.mean(d ** 2)))
    pts = Z.reshape(-1); sel = np.random.default_rng().choice(len(pts), min(npts, len(pts)), replace=False)
    out.update(present=True, n_sym=len(syms), evm_pct=round(100 * evm, 1), snr_dB=round(float(-20 * np.log10(max(evm, 1e-3))), 1),
               pts=[[round(float(z.real), 2), round(float(z.imag), 2)] for z in pts[sel]])
    return out
