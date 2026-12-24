#!/usr/bin/env python3
"""Claude 2026-11-19 (siclink): live per-stage observer dashboard (read-only: never touches the PL).
  <pynq python> obs_live.py --cap <obs capture being written by obs_reader> [--pkt <fdx pkt.bin>] [--port 18760] [--secs 900]
  <pynq python> obs_live.py --cap obs.bin --pkt pkt.bin --dry 5      (offline test: print 5 one-second JSON samples)
Tails the capture file (32-byte records, written by obs_reader's writer thread) and fdx's packet log once per second and
serves http://<board>:<port>/ (page) and /data.json (last 180 s).  Per second:
  B00 ADC-in / B01 after-SIC power (median dB), SIC = 90th percentile of B00-B01 over the windows (local TX present),
  B02 after AGC, B05 slots/s (sync), B10 peak max and share of slots with peak > 8191 (old PTRS wrap threshold),
  B12 clips, B15 TB records/s, observer drops, host packets/s and bad % without the filler bursts (node 1, seq 0)."""
import argparse, json, os, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import numpy as np

REC = 32
PKT = np.dtype([('t', '<u8'), ('ok', 'u1'), ('z', 'u1'), ('sq', '<u2'), ('c', '<u4')])
HIST = []                  # list of dicts, newest last
LOCK = threading.Lock()


class Tail:
    def __init__(self, path, rec):
        self.path, self.rec, self.off = path, rec, 0
    def read(self, limit=64 << 20):
        try:
            sz = os.path.getsize(self.path)
        except OSError:
            return b''
        n = (sz - self.off) // self.rec * self.rec
        if n <= 0:
            return b''
        n = min(n, limit // self.rec * self.rec)
        with open(self.path, 'rb') as f:
            f.seek(self.off); b = f.read(n)
        self.off += len(b) // self.rec * self.rec
        return b[:len(b) // self.rec * self.rec]


def db(x):
    return float(np.median(10 * np.log10(np.maximum(x.astype(np.float64), 1.0)))) if len(x) else None


def stats(buf, pk, t):
    d = {'t': round(t, 1)}
    if buf:
        a = np.frombuffer(buf, dtype='<u4').reshape(-1, 8)
        bid = a[:, 0] & 0xFF
        a = a[bid != 0xFF]; bid = bid[bid != 0xFF]
        g = lambda b: a[bid == b]
        b00, b01, b02 = g(0x00), g(0x04), g(0x08)
        d['B00'] = db(b00[:, 6]); d['B01'] = db(b01[:, 6]); d['B02'] = db(b02[:, 6])
        n = min(len(b00), len(b01))
        if n:
            c = 10 * np.log10(np.maximum(b00[:n, 6].astype(float), 1)) - 10 * np.log10(np.maximum(b01[:n, 6].astype(float), 1))
            d['SIC'] = round(float(np.percentile(c, 90)), 2)
        d['B00pk'] = int((b00[:, 7] >> 16).max()) if len(b00) else None
        d['B00clip'] = int((b00[:, 7] & 0xFFFF).sum()) if len(b00) else None
        d['B05'] = int(len(g(0x14)))
        b10 = np.concatenate([g(0x28), g(0x29)])
        if len(b10):
            p10 = b10[:, 7] >> 16
            d['B10pk'] = int(p10.max()); d['B10wrap'] = round(100.0 * float((p10 > 8191).mean()), 1); d['B10'] = db(b10[:, 6])
        b12 = np.concatenate([g(0x30), g(0x31)])
        d['B12clip'] = int((b12[:, 7] & 0xFFFF).sum()) if len(b12) else 0
        d['B15'] = int(len(g(0x3C)))
        d['drops'] = int((a[:, 5] >> 16).sum())
        for k in ('B00', 'B01', 'B02', 'B10'):
            if d.get(k) is not None: d[k] = round(d[k], 2)
    if pk:
        p = np.frombuffer(pk, dtype=PKT)
        fill = (p['z'] == 1) & (p['sq'] == 0) & (p['ok'] == 0)
        q = p[~fill]
        d['pkts'] = int(len(q)); d['fill'] = int(fill.sum())
        d['bad'] = round(100.0 * float((q['ok'] == 0).mean()), 3) if len(q) else None
    return d


PAGE = r'''<!DOCTYPE html><html><head><meta charset="utf-8"><title>HELIX observer live</title>
<style>body{font:13px system-ui,sans-serif;margin:12px;background:#fafafa;color:#222}h1{font-size:16px;margin:0 0 8px}
.g{display:grid;grid-template-columns:repeat(auto-fill,minmax(330px,1fr));gap:10px}.c{background:#fff;border:1px solid #ddd;border-radius:6px;padding:8px}
.c b{display:block;margin-bottom:4px}.v{font-size:20px;font-weight:600}.bad{color:#c62828}.ok{color:#2e7d32}canvas{width:100%;height:90px}
#st{margin-bottom:8px}</style></head><body><h1>HELIX RFSoC4x2 — per-stage passive observer (PC-side board, live)</h1><div id="st">…</div><div class="g" id="g"></div>
<script>
const P=[['bad','host bad % (no filler)',v=>v>0.1],['pkts','host packets / s'],['B05','B05 sync slots / s'],['B15','B15 TB records / s'],
['B00','B00 ADC-in power dB'],['SIC','SIC: B00-B01 p90 dB'],['B01','B01 after-SIC power dB'],['B02','B02 after-AGC power dB'],
['B00clip','B00 ADC clips',v=>v>0],['B10pk','B10 MMSE peak (sat. 32767)'],['B10wrap','B10 slots with peak>8191 %'],['B12clip','B12 PTRS full-scale samples (sic9sat: saturated, not wrapped)'],['drops','observer drops',v=>v>0]];
const g=document.getElementById('g');P.forEach(([k,t])=>{g.insertAdjacentHTML('beforeend',`<div class="c"><b>${t}</b><span class="v" id="v_${k}">–</span><canvas id="c_${k}" width="600" height="160"></canvas></div>`)});
function draw(cv,xs){const c=cv.getContext('2d');c.clearRect(0,0,cv.width,cv.height);const v=xs.filter(x=>x!=null);if(!v.length)return;
let lo=Math.min(...v),hi=Math.max(...v);if(hi==lo){hi+=1;lo-=1}c.strokeStyle='#1565c0';c.lineWidth=2;c.beginPath();let s=0;
xs.forEach((x,i)=>{if(x==null){s=0;return}const X=i/(xs.length-1||1)*cv.width,Y=cv.height-6-(x-lo)/(hi-lo)*(cv.height-12);s?c.lineTo(X,Y):c.moveTo(X,Y);s=1});c.stroke();
c.fillStyle='#666';c.font='20px sans-serif';c.fillText(hi.toFixed(2),4,20);c.fillText(lo.toFixed(2),4,cv.height-6)}
async function tick(){try{const r=await fetch('data.json',{cache:'no-store'});const d=await r.json();const h=d.hist;
document.getElementById('st').textContent=`capture ${d.cap} · ${h.length} s of history · updated ${new Date().toLocaleTimeString()}`;
P.forEach(([k,t,badf])=>{const xs=h.map(o=>o[k]===undefined?null:o[k]);const last=xs.filter(x=>x!=null).slice(-1)[0];const e=document.getElementById('v_'+k);
e.textContent=last==null?'–':last;e.className='v'+(badf?(last!=null&&badf(last)?' bad':' ok'):'');draw(document.getElementById('c_'+k),xs)})}catch(e){document.getElementById('st').textContent='no data: '+e}}
setInterval(tick,1000);tick();</script></body></html>'''


class H(BaseHTTPRequestHandler):
    cap = ''
    def log_message(self, *a): pass
    def do_GET(self):
        if self.path.startswith('/data.json'):
            with LOCK: body = json.dumps({'cap': H.cap, 'hist': HIST[-180:]}).encode()
            ct = 'application/json'
        else:
            body = PAGE.encode(); ct = 'text/html; charset=utf-8'
        self.send_response(200); self.send_header('Content-Type', ct); self.send_header('Content-Length', str(len(body)))
        self.send_header('Access-Control-Allow-Origin', '*'); self.end_headers(); self.wfile.write(body)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cap', required=True); ap.add_argument('--pkt'); ap.add_argument('--port', type=int, default=18760)
    ap.add_argument('--secs', type=float, default=900); ap.add_argument('--dry', type=int, default=0)
    ap.add_argument('--chunk', type=int, default=0, help='--dry: records per simulated second (0 = whole file once)')
    a = ap.parse_args()
    tc, tp = Tail(a.cap, REC), (Tail(a.pkt, PKT.itemsize) if a.pkt else None)
    if a.dry:
        for i in range(a.dry):
            lim = a.chunk * REC if a.chunk else (64 << 20)
            print(json.dumps(stats(tc.read(lim), tp.read(lim // REC * 16) if tp else b'', float(i))))
        return
    H.cap = os.path.basename(a.cap)
    srv = ThreadingHTTPServer(('0.0.0.0', a.port), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    t0 = time.monotonic(); t_end = t0 + a.secs
    while time.monotonic() < t_end:
        time.sleep(1.0)
        d = stats(tc.read(), tp.read() if tp else b'', time.monotonic() - t0)
        with LOCK:
            HIST.append(d)
            del HIST[:-600]
    srv.shutdown()


if __name__ == '__main__':
    main()
