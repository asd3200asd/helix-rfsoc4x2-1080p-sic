#!/usr/bin/env python3
"""Claude 2026-11-21 (HANDOFF_20261121 4-5): one-shot RFDC readback after a bit load, for the 'analog coupling differs per load' study.
  sudo <pynq python> rfdc_snap.py <bit> <out.jsonl> <tag>
Appends one JSON line: time, tag (e.g. 'load' / 'recover1'), rfknob Rf.snapshot() (DSA, VOP, inverse sinc, dither, mixers, NCO, block
status, PLL lock, cal mode / freeze) and the ADC background-calibration coefficients (OCB1, OCB2, GCB, TSCB) of the HELIX ADC block.
Read-only (Overlay(download=False)); takes ~3 s.  Started by bidi_run.sh / recover.sh only after the new fdx is READY (bit loaded)."""
import json, os, sys, time
# sic/bidi (this script's folder) holds modules that shadow what rfknob_sweep/pynq import (Rf() then failed with ENOENT on argv[2]):
# drop the script folder from the import path.
_here = os.path.dirname(os.path.abspath(__file__)); sys.path = [q for q in sys.path if os.path.abspath(q or '.') != _here]
W = '/home/xilinx/claude_nlsg_20261110'; sys.path.insert(0, W); sys.path.insert(0, os.path.join(W, 'rfknob'))
bit, out, tag = sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else ''
o = dict(t=round(time.time(), 3), tag=tag, bit=os.path.basename(bit))
try:
    from rfknob_sweep import Rf
    rf = Rf(bit); o['rfdc'] = rf.snapshot(); o['calcoef'] = rf.calcoef()
except Exception as e:
    o['error'] = str(e)[:200]
with open(out, 'a') as f: f.write(json.dumps(o) + '\n')
print('RFDC_SNAP', tag, 'dsa', (o.get('rfdc') or {}).get('adc.DSA'), 'GCB', (o.get('calcoef') or {}).get('GCB'), flush=True)
