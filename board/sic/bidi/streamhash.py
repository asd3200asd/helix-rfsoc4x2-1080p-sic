#!/usr/bin/env python3
"""Claude 2026-11-22 (bidi_run.sh MHASH=1): hash a media stream on the fly instead of keeping the file (1-hour runs do not fit /dev/shm).
  streamhash.py <fifo> <out.jsonl> <end_flag_file> <idle_s> [append_file]
Reads <fifo> (opened O_RDWR, so successive writers - fdx restarts after a RECOVER - never give EOF), writes one line per 1-MiB chunk
{"i", "h" = sha1[:12], "t"} and at the end {"final", "bytes", "sha256", "partial"}.  With [append_file] every byte is also appended to it
unchanged (received.h264: the viewers and the 400-MB trim keep working).  Ends when <end_flag_file> exists and no byte came for <idle_s>
seconds, or on SIGINT/SIGTERM."""
import os, sys, time, select, hashlib, json, signal
fifo, out, endf, idle = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4]); app = sys.argv[5] if len(sys.argv) > 5 else None
# 2026-11-22 19:40: LV21 (1 h) had 5 TBs lost with ~9 % more CPU than LH1 -> run below fdx and read in 1-MiB blocks.
try: os.nice(10)
except OSError: pass
stop = [False]
for s in (signal.SIGINT, signal.SIGTERM): signal.signal(s, lambda *a: stop.__setitem__(0, True))
fd = os.open(fifo, os.O_RDWR); af = os.open(app, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o644) if app else None
o = open(out, 'w'); H = hashlib.sha256(); cur = hashlib.sha1(); cn = 0; k = 0; tot = 0; CH = 1 << 20; t_last = time.time(); werr = 0
print('STREAMHASH start', fifo, flush=True)
while True:
    try: r, _, _ = select.select([fd], [], [], 0.5)
    except InterruptedError: r = []
    if r:
        b = os.read(fd, 1 << 20)
        if not b: continue
        if af is not None:
            v = memoryview(b)
            while len(v):
                try: v = v[os.write(af, v):]
                except OSError as e:
                    werr += 1
                    if werr == 1: print('STREAMHASH append error', e, flush=True)
                    break
        tot += len(b); H.update(b); t_last = time.time(); v = memoryview(b)
        while len(v):
            take = min(CH - cn, len(v)); cur.update(v[:take]); cn += take; v = v[take:]
            if cn == CH: o.write(json.dumps(dict(i=k, h=cur.hexdigest()[:12], t=round(time.time(), 3))) + '\n'); o.flush(); k += 1; cur = hashlib.sha1(); cn = 0
        continue
    if stop[0] or (os.path.exists(endf) and time.time() - t_last > idle): break
o.write(json.dumps(dict(final=1, bytes=tot, chunks=k, sha256=H.hexdigest(), partial=cur.hexdigest()[:12] if cn else None, partial_bytes=cn, append_errors=werr)) + '\n'); o.close()
print('STREAMHASH end bytes', tot, 'chunks', k, 'sha256', H.hexdigest()[:16], 'append_errors', werr, flush=True)
