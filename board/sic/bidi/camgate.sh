#!/usr/bin/env bash
# Claude 2026-11-22: start the camera only when (a) this board's SIC is on (orchestrate2 events.json) and (b) at least MIN s after go, so the
# other board's SIC is on too (its calibration can take ~5 s: CAL_MAX_S 2.5 + the fit in progress).  Run LV1: the PC's SIC came on 5 s after
# the Mac's video started -> 34 Mac->PC TBs lost in the first second of video (incl. its IDR).   usage: camgate.sh <run dir> <min s>
D=$1; MIN=${2:-7}
for i in $(seq 1 400); do grep -q '"sic": 1' "$D/events.json" 2>/dev/null && break; sleep 0.05; done
G=$(cat "$D/go_at" 2>/dev/null || date +%s.%N)
while awk -v g="$G" -v m="$MIN" -v n="$(date +%s.%N)" 'BEGIN{exit !(n < g + m)}'; do sleep 0.05; done
echo "CAMGATE sic_wait_steps=$i t=$(date +%s.%N) go=$G" >> "$D/camgate.log"
