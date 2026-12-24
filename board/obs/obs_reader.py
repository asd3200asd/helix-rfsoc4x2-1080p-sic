#!/usr/bin/env python3
"""sic10 observer reader (runs on the board, PYNQ).

Control  : obs_hub  AXI-Lite @ 0xA000_0000 (ID 'OBS1')
Records  : obs_dma  AXI DMA S2MM simple mode (no SG) @ 0xA001_0000 -> DDR (two 64 KB ping-pong buffers)
Every DMA transfer ends at a TLAST (every 1024 records, or a pad record after ~17 ms idle).
The observer never back-pressures the functional path: while no transfer is armed the hub FIFO
(2048 records) fills, then the taps DROP and COUNT (DROPS register, drops_since in records).

2026-11-18 (after T1B3: 4 PS stalls -> 17406 FPGA drops; N_OUT - file = 32 records):
  * the DMA loop only re-arms and copies (the other buffer is armed BEFORE the finished one is copied);
    file writes go through a writer thread, so a slow SD card no longer stalls the loop
  * --rt runs the DMA loop SCHED_FIFO.  OFF by default and NOT validated: the first run with it on (T1C0, 2026-11-18
    16:59) left the PC-side board unreachable about 10 s after go (cause not identified; needed a power cycle)
  * stop: EN_MASK=0 first, then read until the hub is empty and the pad record closed the last packet,
    so N_OUT(after) - N_OUT(before) == records in the file; main() prints the HOST_CHECK line
  * the per-tap summary is computed in chunks (reading a 458 MB capture whole exhausted the PS memory)

Usage on the board:
  sudo python3 obs_reader.py --seconds 5 --out cap.bin            # arm + capture
  sudo python3 obs_reader.py --status                              # registers only
Safe procedure for a soft reset: stop DMA -> OBS_SOFT_RESET -> restart DMA (done by soft_reset()).
"""
import argparse, gc, os, queue, sys, threading, time
import numpy as np

OBS_BASE, DMA_BASE = 0xA0000000, 0xA0010000
R_ID, R_VER, R_CTRL, R_EPOCH, R_EN, R_IDLE, R_WIN = 0x00, 0x04, 0x08, 0x0C, 0x10, 0x14, 0x18
R_NIN, R_NOUT, R_LEVEL, R_DROPS, R_TS, R_ARMTS = 0x20, 0x24, 0x28, 0x2C, 0x30, 0x34
S2MM_CR, S2MM_SR, S2MM_DA, S2MM_DA_MSB, S2MM_LEN = 0x30, 0x34, 0x48, 0x4C, 0x58
FPD_SLCR_AFI_FS = 0xFD615000           # [9:8] M_AXI_HPM0_FPD width, [11:10] HPM1 (0=32,1=64,2=128)
AFI_HP2 = 0xFD3A0000                   # RDCTRL[1:0]/WRCTRL(0x14)[1:0] (0=128,1=64,2=32)


REC_BYTES, PKT_RECORDS = 32, 1024


class _Writer(threading.Thread):
    """File writes off the DMA loop.  Bounded: beyond max_bytes waiting, chunks are discarded and counted (host drop)."""
    def __init__(self, fo, max_bytes):
        super().__init__(daemon=True)
        self.fo, self.max_bytes, self.q = fo, max_bytes, queue.Queue()
        self.pending, self.peak, self.dropped_records, self.lock = 0, 0, 0, threading.Lock()

    def put(self, c):
        with self.lock:
            if self.pending + len(c) > self.max_bytes:
                self.dropped_records += len(c) // REC_BYTES
                return False
            self.pending += len(c); self.peak = max(self.peak, self.pending)
        self.q.put(c)
        return True

    def run(self):
        while True:
            c = self.q.get()
            if c is None: return
            self.fo.write(c)
            with self.lock: self.pending -= len(c)

    def close(self):
        self.q.put(None); self.join()


class ObsHub:
    def __init__(self, buf_bytes=1 << 16):
        # HPM0_FPD carries only the observer and is 32 bit: make sure the PS side agrees before any access
        ObsHub.check_ports(fix=True)
        from pynq import MMIO, allocate
        assert buf_bytes >= PKT_RECORDS * REC_BYTES
        self.r = MMIO(OBS_BASE, 0x1000)
        self.d = MMIO(DMA_BASE, 0x10000)
        self.bufs = [allocate(shape=(buf_bytes,), dtype=np.uint8) for _ in range(2)]   # ping-pong
        self.buf_bytes = buf_bytes

    # ---------------- PS port widths ----------------
    @staticmethod
    def check_ports(fix=False):
        from pynq import MMIO
        s = MMIO(FPD_SLCR_AFI_FS, 0x10); a = MMIO(AFI_HP2, 0x20)
        v = s.read(0); hpm0 = (v >> 8) & 3
        out = dict(AFI_FS=hex(v), HPM0_FPD_width={0: 32, 1: 64, 2: 128}.get(hpm0, "?"),
                   HP2_rd={0: 128, 1: 64, 2: 32}.get(a.read(0) & 3, "?"), HP2_wr={0: 128, 1: 64, 2: 32}.get(a.read(0x14) & 3, "?"))
        if fix and hpm0 != 0:              # observer HPM0 is 32 bit in sic10 v1
            s.write(0, v & ~(3 << 8)); out["fixed_AFI_FS"] = hex(s.read(0))
        return out

    # ---------------- registers ----------------
    def status(self):
        g = self.r.read
        return dict(ID=hex(g(R_ID)), VERSION=hex(g(R_VER)), EPOCH=g(R_EPOCH), EN_MASK=hex(g(R_EN)),
                    IDLE_TO=g(R_IDLE), WIN_LEN=g(R_WIN), N_IN=g(R_NIN), N_OUT=g(R_NOUT),
                    LEVEL=g(R_LEVEL), DROPS=g(R_DROPS), TS=g(R_TS), ARM_TS=g(R_ARMTS),
                    DMA_CR=hex(self.d.read(S2MM_CR)), DMA_SR=hex(self.d.read(S2MM_SR)))

    def config(self, idle_to=None, win_len=None, en_mask=None):
        if idle_to is not None: self.r.write(R_IDLE, idle_to & 0xFFFF)
        if win_len is not None: self.r.write(R_WIN, win_len & 0xFFFF)
        if en_mask is not None: self.r.write(R_EN, en_mask & 0xFFFFFFFF)

    def arm(self):
        """New epoch.  Re-ARM after changing EN_MASK (seq gaps from masked taps are not counted as drops)."""
        self.r.write(R_CTRL, 1)
        return self.r.read(R_EPOCH)

    def dma_reset(self):
        self.d.write(S2MM_CR, 4)
        t = time.time()
        while self.d.read(S2MM_CR) & 4:
            if time.time() - t > 0.1: raise RuntimeError("S2MM reset stuck")
        self.d.write(S2MM_CR, 1)               # RS=1, no interrupts (polled)

    def soft_reset(self):
        self.d.write(S2MM_CR, 4)                # stop DMA first: soft reset drops TVALID mid-handshake
        self.r.write(R_CTRL, 2)
        time.sleep(0.001)
        self.dma_reset()

    # ---------------- capture ----------------
    def _arm_dma(self, i):
        pa = self.bufs[i].physical_address
        self.d.write(S2MM_DA, pa & 0xFFFFFFFF)
        self.d.write(S2MM_DA_MSB, pa >> 32)
        self.d.write(S2MM_LEN, self.buf_bytes)

    def _wait(self, timeout):
        """Wait for the armed transfer.  Returns its byte count, or None on timeout (the transfer STAYS armed)."""
        t = time.time(); last = t
        while True:
            sr = self.d.read(S2MM_SR)
            now = time.time()
            gap = now - last; last = now
            if gap > self.max_gap: self.max_gap = gap
            if gap > 0.010 and len(self.gaps) < 64: self.gaps.append((round(now - self.t0, 3), round(gap * 1e3, 1)))
            if sr & 0x2 or sr & 0x1000:        # idle or IOC
                break
            if sr & 0x70:
                raise RuntimeError("S2MM error SR=0x%x" % sr)
            if now - t > timeout:
                return None
            time.sleep(0.0002)
        self.d.write(S2MM_SR, 0x1000)
        return self.d.read(S2MM_LEN)

    def capture(self, seconds, arm=True, packet_timeout=0.1, out=None, stop_file=None, en_mask=None, rt=False,
                max_pending=256 << 20):
        """Read records for `seconds` (or until `stop_file` exists).
        en_mask given: taps are enabled here (after the DMA is armed) and set to 0 before the final drain, so that
        N_OUT(after) - N_OUT(before) == records delivered.  en_mask=None: EN_MASK is left alone (count not exact).
        out=None: return the bytes; out=<open binary file>: stream to it (writer thread) and return b"".
        Returns (raw bytes, status before, status after); self.host has the host-side counters."""
        self.max_gap, self.gaps, self.t0 = 0.0, [], time.time()
        if en_mask is not None: self.config(en_mask=0)
        self.dma_reset()
        s0 = self.status()
        chunks, wr, nbytes = [], None, 0
        if out is not None:
            wr = _Writer(out, max_pending); wr.start()       # started before the policy change: stays SCHED_OTHER
        rt_state = "off"
        if rt:
            try:
                os.sched_setscheduler(0, os.SCHED_FIFO, os.sched_param(40)); rt_state = "SCHED_FIFO 40"
            except Exception as e:
                rt_state = "failed: %s" % e
        sw = sys.getswitchinterval(); sys.setswitchinterval(0.0005); gc.disable()
        cur = 0
        try:
            self._arm_dma(cur)
            self.t0 = time.time(); self.max_gap = 0.0; self.gaps = []
            if en_mask is not None: self.config(en_mask=en_mask)
            if arm: self.arm()

            def take(n):
                nonlocal cur, nbytes
                done = cur; cur ^= 1
                self._arm_dma(cur)                       # re-arm first, copy afterwards
                b = self.bufs[done]; b.invalidate()
                c = bytes(b[:n]); nbytes += n
                if wr is None: chunks.append(c)
                else: wr.put(c)

            t_end = time.time() + seconds
            while time.time() < t_end and not (stop_file and os.path.exists(stop_file)):
                n = self._wait(packet_timeout)
                if n is not None: take(n)
            # stop: quiet taps, then read until the hub FIFO is empty and the pad record (~17 ms idle) closed the packet
            if en_mask is not None: self.config(en_mask=0)
            quiet, t_dead = 0, time.time() + (3.0 if en_mask is not None else 0.3)
            while time.time() < t_dead and quiet < 2:
                n = self._wait(0.06)
                if n is not None: take(n); quiet = 0
                elif self.r.read(R_LEVEL) == 0: quiet += 1
            drained = quiet >= 2
        finally:
            if rt_state.startswith("SCHED_FIFO"):
                try: os.sched_setscheduler(0, os.SCHED_OTHER, os.sched_param(0))
                except Exception: pass
            sys.setswitchinterval(sw); gc.enable()
            if wr is not None: wr.close()
        s1 = self.status()
        self.d.write(S2MM_CR, 4)                # cancel the armed (empty) transfer; DMA left halted until the next capture
        dn = (s1["N_OUT"] - s0["N_OUT"]) & 0xFFFFFFFF
        hd = wr.dropped_records if wr else 0
        self.host = dict(dN_OUT=dn, dN_IN=(s1["N_IN"] - s0["N_IN"]) & 0xFFFFFFFF, read_records=nbytes // REC_BYTES,
                         file_records=nbytes // REC_BYTES - hd, HOST_DROP=hd, NOT_READ=dn - nbytes // REC_BYTES,
                         FPGA_DROPS=(s1["DROPS"] - s0["DROPS"]) & 0xFFFFFFFF, drained=drained, level_after=s1["LEVEL"],
                         rt=rt_state, max_poll_gap_ms=round(self.max_gap * 1e3, 1), poll_gaps_over_10ms=self.gaps,
                         writer_peak_MB=round(wr.peak / 2 ** 20, 1) if wr else 0)
        return b"".join(chunks), s0, s1


def summarize(path, chunk=1 << 22):
    """Per-tap record count and drops_since sum, read in chunks (never the whole file in memory)."""
    cnt, drp, pads = {}, {}, 0
    with open(path, "rb") as f:
        while True:
            b = f.read(chunk)
            if not b: break
            a = np.frombuffer(b[:len(b) // REC_BYTES * REC_BYTES], dtype="<u4").reshape(-1, 8)
            bid, ds = a[:, 0] & 0xFF, (a[:, 5] >> 16).astype(np.int64)
            for v in np.unique(bid):
                m = bid == v
                cnt[int(v)] = cnt.get(int(v), 0) + int(m.sum()); drp[int(v)] = drp.get(int(v), 0) + int(ds[m].sum())
    pads = cnt.pop(0xFF, 0); drp.pop(0xFF, None)
    return cnt, drp, pads


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=float, default=2.0)
    ap.add_argument("--out", default="obs_cap.bin")
    ap.add_argument("--status", action="store_true")
    ap.add_argument("--idle-to", type=int); ap.add_argument("--win-len", type=int)
    ap.add_argument("--en-mask", type=lambda x: int(x, 0))
    ap.add_argument("--fix-ports", action="store_true")
    ap.add_argument("--stop-file", help="stop early when this file appears")
    ap.add_argument("--keep-en", action="store_true", help="leave the taps enabled after the capture (sic10b default: EN=0)")
    ap.add_argument("--rt", action="store_true", help="DMA loop SCHED_FIFO (NOT validated, see the header)")
    a = ap.parse_args()
    print("PORTS", ObsHub.check_ports(fix=a.fix_ports), flush=True)
    h = ObsHub()
    if a.status:
        print(h.status()); return
    # sic10b: EN_MASK resets to 0 (idle taps do not toggle).  capture() enables the taps after arming the DMA and
    # quiets them before the final drain (exact N_OUT accounting).
    nt = (h.r.read(R_VER) >> 8) & 0xFF
    en = a.en_mask if a.en_mask is not None else (1 << nt) - 1
    h.config(a.idle_to, a.win_len)
    try:
        with open(a.out, "wb") as fo:
            _, s0, s1 = h.capture(a.seconds, out=fo, stop_file=a.stop_file, en_mask=en, rt=a.rt)
    finally:
        h.config(en_mask=en if a.keep_en else 0)
    print("STATUS_BEFORE", s0); print("STATUS_AFTER", s1)
    hc = h.host
    print("HOST_CHECK", hc, flush=True)
    print("HOST_VERDICT", "OK" if hc["NOT_READ"] == 0 and hc["HOST_DROP"] == 0 and hc["drained"] else "MISMATCH",
          "fpga_drops=%d" % hc["FPGA_DROPS"], flush=True)
    from obs_records import TAPS
    cnt, drp, pads = summarize(a.out)
    print("records", sum(cnt.values()), "pads", pads, "bytes", os.path.getsize(a.out), "->", a.out)
    for bid, (nm, cm, win) in TAPS.items():
        print("  %-9s n=%8d drops_in_records=%d" % (nm, cnt.get(bid, 0), drp.get(bid, 0)))
    for bid in sorted(set(cnt) - set(TAPS)):
        print("  bid 0x%02X n=%8d (not in TAPS)" % (bid, cnt[bid]))


if __name__ == "__main__":
    main()
