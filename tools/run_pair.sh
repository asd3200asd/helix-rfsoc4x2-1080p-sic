#!/usr/bin/env bash
# Two-board full-duplex video with SIC, both directions at the same time, run from a control PC that can ssh to both boards.
# usage: B0='ssh xilinx@<board0>' B1='ssh xilinx@<board1>' bash tools/run_pair.sh <run> [camera_s=60]
#   B0/B1: a command that runs "bash -s" input on that board (any ssh hops/keys you need, e.g.
#          B1='ssh user@<hostA> ssh -i ~/.ssh/key xilinx@<board1>').  Board 0 = node 0 (PC side), board 1 = node 1 (Mac side).
#   F0/F1: carrier in MHz of board 0 / board 1.  The defaults 1649.985 / 1650 fit the two boards this was tested with; other boards need
#          their own F0 (see README).
#   <run>: a new name every time; the script stops if either board already has a run with that name.
#   The tested settings are the defaults of bidi_run.sh; IFG, HOLDOFF, REPEAT, AGC, RXN, BUSY, BIT, SIC_API, VSIZE, GUARD, NVAR, SAVE_VIDEO, QM, MHASH, RECOVER, ONEWAY_STUCK_N, TXG set here are passed on; VIEW_DP=1 goes to board 0 (PC side) only.
#   While it runs, each board serves its received video at http://<board>:18750/ (see README: open it through an ssh tunnel).
# If a board does not print ONEWAY_READY, the logs are shown, both boards are stopped and the script ends with exit code 1.
# Afterwards each board's sic/bidi/<run>/ has source.h264 (its camera), received.h264 (the other board's camera),
# remote_source.h264 (copy of the other board's camera) and holes.py prints what was lost.
set -u
RUN=${1:?run name}; SEC=${2:-60}; : "${B0:?set B0}" "${B1:?set B1}"
F0=${F0:-1649.985}; F1=${F1:-1650}; READY_S=240   # READY_S: longest wait for both boards (bidi_run.sh itself retries a failed start)
die() { echo "STOP: $*" >&2; exit 1; }
[[ $RUN =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] || die "run name '$RUN': use only letters, digits, . _ -"
[[ $SEC =~ ^[1-9][0-9]*$ ]] || die "camera seconds '$SEC' is not a whole number"
for v in F0 F1; do [[ ${!v} =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "$v='${!v}' is not a frequency in MHz"; done
W=/home/xilinx/claude_nlsg_20261110; D=$W/sic/bidi/$RUN
ENV=""; for v in IFG HOLDOFF REPEAT AGC RXN BUSY BIT SIC_API VSIZE GUARD NVAR SAVE_VIDEO QM MHASH RECOVER ONEWAY_STUCK_N TXG; do [ -n "${!v+x}" ] && ENV="$ENV $v=${!v}"; done
on() { local b=$1; shift; if [ "$b" = 0 ]; then $B0 bash -s <<< "$*"; else $B1 bash -s <<< "$*"; fi; }
for n in 0 1; do
  case $(on $n "if [ ! -d $W/sic/bidi ]; then echo NOT_INSTALLED; elif [ -e $D ] || [ -L $D ] || [ -e /dev/shm/bidi/$RUN ]; then echo NAME_USED; else echo NAME_FREE; fi") in
    *NAME_FREE*) ;;
    *NAME_USED*) die "board $n already has a run named '$RUN'; choose another name (nothing was started)" ;;
    *NOT_INSTALLED*) die "board $n has no $W/sic/bidi; install it first, see README (nothing was started)" ;;
    *) die "no answer from board $n; check B$n (nothing was started)" ;;
  esac; done
for n in 0 1; do f=$F0; [ $n = 1 ] && f=$F1
  E="$ENV"; [ $n = 0 ] && [ -n "${VIEW_DP+x}" ] && E="$E VIEW_DP=$VIEW_DP"   # DisplayPort playback on the PC-side board (node 0) only
  on $n "cd $W && bash set_clocks.sh >/dev/null; (setsid nohup bash -c 'env $E CAMDELAY=2 bash sic/bidi/bidi_run.sh $RUN $n $f $SEC; echo BIDI_RUN_EXIT \$?' > /tmp/bidi_$RUN.log 2>&1 < /dev/null &)" ; done
T0=$SECONDS; BAD=""
for n in 0 1; do left=$((READY_S - SECONDS + T0)); [ $left -lt 5 ] && left=5
  # BIDI_RUN_EXIT without ONEWAY_READY = bidi_run.sh gave up; its own messages about a failed attempt are not final (it retries)
  R=$(on $n "e=\$((SECONDS + $left)); while [ \$SECONDS -lt \$e ]; do grep -qa ONEWAY_READY $D/fdx.log 2>/dev/null && break; grep -qa BIDI_RUN_EXIT /tmp/bidi_$RUN.log 2>/dev/null && break; sleep 0.5; done; grep -a ONEWAY_READY $D/fdx.log 2>/dev/null | head -1 | cut -c1-70")
  case $R in *ONEWAY_READY*) echo "board $n: $R" ;; *) BAD="$BAD $n" ;; esac; done
if [ -n "$BAD" ]; then
  for n in $BAD; do echo "== board $n: no ONEWAY_READY.  Its logs:" >&2
    on $n "for l in /tmp/bidi_$RUN.log $D/fdx.log /dev/shm/bridge_run.log /dev/shm/ctrl_run.log; do [ -s \$l ] && { echo \"-- \$l\"; tail -15 \$l | cut -c1-300; }; done" >&2; done
  # stop both boards, or the one that is ready would keep sending filler
  for n in 0 1; do on $n "pkill -KILL -f 'sic/bidi/[b]idi_run.sh $RUN '; [ -d $D/ ] && touch $D/camera_end; sudo -n pkill -KILL -f 'sic/bidi/$RUN/[g]o'; pkill -INT -f 'build/[f]dx_bidi_claude'
    for i in \$(seq 1 20); do pgrep -f 'build/[f]dx_bidi_claude' >/dev/null || break; sleep 0.5; done; sudo -n pkill -KILL -f 'build/[f]dx_bidi_claude'; true" >&2 & done; wait
  die "board$BAD did not get ready; both boards were told to stop.  Fix the cause and start again with a new run name"
fi
for n in 0 1; do on $n "touch $D/go" & done; wait; echo "GO $(date +%T)"
sleep $((SEC + 20))
for n in 0 1; do on $n "while pgrep -f 'build/[f]dx_bidi_claude' >/dev/null; do sleep 1; done; grep -a ONEWAY_RESULT $D/fdx.log | cut -c1-260"; done
put() { local b=$1 dst=$2 src=$3; { echo "cat > $dst; exit"; cat "$src"; } | if [ "$b" = 0 ]; then $B0 bash -s; else $B1 bash -s; fi; }
T=$(mktemp -d)
for n in 0 1; do on $n "[ ! -e $D/source.h264 ] || cat $D/source.h264" > "$T/s$n.h264"; done   # no such file with SAVE_VIDEO=0: holes.py then says so
put 1 $D/remote_source.h264 "$T/s0.h264"; put 0 $D/remote_source.h264 "$T/s1.h264"; rm -rf "$T"
for n in 0 1; do echo "== board $n receives board $((1 - n))"; on $n "cd $W/sic/bidi && python3 holes.py $RUN"; done
