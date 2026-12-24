"""sic10 observer record ABI 1 -- shared decoder (no PYNQ dependency).

Record = 8 x uint32 little-endian (32 bytes):
  w0 = ver[31:24] flags[23:16] epoch[15:8] bid[7:0]
  w1 = seq, w2 = ts_first, w3 = ts_last, w4 = beats
  w5 = drops_since[31:16] stall[15:0]
  w6, w7 = content by CM (0 handshake: gaps, max gap; 1 power: sum x^2 >> 8, {peak, clips}; 2 CRC: crc32, first word)
bid 0xFF = pad record (closes a DMA packet), skip it.
"""
import numpy as np

REC_DTYPE = np.dtype([("w0", "<u4"), ("seq", "<u4"), ("ts_first", "<u4"), ("ts_last", "<u4"),
                      ("beats", "<u4"), ("w5", "<u4"), ("w6", "<u4"), ("w7", "<u4")])

FLAG_FIRST, FLAG_IDLE, FLAG_WIN, FLAG_STALL_SAT, FLAG_CLIP, FLAG_DROPS, FLAG_GAP_SAT = 1, 2, 4, 8, 16, 32, 64

# sic10 v1-build tap table (must match nlsg/ip_obs/gen/taps_sic10.json)
TAPS = {
    0x00: ("B00_I", 1, True),  0x01: ("B00_Q", 1, True),
    0x04: ("B01_I", 1, True),  0x05: ("B01_Q", 1, True),
    0x08: ("B02_I", 1, True),  0x09: ("B02_Q", 1, True),
    0x10: ("B04_0", 1, True),  0x11: ("B04_1", 1, True), 0x12: ("B04_2", 1, True), 0x13: ("B04_3", 1, True),
    0x14: ("B05_I", 1, False), 0x15: ("B05_Q", 1, False),
    0x1C: ("B07_I", 1, False), 0x1D: ("B07_Q", 1, False),
    0x28: ("B10_I", 1, False), 0x29: ("B10_Q", 1, False),
    0x30: ("B12_I", 1, False), 0x31: ("B12_Q", 1, False),
    0x34: ("B13_I", 0, False), 0x35: ("B13_Q", 0, False),
    0x38: ("B14_LLRI", 0, False), 0x3A: ("B14_PACK", 0, False),
    0x3C: ("B15_0", 2, False), 0x3D: ("B15_1", 2, False),
}
TAP_INDEX = {bid: i for i, bid in enumerate(TAPS)}       # EN_MASK bit = order in the hub
SLOT_CHAIN = ["B05_I", "B07_I", "B10_I", "B12_I", "B13_I", "B14_LLRI", "B15_0"]   # per-slot path order
CLK_HZ = 245.76e6


def decode(buf):
    """bytes / np.uint8 / np.uint32 array -> structured array of records (pads removed)."""
    a = np.frombuffer(memoryview(buf).cast("B") if not isinstance(buf, np.ndarray) else buf.view(np.uint8), dtype=REC_DTYPE)
    bid = a["w0"] & 0xFF
    return a[bid != 0xFF]


def fields(r):
    """structured array -> dict of numpy columns with the packed fields split out."""
    w0, w5 = r["w0"], r["w5"]
    return dict(bid=(w0 & 0xFF).astype(np.int32), epoch=((w0 >> 8) & 0xFF).astype(np.int32),
                flags=((w0 >> 16) & 0xFF).astype(np.int32), ver=(w0 >> 24).astype(np.int32),
                seq=r["seq"].astype(np.int64), ts_first=r["ts_first"].astype(np.int64),
                ts_last=r["ts_last"].astype(np.int64), beats=r["beats"].astype(np.int64),
                stall=(w5 & 0xFFFF).astype(np.int64), drops_since=(w5 >> 16).astype(np.int64),
                w6=r["w6"].astype(np.int64), w7=r["w7"].astype(np.int64))


def unwrap_ts(ts):
    """32-bit timestamps (245.76 MHz, wrap ~17.5 s) in arrival order -> monotonic int64."""
    ts = np.asarray(ts, dtype=np.int64)
    d = np.diff(ts, prepend=ts[:1])
    wraps = np.cumsum(d < -(1 << 31))
    return ts + (wraps << 32)


def check_identity(f):
    """Per (epoch, bid): seq continuity explained by drops_since; returns dict of problems.
    Contract: FIRST record has seq == drops_since; otherwise seq == prev + 1 + drops_since
    (drops_since saturates at 0xFFFF; EN_MASK changes mid-epoch also leave gaps -> re-ARM after changing EN_MASK)."""
    probs = {}
    order = np.lexsort((np.arange(len(f["seq"])), f["bid"], f["epoch"]))
    last = {}
    for i in order:
        key = (int(f["epoch"][i]), int(f["bid"][i]))
        sq, ds, fl = int(f["seq"][i]), int(f["drops_since"][i]), int(f["flags"][i])
        if fl & FLAG_FIRST:
            ok = (sq == ds) and key not in last
        else:
            ok = key in last and (ds == 0xFFFF and sq > last[key] or sq == last[key] + 1 + ds)
        if not ok:
            probs.setdefault(key, []).append((sq, last.get(key), ds, fl))
        last[key] = sq
    return probs
