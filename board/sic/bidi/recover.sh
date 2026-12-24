#!/usr/bin/env bash
# Claude 2026-11-15: automatic recovery of one board during a bidi_run.sh run, called by the fdx supervisor loop in bidi_run.sh when
# fdx_bidi_claude exits with code 3 (ONEWAY_DEAD: its TX trigger was not confirmed even after helix_ctrl_service.py's tx_kick).
# The FPGA network input is then stuck (seen 2026-11-15: NetworkLayer input counters frozen while its output still runs) and only a
# bit reload clears it.  This script reloads the bit and the services and starts a new SIC calibration (orchestrate2.py) that waits
# for the next fdx instance; the supervisor loop then starts that instance.  The camera keeps writing into in.fifo meanwhile (the loop
# holds the FIFO open), so the other board only sees a gap of about 20-30 s.
# usage: recover.sh <run> <k>   environment from bidi_run.sh: BIT CB BUSY SEC HOLDOFF CAL AGC NODE SIC_API_ON NVAR RXSEL PSS_NODISC
# SAFETY: reading a PL register while the bit is (re)loading hangs the CPU, so every process that maps the PL is stopped first.
set -u
N=$1; K=$2
W=/home/xilinx/claude_nlsg_20261110; D=$W/sic/bidi/$N; PY=/usr/local/share/pynq-venv/bin/python3
cd $W || exit 1
echo "$(date +%T.%N | cut -c1-12) RECOVER $K start"
# 2026-11-21 (Claude, HANDOFF_20261121 4-2 diagnostics): flag file /tmp/recover_soft_<run> -> no bit reload, no service restart: return
# at once so the supervisor loop only starts a new fdx instance (fdx_r$K.log).  Separates "program restart" from "bit reload".
if [ -e "/tmp/recover_soft_$N" ]; then echo "$(date +%T.%N | cut -c1-12) RECOVER $K SOFT (flag /tmp/recover_soft_$N): fdx restart only"; exit 0; fi
# Patterns anchored on the python process: the camera waiter's bash command line also contains "sic/bidi/orchestrate2.py" (test k7).
PLP="^$PY sic/bidi/([o]rchestrate2|[s]ic_api)\.py"
sudo pkill -KILL -f "$PLP"   # both map the PL (and the old schedule would switch the SIC off later)
# 2026-11-20 (Claude, HANDOFF_20261120c 3.1-1): the observer / RF-event readers map the PL too.  Save their command lines, stop them
# before the reload, restart them once the new fdx is READY (output file gets the suffix _r$K so the old capture is kept).
OBSP='python3 .*([o]bs_reader|[e]1_events|[t]smap|[r]fdc_obs|[s]ic_guard)\.py'
: > "$D/recover${K}_readers.txt"
# only the python process itself (its sudo / env / taskset parents match the pattern too); one line per reader: <cwd> <command line>
for p in $(pgrep -f "$OBSP"); do case $(cat /proc/$p/comm 2>/dev/null) in python3*) [ -n "$(sudo readlink /proc/$p/cwd)" ] || continue; echo "$(sudo readlink /proc/$p/cwd) $(sudo tr '\0' ' ' < /proc/$p/cmdline)" >> "$D/recover${K}_readers.txt" ;; esac; done
for p in $(pgrep -f "$OBSP"); do sudo kill -INT $p 2>/dev/null; done
for i in $(seq 1 20); do pgrep -f "$OBSP" >/dev/null || break; sleep 0.25; done; sudo pkill -KILL -f "$OBSP"
echo "$(date +%T.%N | cut -c1-12) RECOVER $K stopped $(grep -c . "$D/recover${K}_readers.txt") PL reader(s)"
cp /dev/shm/ctrl_run.log "$D/ctrl_run_before_recover$K.log" 2>/dev/null; cp /dev/shm/bridge_run.log "$D/bridge_run_before_recover$K.log" 2>/dev/null
for p in $(pgrep -f 'python3 .*([h]elix_ctrl_service|[n]l_tap_bridge)'); do sudo kill -TERM $p 2>/dev/null; done
for i in $(seq 1 20); do pgrep -f '[h]elix_ctrl_service|[n]l_tap_bridge' >/dev/null || pgrep -f "$PLP" >/dev/null || break; sleep 0.5; done
sudo pkill -KILL -f '[h]elix_ctrl_service|[n]l_tap_bridge'
sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY -B -u stepA_load_probe_$BIT.py --load 2>&1 | grep -E 'LOADED|rror'
sudo env HELIX_CTRL_BUSY=$CB STACK_LOGDIR=/dev/shm HELIX_CTRL_TIMING=/dev/shm/ctrl_t_${N}_r$K.txt HELIX_DAC_VOP=40500 HELIX_DAC_INVSINC=${INVSINC:-} HELIX_TXG_GAIN=${TXG:-} HELIX_CORE=1 HELIX_BUSY=${BUSY-1} HELIX_BIT=helix_nlsg_$BIT.bit bash -c 'echo x | bash run_stack.sh "$@"' _ $((SEC + 400)) $((SEC + 395)) --skip-clocks 2>&1 | tail -1
# 2026-11-20: bridge CPU placement as in bidi_run.sh (it is the only thing that drains the FPGA receive buffer)
for p in $(pgrep -f 'python3 .*[n]l_tap_bridge'); do sudo taskset -apc ${BRIDGE_CPU:-3} $p > /dev/null; sudo renice -n -10 -p $p > /dev/null; done
# New SIC calibration for the next fdx instance (it logs to fdx_r$K.log), switched on CAL+0.1 s after it is ready, kept until the
# original end of the run (go + SEC + 25 s).
END=$(awk -v g="$(cat "$D/go_at" 2>/dev/null || date +%s.%N)" -v n="$(date +%s.%N)" -v s=$SEC 'BEGIN{e=g+s+25-n; if (e<5) e=5; printf "%.1f", e}')
mkdir -p "$D/recover$K"; chmod 777 "$D/recover$K"
(sudo setsid nohup env HOLDOFF=$HOLDOFF $PY sic/bidi/orchestrate2.py "$D/recover$K" "$D/fdx_r$K.log" $CAL $(awk "BEGIN{print $CAL+0.1}"):1:$AGC $END > "$D/recover$K/orch.log" 2>&1 < /dev/null &)
if [ "${SIC_API_ON:-0}" = 1 ]; then (sudo setsid nohup env HELIX_NODE=$NODE $PY sic/bidi/sic_api.py > /dev/shm/sic_api.log 2>&1 < /dev/null &); fi
# 2026-11-20: after the new fdx is READY (it configures the receiver): NVAR (CE scaling_nVar x NVAR, as bidi_run.sh does once after READY;
# the reload reset it to 126), then restart the saved PL readers.
(sudo setsid nohup bash -c "for i in \$(seq 1 240); do grep -qa ONEWAY_READY '$D/fdx_r$K.log' 2>/dev/null && break; sleep 0.25; done
  if [ '${NVAR:-4}' != 1 ]; then $PY -c \"import mmap,os; fd=os.open('/dev/mem',os.O_RDWR|os.O_SYNC); m=memoryview(mmap.mmap(fd,0x1000,offset=0xB0002000)).cast('I'); v=m[1]; b=v>>16; n=min(32767,int(round(b*${NVAR:-4}))); m[1]=(n<<16)|(v&0xFFFF); print('CE_NVAR x${NVAR:-4}',b,'->',m[1]>>16)\"; fi
  # 2026-11-21 (Claude, HANDOFF_20261121 4-2): the reload also resets SSB R2 (RX PSS select).  bidi_run.sh writes it once after READY
  # (PSS=split: node 0 looks for PSS1, node 1 for PSS0); without it the reloaded board looked for its OWN PSS (self-reception, ~500 bad
  # copies/s) and the link never came back after a one-sided RECOVER (kRC2 RS1, RC_RC*).
  if [ -n '${RXSEL:-}' ]; then $PY -c \"import mmap,os; fd=os.open('/dev/mem',os.O_RDWR|os.O_SYNC); m=memoryview(mmap.mmap(fd,0x1000,offset=0xB0009000)).cast('I'); m[2]=${RXSEL:-0}|(${PSS_NODISC:-0}<<1); print('SSB_R2',hex(m[2]))\"; fi
  [ '${RFSNAP:-1}' = 1 ] && [ -e $W/sic/bidi/rfdc_snap.py ] && env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY $W/sic/bidi/rfdc_snap.py $W/helix_nlsg_$BIT.bit '$D/rfdc_snap.jsonl' recover$K   # 2026-11-21 (4-5)
  sleep 5   # 2026-11-20 RCC1: readers started within 0.5 s of READY (then the new receiver never delivered a packet); tests start them ~5 s after READY
  while read -r L; do [ -n \"\$L\" ] || continue; L=\$(echo \"\$L\" | sed -E 's/(--out [^ ]*)\\.bin/\\1_r$K.bin/; s/(--log [^ ]*)\\.jsonl/\\1_r$K.jsonl/; s/(--obs [^ ]*)\\.bin/\\1_r$K.bin/'); C=\${L%% *}; L=\${L#* }; (cd \"\$C\" && setsid nohup env BOARD=RFSoC4x2 XILINX_XRT=/usr \$L > /tmp/recover_reader_${N}_r$K.log 2>&1 < /dev/null &); echo \"restarted in \$C: \$L\"; done < '$D/recover${K}_readers.txt'
  date +%T.%N | cut -c1-12" > "$D/recover${K}_post.log" 2>&1 < /dev/null &)
echo "$(date +%T.%N | cut -c1-12) RECOVER $K stack restarted, SIC calibration armed until +${END} s"
