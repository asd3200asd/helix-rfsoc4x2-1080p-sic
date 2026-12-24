#!/usr/bin/env python3
"""Linux port of the HELIX PS control application (FreeRTOS v46_helix_qsfp_app) for helix_nlsg.bit.

Receives the original text commands that the HELIX host library sends to UDP port 10000
(PL NetworkLayer socket 1 -> eth_dma_internal S2MM), executes them, and replies through the
same DMA (MM2S -> router -> socket 1).  Run as root AFTER nl_tap_bridge.py has loaded the
bitstream and configured the NetworkLayer:
  sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr /usr/local/share/pynq-venv/bin/python3 -B -u helix_ctrl_service.py helix_nlsg.bit
Claude, 2026-11-10.  Command set and semantics follow cmd_parser.c / tx_driver.c / rx_driver.c / rfdc_driver.c.
"""
import argparse, os, signal, struct, sys, time
import numpy as np

REG_BASE, REG_SPAN = 0xB0000000, 0x00130000
SM, PKTZ, TX_XBAR, RX_XBAR, MODE_GPIO = 0xB000A000, 0xB0015000, 0xB0030000, 0xB0020000, 0xB0120000
UDP_CMD_ACK, UDP_CMD_FAILED = 16, 3
FIFO_SIZE = 64 * 1024 * 4
GPIO_BANK_OFFSET = 78
HARD_RESET_TX, HARD_RESET_RX, LBM_START, LBM_LOAD_DATA, LBM_LOOPBACK, LBM_RST, ENABLE_RECV = range(7)
SPLIT_6, SPLIT_7_3, SPLIT_7_2, SPLIT_7_2x, SPLIT_8, SPLIT_HW = 1, 2, 3, 4, 5, 6
D = None  # "disabled"
TX_SPLITS = {SPLIT_6: [0, 1, 2, 3, D, D],   # helix_nlsg_s6.bit: ldpc_tx_enc (0xB0011000) sits in front of S00; host enables it via writeReg
             SPLIT_7_3: [0, 1, 2, 3, D, D], SPLIT_7_2: [D, 0, 2, 3, D, D], SPLIT_7_2x: [D, D, 0, 3, D, D],
             SPLIT_8: [D, D, D, 4, 0, D], SPLIT_HW: [D, D, D, D, D, 0]}
RX_SPLITS = {SPLIT_6: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], SPLIT_7_3: [0, 1, 2, 3, 4, 5, D, D, 6, 7],
             SPLIT_7_2: [0, 1, 2, 3, D, D, D, D, 4, 5], SPLIT_7_2x: [0, 1, D, D, D, D, D, D, 2, 3],
             SPLIT_8: [D, D, D, D, D, D, D, D, 0, 1], 6: [10, 11, D, D, D, D, D, D, 2, 3]}
ARGT = {"initplatform": "", "setncofreq": "uuudi", "setnyquistzone": "uuuu", "setqmcsettings": "uuuud",
        "writereg": "li", "readreg": "l", "setfreezecal": "i", "triggertx": "u", "triggerrx": "uuuuu",
        "loadssb": "u", "changetxsplit": "u", "changerxsplit": "u", "enablerx": "u", "configudpserver": "uu"}


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


class Service:
    def __init__(self, bitfile, verbose):
        import xrfdc  # noqa: F401  (must be imported BEFORE Overlay() so the RFDC driver binds)
        import network_layer  # noqa: F401  (registers the NetworkLayer driver)
        from pynq import GPIO, MMIO, Overlay, allocate
        self.verbose = verbose
        import os; self.busy = bool(os.environ.get("HELIX_CTRL_BUSY", os.environ.get("HELIX_BUSY")))   # HELIX_BUSY=1: poll the control DMA without sleeping
        self.tx_wait = float(os.environ.get("HELIX_TX_WAIT_S", "0.5")); self.tx_busy_n = self.tx_busy_to = self.tx_dups = 0; self.tx_seq = None; self.tx_busy_max = 0.0
        self.kick_file = os.environ.get("HELIX_KICK_FILE", "/dev/shm/helix_tx_kick"); self.kicks = 0   # see tx_kick()
        self.kick_tb = int(os.environ.get("HELIX_KICK_TB_BYTES", "1352"))
        self.ol = Overlay(bitfile, download=False)
        self.reg = MMIO(REG_BASE, REG_SPAN)
        self.allocate = allocate
        base = GPIO.get_gpio_base() + GPIO_BANK_OFFSET
        self.gpio = [GPIO(base + i, "out") for i in range(7)]
        self.cdma = self.ol.eth_dma_internal.axi_eth_dma_internal     # control DMA (simple mode)
        self.tdma = self.ol.tx_blocks.axi_dma_0                       # SSB/LBM loader DMA (simple mode)
        self.rxbuf = allocate(shape=(16384,), dtype=np.uint8)
        self.txbuf = allocate(shape=(8,), dtype=np.uint8)
        self.rf = self.ol.usp_rf_data_converter_0
        self._obs = None   # Claude 2026-11-19 rfdc_evt: obs_hub TS for the RF-stage event log (only if this bit has the observer)
        try:
            if "obs_hub" in self.ol.ip_dict and os.environ.get("HELIX_RFDC_EVT", "1") != "0":
                from pynq import MMIO
                _m = MMIO(0xA0000000, 0x1000)
                if _m.read(0x00) == 0x4F425331: self._obs = _m
        except Exception:
            self._obs = None

    # ---- low level -------------------------------------------------------
    def w(self, addr, val):
        if not REG_BASE <= addr < REG_BASE + REG_SPAN:
            raise ValueError(f"address 0x{addr:x} outside PL register window")
        self.reg.write(addr - REG_BASE, val & 0xFFFFFFFF)

    def r(self, addr):
        if not REG_BASE <= addr < REG_BASE + REG_SPAN:
            raise ValueError(f"address 0x{addr:x} outside PL register window")
        return self.reg.read(addr - REG_BASE)

    def pulse(self, pin, us=10):
        self.gpio[pin].write(1); time.sleep(us * 1e-6); self.gpio[pin].write(0)

    def reply(self, value):
        # Claude 2026-11-26 ctrlseq: a command that carried "@<tag>" gets its ACK / FAILED as code | tag << 8, so the host can match the
        # reply to the command (fdx_bidi_afdm4 ONEWAY_CTRLSEQ).  Untagged commands (readReg values, old hosts) are answered as before.
        tag = getattr(self, "cur_tag", None)
        if tag and value in (UDP_CMD_ACK, UDP_CMD_FAILED):
            value = (value & 0xFF) | (tag & 0xFFFFFF) << 8; self.n_tagged = getattr(self, "n_tagged", 0) + 1
        self.txbuf[:4] = np.frombuffer(struct.pack("<I", value & 0xFFFFFFFF), dtype=np.uint8)
        self.cdma.sendchannel.transfer(self.txbuf, nbytes=4)
        t0 = time.monotonic()
        while not self.cdma.sendchannel.idle:
            if time.monotonic() - t0 > 1.0:
                raise RuntimeError("control reply DMA timeout")

    def recv_packet(self, timeout=None, stop=None):
        """One UDP control payload (bytes) or None on timeout/stop."""
        ch = self.cdma.recvchannel
        if not getattr(self, "_rx_armed", False):
            ch.transfer(self.rxbuf); self._rx_armed = True
        t0 = time.monotonic()
        while not ch.idle:
            if stop and stop():
                return None
            if timeout is not None and time.monotonic() - t0 > timeout:
                return None
            if not self.busy: time.sleep(0.0005)
        self._rx_armed = False
        n = self.cdma.mmio.read(0x58)                    # S2MM_LENGTH: bytes actually received
        self.rxbuf.invalidate()
        return bytes(self.rxbuf[:n])

    def set_switch(self, base, table):
        self.w(base, 0)                                  # RegUpdateDisable
        for mi, si in enumerate(table):
            self.w(base + 0x40 + 4 * mi, 0x80000000 if si is None else si)
        self.w(base, 0x2)                                # RegUpdateEnable (commit)

    def block(self, typ, tile, blk):
        tiles = self.rf.adc_tiles if typ == 0 else self.rf.dac_tiles
        return tiles[tile], tiles[tile].blocks[blk]

    def _rfdc_evt(self, **kw):   # Claude 2026-11-19 rfdc_evt: RF-stage observer event (rfdc_obs.py / rfdc_join.py)
        if os.environ.get("HELIX_RFDC_EVT", "1") == "0": return
        try:
            import json
            ts = self._obs.read(0x30) if getattr(self, "_obs", None) is not None else None
            with open("/dev/shm/rfdc_evt.jsonl", "a") as fh:
                fh.write(json.dumps(dict(kw, src="svc", ts=ts, t=time.time())) + "\n")
        except Exception:
            pass

    def set_mixer(self, typ, tile, blk, freq):
        x = self.xrfdc; t, b = self.block(typ, tile, blk)
        b.MixerSettings = {"CoarseMixFreq": x.COARSE_MIX_BYPASS, "EventSource": x.EVNT_SRC_TILE if typ == 0 else x.EVNT_SRC_IMMEDIATE,
                           "FineMixerScale": x.MIXER_SCALE_1P0, "Freq": freq, "PhaseOffset": 0.0, "MixerType": x.MIXER_TYPE_FINE,
                           "MixerMode": x.MIXER_MODE_R2C if typ == 0 else x.MIXER_MODE_C2R}
        b.ResetNCOPhase(); b.UpdateEvent(x.EVENT_MIXER)
        self._rfdc_evt(evt="set_mixer", typ=int(typ), tile=int(tile), blk=int(blk), freq=float(freq), nco_reset=1)   # Claude 2026-11-19 rfdc_evt

    # ---- init_drivers() --------------------------------------------------
    def init(self, skip_clocks):
        import xrfdc
        self.xrfdc = xrfdc
        if not skip_clocks:
            import xrfclk
            xrfclk.set_ref_clks(lmk_freq=245.76, lmx_freq=491.52)
            time.sleep(0.5); log("clocks: LMK 245.76 / LMX 491.52 set")
        for typ, tile in ((0, 2), (1, 0)):               # conv_init: ADC tile 2, DAC tile 0
            t, b = self.block(typ, tile, 0)
            t.Reset(); time.sleep(0.2)
            log(("ADC" if typ == 0 else "DAC"), "tile", tile, "status", dict(b.BlockStatus))
        # RFSoC4x2: one real DAC (B) and one real ADC (B).  The design default mixer mode reads back C2C, which
        # is wrong here; Codex's approved v46 coax runtime uses DAC C2R / ADC R2C, DAC VOP 2250 uA, ADC DSA 0 dB.
        dac = self.rf.dac_tiles[0].blocks[0]; adc = self.rf.adc_tiles[2].blocks[0]
        import os   # antenna tests: HELIX_DAC_VOP=<uA, 2250..40500> HELIX_ADC_DSA=<dB attenuation, 0..27>
        adc.DSA = {"DisableRTS": 1, "Attenuation": float(os.environ.get("HELIX_ADC_DSA") or 0.0)}
        self._rfdc_evt(evt="dsa", value=float(os.environ.get("HELIX_ADC_DSA") or 0.0))   # Claude 2026-11-19 rfdc_evt
        dac.SetDACVOP(int(os.environ.get("HELIX_DAC_VOP") or 2250))
        self._rfdc_evt(evt="vop", value=int(os.environ.get("HELIX_DAC_VOP") or 2250))   # Claude 2026-11-19 rfdc_evt
        log("DAC VOP uA", int(os.environ.get("HELIX_DAC_VOP") or 2250))
        if os.environ.get("HELIX_DAC_INVSINC") == "1":   # Claude 2026-11-18: rfknob r3 measured +2.7 dB in-band TX power
            dac.InvSincFIR = 1
            log("DAC InvSincFIR", int(dac.InvSincFIR))
        for typ, tile, freq in ((1, 0, 400.0), (0, 2, -400.0)):   # NCO_init
            self.set_mixer(typ, tile, 0, freq)
        self.rf.dac_tiles[0].SetupFIFO(True); self.rf.adc_tiles[2].SetupFIFO(True)
        if "txg_0" in self.ol.ip_dict:                   # Claude 2026-11-18: rfp1 bit, TX digital gain (Q3.13, 0x2000 = 1.0)
            TXG = 0xB0017000                             # read only now: its AXI-Lite runs on dac_clk (running after tile init)
            if self.r(TXG) == 0x54584731:
                g = float(os.environ.get("HELIX_TXG_GAIN") or 1.0)
                self.w(TXG + 4, max(1, min(0xFFFF, int(round(g * 8192))))); self.w(TXG + 0x18, 1)
                gq = self.r(TXG + 4) / 8192.0
                log("TXG gain %.4f (%+.2f dB)" % (gq, 20 * np.log10(gq)))
            else:
                log("TXG ID mismatch 0x%08x, gain left at reset value" % self.r(TXG))
        elif os.environ.get("HELIX_TXG_GAIN"):          # Claude 2026-11-21 (4-1b): bits without txg_0 (sic9xc): RFDC DAC QMC gain instead
            g = max(0.0, min(1.999, float(os.environ.get("HELIX_TXG_GAIN"))))   # QGMAC1: x1.413 = +3.0 dB at the own ADC, ref peak -8 dBFS
            q = dict(dac.QMCSettings); q.update(EnableGain=1, GainCorrectionFactor=g, EventSource=xrfdc.EVNT_SRC_IMMEDIATE)
            dac.QMCSettings = q; gq = float(dict(dac.QMCSettings)["GainCorrectionFactor"])
            log("DAC QMC gain %.4f (%+.2f dB)" % (gq, 20 * np.log10(max(gq, 1e-6))))
        log("DAC B mixer", dict(dac.MixerSettings), "| ADC B mixer", dict(adc.MixerSettings), "| ADC DSA", dict(adc.DSA))
        for g in self.gpio:
            g.write(0)
        for base, n in ((TX_XBAR, 6), (RX_XBAR, 10)):    # tx/rx_xbar_init: disable all MI ports
            self.set_switch(base, [None] * n)
        self.w(MODE_GPIO + 4, 0); self.w(MODE_GPIO + 0xC, 0xFFFFFFFF)
        self.w(MODE_GPIO, 0x4); time.sleep(0.001); self.w(MODE_GPIO, 0x0)   # production mode, clear status
        log("router status 0x%08x" % self.r(MODE_GPIO + 8))
        log("HELIX_NLSG_CONTROL_READY")

    # ---- commands --------------------------------------------------------
    def cmd_initplatform(self, a):
        self.gpio[LBM_START].write(0)
        self.gpio[HARD_RESET_TX].write(1); self.gpio[HARD_RESET_RX].write(1); time.sleep(1e-5)
        self.gpio[HARD_RESET_TX].write(0); self.gpio[HARD_RESET_RX].write(0)
        self.reply(struct.unpack("<I", b"1.0\0")[0])

    def cmd_setncofreq(self, a):
        typ, tile, blk, freq = a[0], a[1], a[2], a[3]
        self.set_mixer(typ, tile, blk, freq)

    def cmd_setnyquistzone(self, a):
        self.block(a[0], a[1], a[2])[1].NyquistZone = a[3]

    def cmd_setqmcsettings(self, a):
        t, b = self.block(a[0], a[1], a[2])
        q = dict(b.QMCSettings)
        q.update(EventSource=self.xrfdc.EVNT_SRC_TILE, GainCorrectionFactor=a[4], OffsetCorrectionFactor=-5,
                 EnableGain=a[3], EnablePhase=0)
        b.QMCSettings = q; b.UpdateEvent(self.xrfdc.EVENT_QMC)

    def cmd_writereg(self, a):
        self.w(a[0], a[1])

    def cmd_readreg(self, a):
        self.reply(self.r(a[0]))

    def cmd_setfreezecal(self, a):
        for tile in self.rf.adc_tiles:
            for b in tile.blocks:
                try:
                    b.CalFreeze = {"CalFrozen": 0, "DisableFreezePin": 0, "FreezeCalibration": a[0]}
                except Exception as e:                   # disabled blocks raise; the original ignores per-block state
                    if self.verbose: log("CalFreeze skipped:", e)

    def cmd_triggertx(self, a):
        # 2026-11-15: a[1] = sequence number of the burst.  The host retries a trigger whose ACK it did not get; executing the repeat
        # would start a second transfer that never gets data (the transmitter then waits forever), so a repeat is only re-ACKed.
        if len(a) > 1:
            if a[1] == self.tx_seq:
                self.tx_dups += 1; self.reply(UDP_CMD_ACK); return
            self.tx_seq = a[1]
        # 2026-11-15 (sic6, stream_manager 1.2): reg0 bit2 = the TX packet fragmentation is still sending or has a trigger pending.
        # Hold the next trigger (and its ACK, so the host also holds the data) until it is idle; without this a sender that has
        # fallen behind by more than one burst loses a trigger, its data stays in the TX FIFO and the back-pressure blocks control.
        # On older bits the bit reads 0 and nothing waits.  HELIX_TX_WAIT_S (default 0.5) = longest wait.
        if self.tx_wait > 0:
            t0 = time.monotonic(); r = self.reg.read(SM - REG_BASE)
            if r & 4:
                self.tx_busy_n += 1
                while r & 4 and time.monotonic() - t0 < self.tx_wait:
                    r = self.reg.read(SM - REG_BASE)
                dt = time.monotonic() - t0; self.tx_busy_max = max(self.tx_busy_max, dt)
                if r & 4: self.tx_busy_to += 1; log("TX still busy after %.3f s, triggering anyway" % dt)
        self.reply(UDP_CMD_ACK)
        self.w(SM, 0); time.sleep(1e-6); self.w(SM + 0x18, a[0] // 8); self.w(SM, 1 << 30)

    def cmd_triggerrx(self, a):
        ce, en, cfo, npk = a[1] & 1, a[2] & 1, a[3] & 1, a[4]
        msg = (1 | ce << 5 | en << 6 | cfo << 8 | npk << 12) if (ce or en or cfo) else 0
        self.w(PKTZ, msg); self.w(SM, 0); time.sleep(1e-6); self.w(SM + 0xC, a[0] // 8)
        self.reply(UDP_CMD_ACK); self.w(SM, 1 << 31)

    def cmd_loadssb(self, a):
        n = a[0]
        if n % 16 or n > FIFO_SIZE:
            self.reply(UDP_CMD_FAILED); raise ValueError(f"loadSSB bad size {n}")
        self.reply(UDP_CMD_ACK); time.sleep(0.001)
        data = b""
        while len(data) < n:
            p = self.recv_packet(timeout=2.0)
            if p is None:
                self.reply(UDP_CMD_FAILED); raise RuntimeError(f"loadSSB got {len(data)} of {n} bytes")
            data += p
        buf = self.allocate(shape=(n,), dtype=np.uint8)
        buf[:] = np.frombuffer(data[:n], dtype=np.uint8); buf.flush()
        g = self.gpio
        g[LBM_START].write(0); g[LBM_LOOPBACK].write(0); self.pulse(LBM_RST); g[LBM_LOAD_DATA].write(1)
        self.tdma.sendchannel.transfer(buf)
        t0 = time.monotonic()
        while not self.tdma.sendchannel.idle:
            if time.monotonic() - t0 > 1.0:
                self.reply(UDP_CMD_FAILED); raise RuntimeError("SSB DMA timeout, SR=0x%08x" % self.tdma.mmio.read(4))
        time.sleep(0.001)
        g[LBM_LOAD_DATA].write(0); g[LBM_LOOPBACK].write(1); g[LBM_START].write(1)
        buf.freebuffer()

    def tx_kick(self, why):
        """2026-11-15 TX watchdog, step 1.  Data and control share the FPGA network input, so data the TX packet fragmentation does not
        take (it waits for a trigger in WAIT_TRIGGER) blocks every later control packet, also the host's trigger.  The host
        (fdx_bidi_claude) cannot reach this service then, so it touches HELIX_KICK_FILE.  This service then triggers 1-TB transfers itself
        (PS MMIO, not via the network) while blocked data keeps arriving (it goes out on the air; receivers drop it by CRC/sequence), and
        logs the stream_manager, bridge DMA, NetworkLayer and LDPC encoder state before and after.
        Tests 2026-11-15 (300 untriggered data packets injected): the drain empties the 47-63 TBs buffered in front of the stream_manager
        and the encoder sends them, but the NetworkLayer input stays stopped (eth_in/udp_in/app_in frozen, its output still running), so
        the host's trigger still does not arrive; only a bit reload clears that (step 2: fdx exits 3, bidi_run.sh runs recover.sh).
        Pulsing HARD_RESET_TX instead stops the TX chain for good (LDPC packets_done stays 0 even with every setting written again and the
        SSB reloaded), so this does not reset anything."""
        rd = lambda addr: self.reg.read(addr - REG_BASE); NLD, NL, LDPC = 0xB0100000, 0xB0110000, 0xB0011000   # bridge DMA, NetworkLayer, encoder
        state = lambda: "SM0=0x%08x MM2S_SR=0x%08x CUR=%03x TAIL=%03x NL eth_in=%d udp_in=%d app_in=%d app_out=%d ldpc_done=%d" % (
            rd(SM), rd(NLD + 4), rd(NLD + 8) & 0xFFF, rd(NLD + 0x10) & 0xFFF, rd(NL + 1040), rd(NL + 1232), rd(NL + 1304), rd(NL + 1256), rd(LDPC + 0x90))
        st0 = state(); t0 = time.monotonic(); n = 0
        while time.monotonic() - t0 < 1.0:
            if rd(SM) & 4:                                   # wait (50 ms) for the last 1-TB transfer to get its data
                t1 = time.monotonic()
                while rd(SM) & 4 and time.monotonic() - t1 < 0.05:
                    pass
                if rd(SM) & 4:
                    break                                    # nothing more arrives
            self.w(SM, 0); time.sleep(1e-6); self.w(SM + 0x18, self.kick_tb // 8); self.w(SM, 1 << 30); n += 1
        self.kicks += 1
        log("TX_KICK %s | before %s | drained_tb=%d last_busy=%d | after %s | %.3f s"
            % (why, st0, max(n - 1, 0), bool(rd(SM) & 4), state(), time.monotonic() - t0))

    def cmd_changetxsplit(self, a):
        self.set_switch(TX_XBAR, TX_SPLITS[a[0]]); self.pulse(HARD_RESET_TX, 2)

    def cmd_changerxsplit(self, a):
        self.set_switch(RX_XBAR, RX_SPLITS[a[0]]); self.pulse(HARD_RESET_RX, 2)

    def cmd_enablerx(self, a):
        self.gpio[ENABLE_RECV].write(1 if a[0] else 0)
        if not a[0]:
            self.pulse(HARD_RESET_RX)

    def cmd_configudpserver(self, a):
        pass

    def execute(self, line):
        tok = line.replace(",", " ").split()
        tags = [t for t in tok if t.startswith("@")]              # Claude 2026-11-26 ctrlseq: optional reply tag, never a typed argument
        tok = [t for t in tok if not t.startswith("@")]
        try: self.cur_tag = int(tags[-1][1:]) & 0xFFFFFF if tags else None
        except ValueError: self.cur_tag = None
        if not tok:
            return
        name = tok[0].lower()
        if name not in ARGT:
            log("UNDEFINED command:", line[:80]); return
        types, args = ARGT[name], []
        if len(tok) - 1 < len(types):
            log("WRONG ARG COUNT:", line[:80]); return
        for t, s in zip(types, tok[1:]):
            args.append(float(s) if t == "d" else int(s, 0))
        if name == "triggertx" and len(tok) > 2:      # 2026-11-15: optional sequence number (fdx_bidi_claude), see cmd_triggertx
            args.append(int(tok[2], 0))
        if self.verbose or name not in ("writereg", "readreg"):
            log("cmd", name, args)
        try: getattr(self, "cmd_" + name)(args)
        finally: self.cur_tag = None

    def serve(self, seconds):
        stop = []
        for s in (signal.SIGINT, signal.SIGTERM):
            signal.signal(s, lambda *_: stop.append(1))
        t_end = time.monotonic() + seconds if seconds else None
        n = 0
        import os
        tlog = [] if os.environ.get("HELIX_CTRL_TIMING") else None    # (first word, t_received_ns, t_done_ns)
        while not stop and (t_end is None or time.monotonic() < t_end):
            p = self.recv_packet(timeout=0.2, stop=lambda: bool(stop))
            if p is None:
                if self.kick_file and os.path.exists(self.kick_file):   # the host's TX trigger is not getting through, see tx_kick()
                    try:
                        why = open(self.kick_file).read().strip(); os.unlink(self.kick_file)
                        self.tx_kick(why)
                    except Exception as e:
                        log("TX_KICK ERROR:", repr(e))
                continue
            n += 1
            t_rx = time.monotonic_ns()
            try:
                self.execute(p.split(b"\0", 1)[0].decode("ascii", "replace"))
                if tlog is not None: tlog.append((p[:12].split()[0].decode("ascii", "replace"), t_rx, time.monotonic_ns()))
            except Exception as e:
                log("COMMAND ERROR:", repr(e), "| packet:", p[:60])
        if tlog is not None:
            with open(os.environ["HELIX_CTRL_TIMING"], "w") as f:
                f.writelines("%s %d %d\n" % e for e in tlog)
        self.cdma.mmio.write(0x00, 0x4)                  # soft-reset the control DMA: no armed S2MM left pointing at freed memory
        log("CONTROL_STOPPED commands=%d tx_busy_waits=%d tx_busy_max=%.4f s tx_busy_timeouts=%d tx_repeats=%d tx_kicks=%d tagged_replies=%d" % (n, self.tx_busy_n, self.tx_busy_max, self.tx_busy_to, self.tx_dups, self.kicks, getattr(self, "n_tagged", 0)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("bitfile")
    ap.add_argument("--skip-clocks", action="store_true", help="LMK/LMX already programmed")
    ap.add_argument("--skip-init", action="store_true", help="only serve commands (no RFDC/GPIO/switch init)")
    ap.add_argument("--seconds", type=float, default=0)
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args()
    s = Service(a.bitfile, a.verbose)
    if not a.skip_init:
        s.init(a.skip_clocks)
    else:
        import xrfdc; s.xrfdc = xrfdc
    s.serve(a.seconds)


if __name__ == "__main__":
    sys.exit(main())
