#!/usr/bin/env bash
# Claude 2026-11-13: one board of the two-board full-duplex video test.
# usage: bash sic/bidi/bidi_run.sh <run> <node 0|1> <freq_MHz> <camera_s>        then, on BOTH boards: touch sic/bidi/<run>/go
#   1. reload helix_nlsg_$BIT.bit (default sic5) + services, start fdx_bidi_claude (both, filler bursts until the first video byte) reading
#      sic/bidi/<run>/in.fifo and writing the received video to <run>/received.h264; start the live viewer; print ONEWAY_READY.
#   2. when <run>/go appears: orchestrate2.py calibrates the SIC on the filler (CAL s after go) and switches it on 0.1 s later,
#      the camera (1080p30 H.264, -c copy, camera_s seconds) starts CAMDELAY s after go -> source.h264 + in.fifo.
#      fdx_bidi_claude is stopped 15 s after the camera ends.
# 2026-11-13 (evening): the run directory lives in RAM (/dev/shm/bidi/<run>; sic/bidi/<run> is a symlink) and is copied to the SD card by
#   persist.sh PERSIST_DELAY (90) s after the program ends, or at the start of the next run.  SD-card write stalls had blocked the
#   control service (log line per command) and the receive thread (packet log) for 1.6-3.8 s: TX trigger time-outs and receive gaps.
# Environment (defaults = settings validated on 2026-11-13):
#   IFG=250000 tx_ifg | HOLDOFF=58980 slot hold-off in 4.07 ns beats (240 us; the bit's built-in value is 196 us) | REPEAT=6 copies
#   per TB, spread over consecutive bursts | AGC=<off|Vref> receive AGC while the SIC is on (default by board, see below; 800 is the library default) | CAL=0.3 | CAMDELAY=2
#   RXN=1000000 packets per receive trigger (large, so a control-path hiccup does not stop reception)
#   RRITER=0: sicqam5 SD-FEC iteration override (ONEWAY_RR_ITER: [5:0] max iterations, bit 6 stop on no change)
#   TXWAIT=0 us / FLUSH=2 ms / HOLD=60 ms / HOLDP=0 (fdx's own defaults 3000 / 20 / 150): fdx latency knobs (ONEWAY_TXWAIT_US / _FLUSH_MS / _HOLD_MS / _HOLD_FROM_PROGRESS), see rtt/RESULTS
#   NVAR=4 CE scaling_nVar multiplier (2026-11-19, see below; 1 = old behaviour)
#   VIEW=1 browser view http://<board>:18750/ | VIEW_DP=1 also full screen on the board's DisplayPort monitor | MODE=rx|tx (diagnostics)
set -u
N=$1; NODE=$2; F=$3; SEC=$4
# 2026-11-17 16QAM (QM>=4): the receiver's decoding falls behind back-to-back 16QAM slots: after ~40 slots in a row it drops 2 slots and
# corrupts one, then again every 4-16 slots (feat/RESULTS_20261117.md, runs Q24/Q8).  The copies of a TB sit at the same place in
# consecutive bursts, so the same TBs were lost in all copies at every camera IDR (every 4 s; V3/V5: 82-117 TBs lost in 10 min).
# Default for QM>=4: slot interval 300 us (QI3: 1 TB lost in 70 s, 37 at 250 us) and at most 36 slots per burst.
# 16QAM is received best 50 MHz lower than QPSK: at 1650 MHz the Mac-side board lost ~5 % of the 16QAM copies at any gain, at 1600 MHz
# 0.2 % (runs G4a/G4b); QPSK is the other way round (1650: 0.00/0.07 %, 1600: 0.2 % on the PC side).  The callers pass the QPSK frequency
# (1650 / 1649.985); for QM>=4 it is moved down by QAM_SHIFT (50) MHz.  QAM_SHIFT=0 keeps the given frequency.
if [ "${QM:-2}" -ge 4 ]; then F=$(awk "BEGIN{printf \"%.3f\", $F - ${QAM_SHIFT:-50}}"); fi
if [ "${QM:-2}" -ge 4 ]; then IFG=${IFG:-300000}; MAXB=${MAXB:-36}; else IFG=${IFG:-250000}; MAXB=${MAXB:-256}; fi
HOLDOFF=${HOLDOFF:-58980}; REPEAT=${REPEAT:-2};   # 2026-11-19 (siclink, user): default 3 -> 2.  With BIT=sic9sat (PTRS saturating) bad slots are ~1e-6 and REPEAT=3
#   capacity (~6.2 Mbit/s one way) was below the Mac camera (~7.2 Mbit/s): 90 s backlog after 516 s (VD1).  REPEAT=2 = +50 % capacity.
#   History: 2026-11-17 REPEAT=2 lost 2 TBs PC->Mac in 10 min (run F1, before the PTRS wrap fix), REPEAT=3 0 (V4, V6).
 CAL=${CAL:-0.3}; CAMDELAY=${CAMDELAY:-2}
# 2026-11-17 defaults changed after the two-board feature A/B (gh_repro/bidi/feat/RESULTS_20261117.md):
#  - PSS=split is the default (each board transmits its own PSS and only looks for the other one): without it a receiver kept
#    detecting its own transmitter's slots whenever the SIC residual rose and lost TBs in clusters (FA/FB: 40-99 TBs never received in
#    180 s; with split, FC: 3 and 0).  The stall seen with split on 2026-11-15 was the packet_handler dead-lock fixed in sic7.
#  - AGC by board: the AGC IP 1.1 follows the level with a 64-sample window until a slot is detected, which distorts the slot; a
#    constant gain decodes better.  PC-side board (strong input): off (gain 1): 0.9-1.2 % bad instead of 2.6-7.8 % at Vref 1200.
#    Mac-side board (weak input): Vref 8000 = gain pegged at x8: 0.25 % instead of 0.5 %.  AGC=<off|Vref> overrides.
#  - low latency by default: TXWAIT=0 FLUSH=2 (RTT 9.9 -> 3.7 ms) and HOLD=60 ms: the copies of a TB come up to two bursts later
#    (2 x ~22 ms); HOLD=10 released 126 TBs in 180 s that arrived a little later.
#  - 2026-11-17 sic9 (AGC IP 1.2): constant gain x6 on both boards.  REPEAT=1 at 1650 MHz (runs G2, J1650o): Mac->PC 0.00 %, PC->Mac
#    0.06-0.08 % lost; at 1600 MHz the PC side lost 0.20-0.26 % at any gain (G1, H1-H3), 1550/1625/1700 MHz were worse.
#    Use FREQ 1650 (Mac side) / 1649.985 (PC side).
# 2026-11-20 (user decision D6): daily default bit = sic9xc (sic12d: sic11 + SIC measurement unit), so the SIC guard can run
BIT=${BIT:-sic9xc}
# 2026-11-20 (item 2, margin sweeps MB/MI): DAC inverse sinc on by default (+3 dB on the weak Mac->PC direction: errors start 4.5 dB
# later, no lost TB up to 13.5 dB attenuation vs 10.5 dB without; no capacity cost).  INVSINC=0 turns it off.
INVSINC=${INVSINC:-1}
if [ -z "${AGC:-}" ]; then case $BIT in sic9*) AGC=m6 ;; *) if [ "$NODE" = 0 ]; then AGC=off; else AGC=8000; fi ;; esac; fi
TXWAIT=${TXWAIT:-0}; FLUSH=${FLUSH:-2}; HOLD=${HOLD:-60}
W=/home/xilinx/claude_nlsg_20261110; D=$W/sic/bidi/$N; R=/dev/shm/bidi/$N; PY=/usr/local/share/pynq-venv/bin/python3
cd $W || exit 1
# 2026-11-13: with VIEW_DP=1 the control service polls without spinning (CTRL_BUSY, default off then) so the DisplayPort player gets a
# core (this board has only 3 online CPUs); the bridge keeps spinning (BUSY).  Without VIEW_DP both follow BUSY as before.
# 2026-11-15 (evening): measured end to end (DisplayPort screenshots matched to the received frames, run L4): ffplay showed the picture
# 2.6-2.8 s after it arrived: it keeps ~1 s of PTS (= 2 s at -framerate 50) in its packet queue before showing, and decodes only ~24 fps,
# so the lag also grew until dp_feed skipped.  dp_feed only saw its own lag (0.06 s), not the player's queue.  The s6v2 one-way receiver
# (dual_board.sh recvdp) used ffplay -framedrop on a board that only received.  Default now DP_PLAYER=ffmpeg: ffmpeg decodes and draws
# through SDL2 without timing (no queue), DP_MAXLAG 150 KB: measured lag 0-0.9 s (sawtooth: the board decodes slightly under 25 fps and
# dp_feed can only jump to the next SPS/IDR, every 4 s).  DP_PLAYER=ffplay keeps the previous player.
# 2026-11-15: the DisplayPort player runs at normal priority with 3 threads and dp_feed jumps ahead when it falls ~300 KB (~1 s) behind
# (was nice 19, 2 threads, 1 MB).  The camera sends 25 fps but raw H.264 has no timing: ffplay paced at exactly 25 fps can never catch up after
# a hiccup, so the delay only grew (up to ~3 s, then a jump).  It now plays at up to DP_FPS=50 with the video as clock: when behind it
# catches up, when caught up it waits for the next frame.  The X screen is 16 bit: converting to rgb565 (DP_VF) instead of bgra doubles
# what ffplay can show full screen on this board (no GPU): 1080p 10 -> 20 fps measured without radio load; with the radio running it
# still falls behind, so it shows every second frame (12.5 fps, all frames decoded): the screen then stays ~0.03 s behind the received file.
if [ "${VIEW_DP:-0}" = 1 ]; then CB=${CTRL_BUSY-}; else CB=${CTRL_BUSY-${BUSY-1}}; fi
# 2026-11-14: VSIZE=3840x2160 for the camera's 4K H.264 (about 11 Mbit/s; use REPEAT=3).  The board cannot decode 4K in real time,
# so the DisplayPort player then shows only the IDR frames (every 100 frames, about 4 s).
# BIT=sic6 (default): SSB IP 1.3 + stream_manager 1.2, see README.  PSS=split (optional, needs SSB IP 1.3): node 1 transmits PSS1
# and its receiver looks for PSS0, node 0 the reverse.  2026-11-15: with split, 1080p at full load (REPEAT=6) stalled both
# transmitters after 3-4 min (e24, e26); without it (default) 1080p and 4K ran 300 s without a dropped burst (e27, e28).
RXSEL=""; SSBF=""   # 2026-11-17: sic9 = sicqam4 (QPSK QM=2 / 16QAM QM=4) + AGC IP 1.2 (constant gain AGC=m<g>)
   # 2026-11-16: sic7 = sic6 + NetworkLayer packet_handler v2 (TX stall root cause fixed)
# 2026-11-16 QAM: BIT=sicqam (Codex sic6/v122 QAM candidate, sha256 9e98f6b7) with QM=2|4|6|8 (fdx ONEWAY_QM, default 2 = QPSK) and
# CONSEC=1|2|4 (each TB sent N times back to back, soft-combined by the receiver's rate recovery; both boards the same).  The v122
# RX tail needs its demapper/RR profile, so on that bit fdx always programs it (ONEWAY_V122_RX).
case $BIT in sic9*) QM=${QM:-2}; case $QM in 2|4) ;; *) echo "FATAL sic9 carries QPSK (QM=2) and 16QAM (QM=4) only"; exit 2 ;; esac ;; esac
QAMENV="${QM:+ONEWAY_QM=$QM} ${CONSEC:+ONEWAY_CONSEC=$CONSEC}"; case $BIT in sicqam*|sic9*) true ;; *) false ;; esac && QAMENV="$QAMENV ONEWAY_V122_RX=1"
# the QAM candidate's own SSB slot (Codex fixtures/<qm>/ssb.txt, identical for 4/6/8, md5 ed095bc1); differs from the QPSK sic6 one
case $BIT in sicqam*|sic9*) true ;; *) false ;; esac && [ -z "$SSBF" ] && SSBF=${QAM_SSB:-matlab/TX_data/QPSK/N_RE_73_RATE_490/slotFR2_CH1_SSB_TX1_v122.txt}
if [ "${PSS:-split}" = split ]; then if [ "$NODE" = 1 ]; then SSBF=matlab/TX_data/QPSK/N_RE_73_RATE_490/slotFR2_CH1_SSB_TX1_PSS1.txt; RXSEL=0; else RXSEL=1; fi; fi
VSIZE=${VSIZE:-1920x1080}; DP_SKIP=""; case $VSIZE in 3840x2160|2560x1440) DP_SKIP="-skip_frame nokey" ;; esac   # only 4K/1440p: the board cannot decode those in real time
# 2026-11-20: observer readers and the SIC guard map the PL too; a bit reload while they run hangs the CPU -> stop them first
for p in $(pgrep -f 'python3 .*([o]bs_reader|[s]ic_guard)\.py'); do sudo kill -INT $p 2>/dev/null; done; for i in $(seq 1 20); do pgrep -f 'python3 .*([o]bs_reader|[s]ic_guard)\.py' >/dev/null || break; sleep 0.25; done; sudo pkill -KILL -f 'python3 .*([o]bs_reader|[s]ic_guard)\.py'
sudo pkill -KILL -f 'sic/bidi/[s]ic_api.py'; sudo pkill -KILL -f 'sic/bidi/[r]ecover.sh'; sudo pkill -KILL -f 'sic/bidi/[^ ]*/go'; sudo pkill -KILL -f '[f]fmpeg -nostdin'; sudo pkill -KILL -f 'sic/bidi/[v]iew_server.py'; sudo pkill -f '[f]fmpeg .*-f mpjpeg'; sudo pkill -f '[t]ail -c 0 -F .*received.h264'; sudo pkill -f '[f]fplay -hide_banner'; sudo pkill -f '[f]fmpeg .*-f sdl2'
# 2026-11-13: up to 3 attempts.  After another bitstream (Codex R3) had been loaded, the bridge once died right after start-up with
# "DMA error ... status=0x00014019" and the host program reported "Platform is not available"; reloading the bit and restarting worked.
# 2026-11-17 CPU placement: the network bridge (nl_tap_bridge.py, HELIX_BUSY=1) spins on one core and is the only thing that drains the
# FPGA's receive buffer.  When the DisplayPort decoder (3 threads) or other work preempted it, whole received slots were lost in the
# FPGA (run V2: 5 % of the Mac->PC copies, 36 TBs lost in 10 min; same setup without the viewers, E2: 1.1 %, 0 lost).  Everything
# started from here runs on CPUs 0-2 (inherited), the bridge is moved to CPU ${BRIDGE_CPU:-3} with a higher priority.
taskset -pc 0-2 $$ > /dev/null 2>&1
for attempt in 1 2 3; do
for p in $(pgrep -f '[f]dx_bidi_claude|[f]dx_sic_claude|[o]rchestrate'); do sudo kill -INT $p 2>/dev/null; done; sleep 1
for i in $(seq 1 20); do pgrep -f 'build/[f]dx_|[o]rchestrate' >/dev/null || break; sleep 0.25; done; sudo pkill -KILL -f 'build/[f]dx_|[o]rchestrate'   # an fdx still running keeps the UDP port
for p in $(pgrep -f 'python3 .*([h]elix_ctrl_service|[n]l_tap_bridge)'); do sudo kill -TERM $p 2>/dev/null; done
for i in $(seq 1 20); do pgrep -f '[h]elix_ctrl_service|[n]l_tap_bridge' >/dev/null || break; sleep 0.5; done
sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY -B -u stepA_load_probe_$BIT.py --load 2>&1 | grep -E 'LOADED|rror'
sudo env HELIX_CTRL_BUSY=$CB STACK_LOGDIR=/dev/shm HELIX_CTRL_TIMING=/dev/shm/ctrl_t_$N.txt HELIX_DAC_VOP=40500 HELIX_DAC_INVSINC=${INVSINC:-} HELIX_TXG_GAIN=${TXG:-} HELIX_CORE=1 HELIX_BUSY=${BUSY-1} HELIX_BIT=helix_nlsg_$BIT.bit bash -c 'echo x | bash run_stack.sh "$@"' _ $((SEC + 400)) $((SEC + 395)) --skip-clocks 2>&1 | tail -1
for p in $(pgrep -f 'python3 .*[n]l_tap_bridge'); do sudo taskset -apc ${BRIDGE_CPU:-3} $p > /dev/null; sudo renice -n -10 -p $p > /dev/null; done
bash sic/bidi/persist.sh; sudo rm -rf "$D" "$R"; mkdir -p "$R"; chmod 777 "$R"; ln -s "$R" "$D"; mkfifo "$D/in.fifo"; chmod 666 "$D/in.fifo"; : > "$D/received.h264"; (setsid nohup timeout $((SEC + 150)) vmstat -n -t 1 > "$D/vmstat.log" 2>&1 < /dev/null &)   # 2026-11-13 diag: CPU per second
# 2026-11-15: supervisor loop.  fdx exits with code 3 (ONEWAY_DEAD) when its TX trigger is not confirmed DEAD_AT (15) attempts after the
# first try (~12 s), i.e. also after helix_ctrl_service.py's tx_kick did not clear it; recover.sh then reloads the bit and the services and
# arms a new SIC calibration, and the loop starts a new fdx instance (logs fdx_r<k>.log, pkt_r<k>.bin, tx_r<k>.bin), at most RECOVER (3)
# times.  The loop holds in.fifo open, so the camera keeps running; the new instance's TB sequence numbers continue 16384 past the old
# ones so the other board's receiver resynchronises at once.  RECOVER=0: as before (no supervisor restarts).
SAPI=0; [ "${SIC_API:-1}" = 1 ] && SAPI=1
# 2026-11-15: SAVE_VIDEO=0 (long runs): the camera stream (source.h264) is not kept (~1.2 GB per hour at 1080p; the run directory is in
# RAM, /dev/shm holds ~1.9 GB).  received.h264 is always kept: the DisplayPort and Safari views play it.  fdx's time limit follows SEC.
SRC=$D/source.h264; RCV=$D/received.h264; [ "${SAVE_VIDEO:-1}" = 0 ] && SRC=/dev/null; FDXT=$((SEC + 300 > 900 ? SEC + 300 : 900))
# 2026-11-22 (Claude) MHASH=1: camera stream and received stream are hashed on the fly (sic/bidi/streamhash.py, 1-MiB chunk sha1 +
# sha256 -> <run>/mh_src.jsonl, mh_rcv.jsonl) so a 1-hour run can be compared byte for byte without keeping the video.  The camera tee
# writes into src_h.fifo instead of source.h264; fdx writes into rcv_h.fifo and streamhash appends every byte to received.h264 unchanged.
FOUT=$RCV
if [ "${MHASH:-0}" = 1 ]; then mkfifo "$D/src_h.fifo" "$D/rcv_h.fifo"; chmod 666 "$D/src_h.fifo" "$D/rcv_h.fifo"
  (setsid nohup timeout $((SEC + 900)) $PY -u $W/sic/bidi/streamhash.py "$D/src_h.fifo" "$D/mh_src.jsonl" "$D/camera_end" 5 > "$D/mh_src.log" 2>&1 < /dev/null &)
  (setsid nohup timeout $((SEC + 900)) $PY -u $W/sic/bidi/streamhash.py "$D/rcv_h.fifo" "$D/mh_rcv.jsonl" "$D/camera_end" 40 "$RCV" > "$D/mh_rcv.log" 2>&1 < /dev/null &)
  SRC=$D/src_h.fifo; FOUT=$D/rcv_h.fifo; fi
# 2026-11-15 run L4: received.h264 also fills /dev/shm in long runs (the PC-side camera ran ~2.4 GB per hour; at 1.9 GB the services could no
# longer write their logs and a TX recovery failed with BRIDGE_FAILED).  With SAVE_VIDEO=0 it is truncated whenever it exceeds RCV_MAX
# (400 MB): fdx appends (O_APPEND), so the new bytes continue the stream, and the viewers (dp_feed.py, tail -F in view_server.py) follow.
if [ "${SAVE_VIDEO:-1}" = 0 ]; then (setsid nohup timeout $((SEC + 400)) bash -c "while :; do sleep 5; [ \$(stat -c %s '$RCV' 2>/dev/null || echo 0) -gt ${RCV_MAX:-400000000} ] && : > '$RCV' && echo \$(date +%T) truncated >> '$D/rcv_trim.log'; done" > /dev/null 2>&1 < /dev/null &); fi
(cd $W/host && setsid nohup env BIT=$BIT CB=$CB ${INVSINC:+INVSINC=$INVSINC} ${TXG:+TXG=$TXG} ${BUSY+BUSY=$BUSY} SEC=$SEC HOLDOFF=$HOLDOFF CAL=$CAL AGC=$AGC NODE=$NODE SIC_API_ON=$SAPI NVAR=${NVAR:-4} RXSEL=$RXSEL PSS_NODISC=${PSS_NODISC:-0} bash -c "exec 3<>'$D/in.fifo'; k=0; S=; Q0=0
  while :; do [ \$k -gt 0 ] && [ -e '$D/camera_end' ] && break
    env HELIX_NODE=$NODE ONEWAY_MODE=${MODE:-both} ONEWAY_RAW=1 ONEWAY_PREFILL=1 ONEWAY_RXN=${RXN:-1000000} ONEWAY_REPEAT=$REPEAT ONEWAY_PKTLOG=$D/pkt\$S.bin ONEWAY_TXLOG=$D/tx\$S.bin ${INLOG:+ONEWAY_INLOG=$D/in\$S.bin} ONEWAY_DEAD_AT=${DEAD_AT:-15} ONEWAY_SEQ0=\$Q0 $QAMENV ${TXWAIT:+ONEWAY_TXWAIT_US=$TXWAIT} ${FLUSH:+ONEWAY_FLUSH_MS=$FLUSH} ${HOLD:+ONEWAY_HOLD_MS=$HOLD} ${HOLDP:+ONEWAY_HOLD_FROM_PROGRESS=$HOLDP} ${RRITER:+ONEWAY_RR_ITER=$RRITER} ${TXPRE:+ONEWAY_TXPRE=$TXPRE} ${RXSEL:+ONEWAY_PSS_SEL=$((RXSEL | (${PSS_NODISC:-0} << 1)))} ${SSBF:+HELIX_SSB_FILE=$SSBF} HELIX_FREQ_MHZ=$F timeout -s INT $FDXT build/fdx_bidi_claude $IFG 32 ${MAXB:-256} < '$D/in.fifo' >> '$FOUT' 2>> '$D/fdx'\$S'.log'; rc=\$?
    { [ \$rc = 3 ] || grep -qa ONEWAY_DEAD '$D/fdx'\$S'.log'; } && [ \$k -lt ${RECOVER:-3} ] && [ ! -e '$D/camera_end' ] || break
    Q=\$(grep -ao 'tx_seq_next=[0-9]*' '$D/fdx'\$S'.log' | tail -1 | cut -d= -f2); Q0=\$(( (\${Q:-0} + 16384) % 65536 ))   # see ONEWAY_SEQ0
    k=\$((k + 1)); S=_r\$k; bash $W/sic/bidi/recover.sh $N \$k >> '$D/recover.log' 2>&1; done" > /dev/null 2>&1 < /dev/null &)
for i in $(seq 1 40); do grep -qaE 'ONEWAY_READY|FATAL' "$D/fdx.log" 2>/dev/null && break; [ $i -gt 4 ] && ! pgrep -f 'build/[f]dx_bidi_claude' >/dev/null && break; sleep 0.5; done
grep -qa ONEWAY_READY "$D/fdx.log" && break
echo "START_RETRY $attempt: $(grep -a 'DMA error' /dev/shm/bridge_run.log | tail -1) | $(grep -av '^Connected' "$D/fdx.log" | head -2 | tr '\n' ' ')"; cp "$D/fdx.log" "/dev/shm/fdx_failed_${N}_$attempt.log" 2>/dev/null
done
# 2026-11-19 (Claude, siclink): NVAR = multiplier on the CE noise-variance scaling (scaling_nVar, CE R2[31:16] at 0xB0002004),
#   i.e. stronger MMSE regularisation.  Default 4.  Reason: the PTRS output is 4x its input without saturation, so an MMSE output
#   sample > 8191 wrapped around; every host-rejected TB in the observer runs BD1-BD4 had such a sample.  Interleaved test NW1
#   (same session, 60 s segments): bad TB copies x1 ~2 %, x2 0.08 %, x4 0.01 %; x16 is worse (8 %, too much MMSE bias).
#   NVAR=1 keeps the old value.  Written once after READY (bit loaded, fdx configured the receiver); fdx did not rewrite it in 600 s.
NVAR=${NVAR:-4}
if [ "$NVAR" != 1 ]; then sudo $PY -c "import mmap,os; fd=os.open('/dev/mem',os.O_RDWR|os.O_SYNC); m=memoryview(mmap.mmap(fd,0x1000,offset=0xB0002000)).cast('I'); v=m[1]; b=v>>16; n=min(32767,int(round(b*$NVAR))); m[1]=(n<<16)|(v&0xFFFF); print('CE_NVAR x$NVAR',b,'->',m[1]>>16)" 2>&1 | tail -1; fi
# 2026-11-21 (Claude, HANDOFF_20261121 4-5): one-shot RFDC readback (DSA/VOP/inverse sinc/mixers/status + ADC cal coefficients) after every
#   bit load -> $D/rfdc_snap.jsonl (recover.sh appends 'recover<k>').  Read-only, ~3 s.  RFSNAP=0 skips it.
if [ "${RFSNAP:-1}" = 1 ] && [ -e $W/sic/bidi/rfdc_snap.py ]; then sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY $W/sic/bidi/rfdc_snap.py $W/helix_nlsg_$BIT.bit $D/rfdc_snap.jsonl load 2>&1 | tail -1; fi
# 2026-11-20 (Claude, HANDOFF_20261120c 3.1-2) GUARD=1|dry (default 0 = off): fast SIC recovery after converter events, sic9xc only
#   (it needs the SIC measurement unit, observer BID 0x0C).  An observer reader recording only that tap (EN_MASK bit 24, small) writes
#   <run>/xc.bin in RAM, sic/bidi/sic_guard.py follows it (S2 trigger -> coefficients x g, or a rate-limited refit; dry = log only;
#   log <run>/guard.jsonl).  GUARD_OBS=<file>: a test already runs its own full observer reader -> no second reader, follow that file.
#   recover.sh stops both before a bit reload and restarts them afterwards.  GUARD_BG=<dB> (e.g. -28): also refit in the background when
#   the S2 median of the last 3 s stays above it (adaptation study, default off).
case "${GUARD:-1}:$BIT" in 1:sic9xc*|dry:sic9xc*)   # 2026-11-20 D6: GUARD on by default (GUARD=0 turns it off)
  # 2026-11-20: the xc capture lives outside the run directory (persist.sh copies that to the SD card; ~60-100 MB per run filled the Mac side)
  GX=/dev/shm/guard_$N; sudo rm -rf $GX; mkdir -p $GX; chmod 777 $GX; GOBS=${GUARD_OBS:-$GX/xc.bin}
  [ -z "${GUARD_OBS:-}" ] && (cd $W/obs && sudo setsid nohup env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY obs_reader.py --seconds $((SEC + 400)) --win-len 65535 --idle-to 4096 --en-mask 0x1000000 --stop-file $GX/obs_stop --out $GOBS > $D/obs_xc.log 2>&1 < /dev/null &)
  (cd $W/sic/bidi && sudo setsid nohup env BOARD=RFSoC4x2 XILINX_XRT=/usr $PY sic_guard.py --obs $GOBS --log $R/guard.jsonl $([ "${GUARD:-1}" = dry ] && echo --dry) ${GUARD_BG:+--bg-refit-db $GUARD_BG} > $D/guard.out 2>&1 < /dev/null &)
  (setsid nohup bash -c "while [ ! -e '$D/camera_end' ]; do sleep 2; done; sleep 30; touch '$GX/obs_stop'" > /dev/null 2>&1 < /dev/null &)   # not on 'fdx gone': a RECOVER also stops fdx
  # xc-only capture is ~0.3 MB/s (1.1 GB per hour, /dev/shm holds ~1.9 GB): obs_reader writes with 'wb', so truncating it to 0 keeps the
  # writer at its offset (sparse file in RAM, the hole costs nothing) and the guard keeps reading at its own offset.
  [ -z "${GUARD_OBS:-}" ] && (sudo setsid nohup bash -c "while [ ! -e '$GX/obs_stop' ]; do sleep 20; for f in $GX/xc*.bin; do [ \$(du -k \"\$f\" 2>/dev/null | cut -f1) -gt 65536 ] && truncate -s 0 \"\$f\"; done; done" > /dev/null 2>&1 < /dev/null &)
  echo "GUARD ${GUARD:-1} on $GOBS" ;;
1:*|dry:*) echo "GUARD ignored: BIT=$BIT has no SIC measurement unit (needs sic9xc)" ;; esac
if [ -n "$RXSEL" ]; then sudo $PY -c "import mmap,os; fd=os.open('/dev/mem',os.O_RDWR|os.O_SYNC); m=memoryview(mmap.mmap(fd,0x1000,offset=0xB0009000)).cast('I'); m[2]=$RXSEL|(${PSS_NODISC:-0}<<1); print('SSB_R2',hex(m[2]))" 2>&1 | tail -1; fi   # SSB R2: bit0 = detect PSS1, bit1 = no discrimination
if [ "${VIEW:-1}" = 1 ]; then (setsid nohup $PY sic/bidi/view_server.py "$D" 18750 $((SEC + 300)) > "$D/view.log" 2>&1 < /dev/null &); fi
# 2026-11-15: SIC demo API (port 18751, demo page /), started only now that the bit is loaded (see sic_api.py SAFETY).  Both boards: node 1
# (Mac side) in full mode (measurements + page), node 0 (PC side) switch-only (the Mac's page reaches it through an ssh reverse tunnel,
# see README).  SIC_API=0 turns it off.
if [ "${SIC_API:-1}" = 1 ]; then (sudo setsid nohup env HELIX_NODE=$NODE $PY sic/bidi/sic_api.py > /dev/shm/sic_api.log 2>&1 < /dev/null &); fi
if [ "${VIEW_DP:-0}" = 1 ]; then
  AUTH=$(ps -C Xorg -o args= | sed -n 's/.* -auth \([^ ]*\).*/\1/p' | head -1)
  if [ "${DP_PLAYER:-ffmpeg}" = ffplay ]; then
  (sudo setsid nohup bash -c "$PY $W/sic/bidi/dp_feed.py '$D/received.h264' ${DP_MAXLAG:-300000} 2>'$D/dp_feed.log' | env DISPLAY=:0 XAUTHORITY=$AUTH SDL_VIDEODRIVER=x11 SDL_RENDER_DRIVER=software timeout $((SEC + 120)) ffplay -hide_banner -loglevel error -fs -an -window_title 'HELIX received' -fflags nobuffer -flags low_delay -sync video $DP_SKIP -threads ${DP_THREADS:-3} -skip_loop_filter all -probesize 65536 -f h264 -framerate ${DP_FPS:-50} -vf ${DP_VF:-framestep=2,format=rgb565le} -i pipe:0" > "$D/dp.log" 2>&1 < /dev/null &)
  else   # 2026-11-15: ffmpeg -> SDL2, untimed: a frame is shown as soon as it is decoded (no player queue); measured display lag 0-0.9 s
  # 2026-11-17: '-flags low_delay' switched the decoder's frame threading off: one core decoded and converted, 20 fps for a 25 fps camera, so
  # the screen fell ~1 s behind every 4 s and dp_feed jumped to the next IDR (run V1: 135 jumps in 10 min).  Frame threads (2 frames =
  # 80 ms of decoder delay) reach 35 fps on the DisplayPort screen (feat/RESULTS_20261117.md).
  (sudo setsid nohup bash -c "$PY $W/sic/bidi/dp_feed.py '$D/received.h264' ${DP_MAXLAG:-150000} 2>'$D/dp_feed.log' | env DISPLAY=:0 XAUTHORITY=$AUTH SDL_VIDEODRIVER=x11 SDL_RENDER_DRIVER=software timeout $((SEC + 120)) ffmpeg -hide_banner -loglevel error -nostdin -fflags nobuffer -probesize 65536 -analyzeduration 0 -f h264 -framerate 25 $DP_SKIP -threads ${DP_THREADS:-3} -thread_type frame -skip_loop_filter all -i pipe:0 -vf ${DP_VF:-framestep=2,format=rgb565le} -vsync 0 -f sdl2 -window_fullscreen 1 'HELIX received'" > "$D/dp.log" 2>&1 < /dev/null &)
  fi
fi
(sudo setsid nohup bash -c "while [ ! -e '$D/go' ]; do sleep 0.02; done; date +%s.%N > '$D/go_at'
  env HOLDOFF=$HOLDOFF $PY sic/bidi/orchestrate2.py '$D' '$D/fdx.log' $CAL $(awk "BEGIN{print $CAL+0.1}"):1:$AGC $((SEC + 25)) > '$D/orch.log' 2>&1 &
  sleep $CAMDELAY; bash $W/sic/bidi/camgate.sh '$D' ${CAMMIN:-7}   # 2026-11-22 (Claude): wait for this SIC + the other board's (CAMMIN=0: old behaviour)
  # 2026-11-16 SRCCMD=tun (tun_bridge.py) | gen:<len>:<n>:<gap_ms>|echo: RTT probe (sic/bidi/rtt_probe.py) instead of the camera
  if [ '${SRCCMD:-}' = tun ]; then $PY -u $W/sic/bidi/tun_bridge.py '$D' $SEC $NODE > '$D/in.fifo' 2> '$D/src.log';   # IP over the link (hxtun0, 10.77.0.<node+1>)
  elif [ -n '${SRCCMD:-}' ]; then $PY -u $W/sic/bidi/rtt_probe.py '${SRCCMD:-}' '$D' $SEC > '$D/in.fifo' 2> '$D/src.log'; else
  ffmpeg -nostdin -hide_banner -loglevel error -f v4l2 -input_format h264 -video_size $VSIZE -framerate 30 -i /dev/video0 -c copy -t $SEC -f h264 pipe:1 2>'$D/camera.log' | tee '$SRC' > '$D/in.fifo'; fi
  date +%s.%N > '$D/camera_end'; echo CAMERA_END; sleep 15; pkill -INT -f 'build/[f]dx_bidi_claude'
  for i in \$(seq 1 60); do pgrep -f 'build/[f]dx_bidi_claude' >/dev/null || break; sleep 1; done; sleep ${PERSIST_DELAY:-90}; echo PERSIST_START; bash $W/sic/bidi/persist.sh $N; echo WAITER_DONE" > /dev/shm/waiter_$N.log 2>&1 < /dev/null &)
grep -aE 'READY|FATAL' "$D/fdx.log" | cut -c1-70; date +%T.%N | cut -c1-12
