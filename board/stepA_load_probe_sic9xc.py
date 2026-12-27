# Loads helix_nlsg_sic9xc.bit (the sic12d bitstream); bidi_run.sh and recover.sh call it for BIT=sic9xc, the default.
# Observer checks only on request, and only once the MTS/ADC clocks run
# (set_clocks.sh): the observer registers sit in the adc_clk domain and an AXI read with that clock stopped hangs the PS.
#   sudo python3 stepA_load_probe_sic9xc.py --load
#   sudo python3 stepA_load_probe_sic9xc.py --obs-check [--obs SEC]     (bit already loaded, clocks running)
import re, subprocess, sys, time
if "--load" in sys.argv:   # loading while another program reads the FPGA hangs the CPU (the board then needs a power cycle)
    busy = [l for l in subprocess.run(["ps", "-eo", "pid=,args="], capture_output=True, text=True).stdout.splitlines()
            if re.search(r"^\s*\d+ \S*(python3?\S* .*(helix_ctrl_service|nl_tap_bridge|obs_reader|sic_guard|sic_api|orchestrate2)\.py|build/fdx_)", l)]
    if busy: sys.exit("STOP (error): not loading, these programs still use the FPGA (README, step 4):\n" + "\n".join(x[:120] for x in busy))
from pynq import MMIO, Overlay
def afi():
    out = {}
    for name, base in (("HP0", 0xFD380000), ("HP1", 0xFD390000)):
        m = MMIO(base, 0x1000); out[name] = (m.read(0x00) & 3, m.read(0x14) & 3)
    return out
print("AFI before (rd,wr; 0=128b 1=64b 2=32b):", afi(), flush=True)
if "--load" in sys.argv:
    ol = Overlay("helix_nlsg_sic9xc.bit"); print("LOADED", flush=True); time.sleep(1)
    print("AFI after:", afi(), flush=True)
    d = MMIO(0xB0100000, 0x1000)
    print("DMA MM2S CR/SR = 0x%08x 0x%08x  S2MM CR/SR = 0x%08x 0x%08x" % (d.read(0), d.read(4), d.read(0x30), d.read(0x34)), flush=True)
    print("ip_dict has:", [k for k in ol.ip_dict if "nl_eth" in k or "networklayer" in k], flush=True)
if "--obs-check" in sys.argv:
    sys.path.insert(0, "obs")
    from obs_reader import ObsHub
    print("PORTS", ObsHub.check_ports(fix=True), flush=True)
    h = ObsHub()
    st = h.status()
    print("OBS", st, "OK" if st["ID"] == "0x4f425331" and st["VERSION"] == "0x1001801" else "BAD", flush=True)
    if "--obs" in sys.argv:
        sec = float(sys.argv[sys.argv.index("--obs") + 1])
        from obs_records import decode, fields, TAPS
        with open("obs_probe.bin", "wb") as fo:
            _, s0, s1 = h.capture(sec, out=fo)
        f = fields(decode(open("obs_probe.bin", "rb").read()))
        print("OBS capture %.1fs: %d records, DROPS %d -> %d" % (sec, len(f["bid"]), s0["DROPS"], s1["DROPS"]), flush=True)
        for bid, (nm, cm, win) in TAPS.items():
            m = f["bid"] == bid
            print("  %-9s n=%6d" % (nm, m.sum()), flush=True)
print("STEP_A_DONE", flush=True)
