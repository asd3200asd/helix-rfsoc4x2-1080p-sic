#!/usr/bin/env python3
"""Cancel your own transmitter on real RFSoC4x2 recordings.  Needs numpy; matplotlib only for the figure.

  python3 sic_demo.py

Part 1 (self_only.npz): fit an 8-tap filter on the first half, test it on the second half.
Part 2 (two_way.npz):   the FPGA canceller's input and output; look for the other board's sync code (3GPP PSS).
Samples are int16 I/Q at 491.52 MS/s, 8192 samples (17 us) per capture."""
import os
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
FS, NFFT, TAPS, PRE = 491.52e6, 2048, 8, 2


def iq(a):
    return a[..., 0].astype(float) + 1j * a[..., 1]


def in_band(v):
    """Keep the 876 subcarriers (240 kHz apart, 210 MHz) that carry the OFDM signal."""
    f = np.fft.fftfreq(len(v)) * NFFT
    return np.fft.ifft(np.fft.fft(v) * (np.abs(f + 0.5) <= 438.5))


def power(v):
    return np.mean(np.abs(v) ** 2)


def cancel(tx, rx):
    """Least squares on the first half.  Returns rx, rx minus own signal, and where the test half starts."""
    n = len(tx)
    c = np.fft.ifft(np.fft.fft(rx, 2 * n) * np.conj(np.fft.fft(tx, 2 * n)))
    d = int(np.argmax(np.abs(c[:n // 2]))) - PRE
    k = np.arange(max(d, 0) + TAPS, n)
    A = np.stack([tx[k - d - i] for i in range(TAPS)], axis=1)
    half = len(k) // 2
    h = np.linalg.lstsq(A[:half], rx[k][:half], rcond=1e-4)[0]
    return rx[k], rx[k] - A @ h, half


def pss(nid2):
    x = [0, 1, 1, 0, 1, 1, 1]
    for i in range(120):
        x.append((x[i + 4] + x[i]) % 2)
    return np.array([1 - 2 * x[(i + 43 * nid2) % 127] for i in range(127)], float)


def pss_match(v, code, step=16):
    """Best match (0..1) with a sync code over all frequency positions, for each start time."""
    t = np.arange(0, len(v) - NFFT, step)
    Z = np.fft.fftshift(np.fft.fft(np.stack([v[i:i + NFFT] for i in t]), axis=1), axes=1)[:, 586:1462]
    D = Z[:, 1:] * np.conj(Z[:, :-1])                      # subcarrier to subcarrier: phase and small timing errors drop out
    ref = code[1:] * code[:-1]
    num = np.abs(np.stack([np.correlate(r, ref, 'valid') for r in D]))
    E = np.cumsum(np.pad(np.abs(Z) ** 2, ((0, 0), (1, 0))), axis=1)
    E = E[:, 127:] - E[:, :-127]
    q = num / E
    return t / FS * 1e6, q.max(axis=1)


if __name__ == '__main__':
    z = np.load(os.path.join(HERE, 'self_only.npz'))
    rx, res, half = cancel(in_band(iq(z['tx'])), in_band(iq(z['rx'])))
    print('Part 1  own signal removed: %.1f dB (second half, not used for the fit)' % (10 * np.log10(power(rx[half:]) / power(res[half:]))))
    z = np.load(os.path.join(HERE, 'two_way.npz'))
    print('Part 2  capture   power removed   match with the other board (PSS1), before -> after')
    best = None
    for i, (a, b) in enumerate(zip(iq(z['before']), iq(z['after']))):
        a, b = in_band(a), in_band(b)
        ma, mb = pss_match(a, pss(1)), pss_match(b, pss(1))
        print('        %d          %4.1f dB        %.2f -> %.2f' % (i, 10 * np.log10(power(a) / power(b)), ma[1].max(), mb[1].max()))
        if best is None or mb[1].max() > best[1][1].max():
            best = ma, mb
    try:
        import matplotlib
        matplotlib.use('Agg')
        import matplotlib.pyplot as plt
    except ImportError:
        raise SystemExit('matplotlib not found: no figure')
    plt.rcParams.update({'font.family': ['Arial', 'DejaVu Sans'], 'font.size': 19})
    fig, ax = plt.subplots(figsize=(12, 6.2), dpi=200)
    ax.plot(best[1][0], best[1][1], color='#2a78d6', lw=3, label='After cancellation')
    ax.plot(best[0][0], best[0][1], color='#eb6834', lw=2.5, ls='--', label='Before cancellation')
    ax.set(xlabel='Time (µs)', ylabel="Match with the other\nboard's sync code", ylim=(0, 1.05), xlim=(0, best[0][0][-1]))
    ax.grid(color='#e3e3e3'); ax.spines[['top', 'right']].set_visible(False)
    ax.legend(frameon=False, loc='upper right')
    fig.tight_layout()
    fig.savefig(os.path.join(HERE, 'sic_demo.png'))
    print('figure: sic_demo.png')
