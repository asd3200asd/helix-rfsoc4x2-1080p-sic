// Claude 2026-11-13 fdx_bidi: fdx_sic_claude for TWO full-duplex boards (both transmit and receive on the same frequency).
// HELIX_NODE=0|1 (required): every transmitted TB carries the node id in bit 15 of its length field; the receiver drops TBs
// carrying its own id (rx_self) so its own transmission can never be mistaken for the remote stream (both start at seq 0).
// Copies per TB adapt to the input rate (ONEWAY_REPEAT is the maximum, minimum 2).
// The receiver re-arms a partly received batch after ONEWAY_REARM_S (0.5 s) without packets (lost datagrams would otherwise stall it).
// Everything else (pacing, triggers, reorder) is unchanged from fdx_sic_claude.
// Claude 2026-11-12 fdx_sic: oneway2 with (1) ONEWAY_PKTLOG records also carrying the TB CRC (16 bytes: u64 t_ns, u8 good, u8 0, u16 seq, u32 crc)
// so packets can be attributed to the local or the remote stream offline, (2) the confirmed-trigger TX path in every mode.
// Used for the SIC remote-preservation test: ONEWAY_MODE=both on the full-duplex board while another board transmits.
// 2026-11-12: rx-only watchdog (ONEWAY_RX_WD_S seconds, default 0 = off; only safe while the transmitter is silent) re-initialises the receiver when packets stop; len==0 packets are ignored.
// Claude 2026-11-11 oneway2: same as oneway_split6_claude, but the receiver REORDERS: a TB whose first copy was bad is taken from
// its repeat (which arrives up to one burst later) instead of being dropped as a "duplicate".  A hole is declared only after
// ONEWAY_REORDER (default max_burst) newer TBs or 150 ms without progress.  TX side is unchanged (either binary can transmit).
// Claude 2026-11-11: ONE-WAY link for two boards (one transmits, one receives, no feedback channel), TX/RX split 6,
// helix_nlsg_s6v2.bit, N_RE=73 QPSK r=490/1024.  Same TB format as stream_relay_split6_claude (u16 len|u16 seq|u32 crc|payload).
// usage: ONEWAY_MODE=tx|rx|both [ONEWAY_REPEAT=2] [HELIX_FREQ_MHZ=1720] oneway_split6_claude [tx_ifg=180000] [unused] [max_burst=256] [record]
//   tx   : stdin -> air.  No acknowledgements exist, so every TB is sent ONEWAY_REPEAT times (the copies are half a burst apart)
//          and the feed is paced by the clock (one TB per tx_ifg) instead of by received packets.
//   rx   : air -> stdout.  Arms the receiver for ONEWAY_RXN (4096) packets at a time, keeps CRC-good TBs, drops duplicates,
//          and after a hole resumes at the next H.264 SPS (ONEWAY_RAW=1: write everything that is good, for file tests).
//   both : tx and rx threads on ONE board without any coupling between them - the single-board rehearsal of the two-board setup.
// Notes: the RX Stream Manager stays in SEND until its packet count is reached, so the receiver must always be restarted with
// the same ONEWAY_RXN (a new trigger then simply continues the old count) - or reload the bit.  rx mode ends on SIGINT/SIGTERM
// or after ONEWAY_RX_IDLE_S seconds without packets (0 = never).  Two boards have independent oscillators: carrier/sample
// offset between boards has NOT been tested yet (single board only).
// 2026-11-21 (Claude, 4-2): ONEWAY_REINIT_LIGHT=4/5 call the RX half / TX half of radio_control::configure_radio, which are private;
// access does not change the mangled names, so they are opened up here only (std headers first, so they are not affected).
#include <iostream>
#include <vector>
#include <string>
#include <memory>
#include <map>
#include <thread>
#include <mutex>
#include <atomic>
#include <functional>
#include <deque>
#include <algorithm>
#include <condition_variable>
#include <fstream>
#include <sstream>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#define private public
#include "../include/helix.h"
#undef private
#include "../include/defines.h"
#include "helpers.h"
#include "helix_split6.h"
#include <iostream>
#include <vector>
#include <algorithm>
#include <deque>
#include <functional>
#include <csignal>
#include <map>
#include <thread>
#include <atomic>
#include <mutex>
#include <condition_variable>
#include <cstring>
#include <ctime>
#include <unistd.h>
const char* fpga_ip = "192.168.10.2";
static uint64_t now() { timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + t.tv_nsec; }
static uint32_t crc_tab[256];
static void crc_init() { for (uint32_t i = 0; i < 256; i++) { uint32_t c = i; for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1; crc_tab[i] = c; } }
static uint32_t crc32(const uint8_t* p, size_t n) { uint32_t c = 0xFFFFFFFFu; while (n--) c = crc_tab[(c ^ *p++) & 0xFF] ^ (c >> 8); return ~c; }
// 2026-11-13 (TB format v2): the CRC also covers the 4 header bytes (length | node, sequence number), CRC field t[4..8) excluded.
// Run e4: one copy decoded with a single flipped bit in the sequence field (19489 -> 19553) passed the payload-only CRC and
// replaced TB 19553.  Both boards must run the same version.
static uint32_t crc32_tb(const uint8_t* t, size_t n) { uint32_t c = 0xFFFFFFFFu; for (int i = 0; i < 4; i++) c = crc_tab[(c ^ t[i]) & 0xFF] ^ (c >> 8);
    const uint8_t* p = t + 8; while (n--) c = crc_tab[(c ^ *p++) & 0xFF] ^ (c >> 8); return ~c; }
static bool trig(helix::helix& r, const char* name, std::vector<std::string> args) { helix::cmd_struct c; c.cmd = name; c.cmdArgs = args; return r.cmd->sendCmd(c, true) == UDP_CMD_ACK; }
// 2026-11-16 QAM: ONEWAY_QM=2|4|6|8 selects the PHY profile (QPSK r=490/1024 as before, or the v122 16/64/256QAM r=320/1024 profiles of
// the sic6/v122 QAM bit, values from Codex qam122_probe/qam_arq).  TB, TX and RX sizes follow the profile; RX code blocks are unsegmented
// generically (C blocks of rx_bytes/C bytes, each carrying (TBB+3)/C data bytes).  ONEWAY_CONSEC=N (1|2|4): the transmitter sends every
// TB N times back to back and the receiver's rate recovery soft-combines N copies (RR profile id + 0/3/6) - both boards must use the same N.
struct PhyProfile { unsigned qm, rr_id, tbs, rx_bytes, blocks; double rate; };
static const PhyProfile kProfiles[] = {{2, 4, 10760, 1408, 2, 490.0/1024}, {4, 19, 14344, 1936, 2, 320.0/1024}, {6, 20, 21504, 2904, 3, 320.0/1024}, {8, 21, 28680, 3872, 4, 320.0/1024}};
static const PhyProfile* g_prof = &kProfiles[0];
static size_t TBB = 1345, TXB = 1352, RXB = 1408, PAY = 1337, CBB = 704, CBD = 674;
static const size_t HDR = 8, IN_MAX = 16u << 20, OUT_MAX = 6u << 20;
static void unsegment(const uint8_t* rx, uint8_t* tb) { size_t o = 0; for (unsigned i = 0; i < g_prof->blocks && o < TBB; i++) { size_t n = std::min(CBD, TBB - o); memcpy(tb + o, rx + i * CBB, n); o += n; } }
static std::mutex in_m; static std::vector<uint8_t> in_buf; static std::atomic<bool> in_eof{false};
// 2026-11-22 (Claude) ONEWAY_INLOG=<file>: 24-byte record per TB packed (u64 t_in_ns = when its first byte was read from stdin,
// u64 t_pack_ns = when it was packed into a TB, u32 seq, u32 len).  Same clock as ONEWAY_TXLOG -> camera-write->air delay.  Off by default.
static FILE* g_inlog = nullptr; static std::deque<std::pair<uint64_t, uint64_t>> in_tm; static uint64_t in_cum = 0, out_cum = 0;
static std::mutex out_m; static std::condition_variable out_cv; static std::deque<std::vector<uint8_t>> out_q; static size_t out_bytes = 0; static bool out_done = false;
static std::atomic<uint64_t> out_drops{0};
static std::atomic<bool> g_stop{false};
// 2026-11-22 (Claude) full-duplex SIGINT: the RX loop only looked at g_stop when no packet came and the TX loop only when no input was
// left, so while the other board kept sending and the camera kept writing, SIGINT/SIGTERM did nothing.  The handler now notes the time;
// ONEWAY_STOP_GRACE_S (3) s later both loops end anyway.  ONEWAY_DEAD sets g_stop without the handler and is not affected.
static std::atomic<uint64_t> g_stop_ns{0}; static uint64_t g_stop_grace_ns = 3000000000ull;
static bool stop_forced() { const uint64_t t = g_stop_ns.load(); return t && now() - t > g_stop_grace_ns; }
static std::atomic<bool> g_dead{false};
static std::atomic<bool> g_txpause{false}; static std::atomic<int> g_txbusy{0};   // 2026-11-17: RX re-init in full duplex pauses the transmitter between bursts   // 2026-11-15: TX path dead (trigger never confirmed after the kick): exit 3 so bidi_run.sh reloads the bit
static std::mutex cmd_m;
int main(int argc, char** argv){
    const char* nodes = getenv("HELIX_NODE"); if (!nodes || (strcmp(nodes, "0") && strcmp(nodes, "1"))) { std::cerr << "FATAL HELIX_NODE must be 0 or 1\n"; return 2; }
    const unsigned node = nodes[0] - '0';
    { const unsigned qm = getenv("ONEWAY_QM") ? atoi(getenv("ONEWAY_QM")) : 2; g_prof = nullptr;
      for (auto& p : kProfiles) if (p.qm == qm) g_prof = &p;
      if (!g_prof) { std::cerr << "FATAL ONEWAY_QM must be 2, 4, 6 or 8\n"; return 2; }
      TBB = g_prof->tbs / 8; TXB = (TBB + 7) & ~size_t(7); RXB = g_prof->rx_bytes; PAY = TBB - HDR; CBB = RXB / g_prof->blocks; CBD = (TBB + 3) / g_prof->blocks; }
    const unsigned consec = getenv("ONEWAY_CONSEC") ? atoi(getenv("ONEWAY_CONSEC")) : 1;
    if (consec != 1 && consec != 2 && consec != 4) { std::cerr << "FATAL ONEWAY_CONSEC must be 1, 2 or 4\n"; return 2; }
    const bool qam_bit = g_prof->qm != 2 || consec != 1 || getenv("ONEWAY_V122_RX");   // the v122 RX tail (QAM bit) needs its demapper/RR profile
    if (qam_bit) setenv("HELIX_V122_RX", "1", 1);   // libHELIX configure_radio: skip the legacy demapper/LDPC-decoder registers
    const std::string mode = getenv("ONEWAY_MODE") ? getenv("ONEWAY_MODE") : "both"; const bool do_tx = mode != "rx", do_rx = mode != "tx";
    if (getenv("ONEWAY_STOP_GRACE_S")) g_stop_grace_ns = (uint64_t)(atof(getenv("ONEWAY_STOP_GRACE_S")) * 1e9);
    signal(SIGINT, [](int){ if (!g_stop_ns) g_stop_ns = now(); g_stop = true; }); signal(SIGTERM, [](int){ if (!g_stop_ns) g_stop_ns = now(); g_stop = true; });
    const uint32_t ifg = argc > 1 ? std::stoul(argv[1]) : 180000; const size_t window = argc > 2 ? std::stoul(argv[2]) : 32;
    const size_t MAXB = argc > 3 ? std::stoul(argv[3]) : 256; FILE* rec = argc > 4 ? fopen(argv[4], "wb") : nullptr;
    const int outfd = dup(1); dup2(2, 1);                     // library prints go to stderr; stdout carries only the stream
    crc_init();
    auto radio = helix::helix(fpga_ip);
    std::vector<uint8_t> pkt(TXB, 0);
    // Full (re)initialisation.  Also used as the recovery path after a control time-out or an incomplete burst: RX is
    // switched off, late datagrams are drained, and the whole radio/encoder configuration is written again.
    bool skip_tx_trig = false;   // 2026-11-21 (Claude, 4-2): ONEWAY_REINIT_NOTX re-init without the TX trigger / warm-up slot
    auto setup = [&](bool first) -> bool {
        if (!first) { radio.control->enable_rx_radio(false); usleep(300000);
            std::vector<uint8_t> d(RXB); for (int i = 0; i < 2000 && radio.udp->data_socket.recv(d.data(), RXB) > 0; i++) {} }
        helix::stream_str sc{}; sc.udp_rx_mss = RXB; sc.udp_rx_ifg = 128; sc.radio_tx_mss = TXB; sc.radio_tx_ifg = ifg;
        radio.control->set_streaming_param(sc);
        radio.control->configure_radio(SPLIT_6, SPLIT_6, BW_MODE_HIGH, 73, g_prof->qm, g_prof->rate, 0);
        auto rp = radio.control->get_radio_config();
        if (rp->tbs != g_prof->tbs || radio.control->get_num_of_rx_bytes(SPLIT_6) != RXB) { std::cerr << "FATAL profile mismatch: library tbs=" << rp->tbs << " rx_bytes=" << radio.control->get_num_of_rx_bytes(SPLIT_6) << " expected " << g_prof->tbs << "/" << RXB << std::endl; return false; }
        // 2026-11-12: the original HELIX two-node examples (throughput_experiment_tx/rx) load the SSB on the transmitter only.
        // 2026-11-21 (Claude, HANDOFF_20261121 4-2, kRI5 RNMAC1/RNPC1): after a receiver re-init the OTHER board detected none of this
        // board's slots any more (TX samples still on the DAC).  ONEWAY_REINIT_NOSSB=1: the SSB is loaded only at the first setup.  Tested
        // (RSMAC1/RSPC1): did NOT help, so the default stays as before (reload at every setup).
        if ((first || !getenv("ONEWAY_REINIT_NOSSB")) && (do_tx || !getenv("ONEWAY_NO_SSB"))) radio.control->load_SSB(load_waveform_from_file(getenv("HELIX_SSB_FILE") ? getenv("HELIX_SSB_FILE") : "matlab/TX_data/QPSK/N_RE_73_RATE_490/slotFR2_CH1_SSB_TX1.txt"));   /* HELIX_SSB_FILE: e.g. an SSB without PSS so this board's receiver does not synchronise to its own transmitter */
        { const float fmhz = getenv("HELIX_FREQ_MHZ") ? atof(getenv("HELIX_FREQ_MHZ")) : 400;   // centre frequency (antenna: 1740/1840)
          const float ftx = getenv("HELIX_TX_FREQ_MHZ") ? atof(getenv("HELIX_TX_FREQ_MHZ")) : fmhz;   /* diagnostic: move the local TX out of band */
          // 2026-11-20 (Claude, RECOVER test RCD1): set_freq_band resets the ADC NCO, which re-draws the self-interference phase (T5a);
          // the SIC keeps its coefficients, so after a receiver re-init it was 161 deg (PC) / 57 deg (Mac) off: S2 +5.9 / -0.4 dB, every
          // packet bad.  A re-init (first = false) keeps the frequency, so the RFDC is left alone; ONEWAY_REINIT_RFDC=1: old behaviour.
          if (first || getenv("ONEWAY_REINIT_RFDC")) radio.control->set_freq_band({{ftx,RFDC_DAC_TYPE,0,0,true},{-fmhz,RFDC_ADC_TYPE,2,0,true}}); }
        if (!split6::enable(radio, rp->tbs, rp->num_sch * g_prof->qm, g_prof->qm, getenv("ONEWAY_FLUSH") ? atoi(getenv("ONEWAY_FLUSH")) : (qam_bit ? 0 : 3))) return false;   // the QAM bit runs flush 0 (Codex qam_arq)
        if (qam_bit && do_rx) {                    // v122 RX tail: demapper Qm (0xB0004000+0x10) and rate-recovery profile (0xB000D000+0x10), RR on (0x81)
            const uint32_t dm = 0xB0004000, rr = 0xB000D000, id = g_prof->rr_id + (consec == 4 ? 6 : consec == 2 ? 3 : 0);
            radio.cmd->writeReg(rr, 0); usleep(1000);
            // 2026-11-16 ONEWAY_RR_ITER (sicqam5, rate recovery 1.3): profile register bits [15:8] = iter_cfg ([5:0] SD-FEC max iterations,
            // 0 = profile value 10; bit 6 = early termination on no change).  RR 1.2 (sicqam4) keeps only bits [4:0].
            const uint32_t rr_iter = getenv("ONEWAY_RR_ITER") ? (uint32_t)strtoul(getenv("ONEWAY_RR_ITER"), nullptr, 0) & 0xFF : 0;
            radio.cmd->writeReg(dm + 0x10, g_prof->qm); radio.cmd->writeReg(rr + 0x10, id | (rr_iter << 8));
            if ((radio.cmd->readReg(dm + 0x10) & 15) != g_prof->qm || (radio.cmd->readReg(rr + 0x10) & 31) != id) { std::cerr << "FATAL RX profile readback failed (is the QAM bit loaded?)" << std::endl; return false; }
            radio.cmd->writeReg(rr, 0x81); }
        // 2026-11-17 ONEWAY_PSS_SEL: SSB R2 (bit0 = look for PSS1, bit1 = no discrimination), so the PSS selection also holds after a
        // receiver re-init and after a bit reload (RECOVER): before, only bidi_run.sh wrote it once at start-up, and after a reload the
        // receiver locked to its own transmitter (run S4: rx_self 1105 in 5 s).
        if (getenv("ONEWAY_PSS_SEL")) radio.cmd->writeReg(0xB0009008, (uint32_t)atoi(getenv("ONEWAY_PSS_SEL")));
        usleep(10000); memset(pkt.data(), 0, TXB);
        if (do_tx && !skip_tx_trig) { if (!trig(radio, "triggerTX ", {std::to_string(TXB)})) return false;
            radio.udp->data_socket.send(pkt.data(), TXB); usleep(20000); }   // warm-up slot
        if (do_rx) radio.control->enable_rx_radio(true);
        return true; };
    if (!setup(true)) return 2;
    std::cerr << "ONEWAY_READY mode=" << mode << " qm=" << g_prof->qm << " tb_bytes=" << TBB << " rx_bytes=" << RXB << " consec=" << consec << "  ifg=" << ifg << " window=" << window << " max_burst=" << MAXB << std::endl;
    if (getenv("ONEWAY_INLOG")) g_inlog = fopen(getenv("ONEWAY_INLOG"), "wb");
    std::thread reader([&] { std::vector<uint8_t> b(65536);
        for (;;) { ssize_t n = read(0, b.data(), b.size()); if (n <= 0) break;
            for (;;) { { std::lock_guard<std::mutex> l(in_m); if (in_buf.size() < IN_MAX) { in_buf.insert(in_buf.end(), b.begin(), b.begin() + n); if (g_inlog) { in_cum += n; in_tm.emplace_back(in_cum, now()); } break; } } usleep(1000); } }
        in_eof = true; });
    std::thread writer([&] { for (;;) { std::vector<uint8_t> v; { std::unique_lock<std::mutex> l(out_m); out_cv.wait(l, [] { return !out_q.empty() || out_done; });
                if (out_q.empty()) break; v = std::move(out_q.front()); out_q.pop_front(); out_bytes -= v.size(); }
            size_t o = 0; while (o < v.size()) { ssize_t n = write(outfd, v.data() + o, v.size() - o); if (n <= 0) return; o += n; } } });
    bool dropping = false; std::vector<uint8_t> carry;
    auto emit = [&](const uint8_t* p, size_t n) {
        if (rec) fwrite(p, 1, n, rec);
        std::unique_lock<std::mutex> l(out_m);
        if (!dropping && out_bytes > OUT_MAX) { out_q.clear(); out_bytes = 0; dropping = true; carry.clear(); out_drops++; }
        if (dropping) { size_t c0 = carry.size(); carry.insert(carry.end(), p, p + n); size_t at = (size_t)-1;
            for (size_t i = 0; i + 4 < carry.size(); i++) if (!carry[i] && !carry[i+1] && !carry[i+2] && carry[i+3] == 1 && (carry[i+4] & 0x1F) == 7) { at = i; break; }
            (void)c0; if (at == (size_t)-1) { if (carry.size() > 4) carry.erase(carry.begin(), carry.end() - 4); return; }
            std::vector<uint8_t> v(carry.begin() + at, carry.end()); carry.clear(); dropping = false; out_bytes += v.size(); out_q.push_back(std::move(v)); }
        else { out_q.emplace_back(p, p + n); out_bytes += n; }
        l.unlock(); out_cv.notify_one(); };
    const size_t R = getenv("ONEWAY_REPEAT") ? std::stoul(getenv("ONEWAY_REPEAT")) : 2, RXN = getenv("ONEWAY_RXN") ? std::stoul(getenv("ONEWAY_RXN")) : 4096;
    const bool raw = getenv("ONEWAY_RAW") != nullptr; const double idle_s = getenv("ONEWAY_RX_IDLE_S") ? atof(getenv("ONEWAY_RX_IDLE_S")) : 0;
    const uint64_t period = (uint64_t)ifg + 3000;                 // ns per TB on air (measured: tx_ifg + ~2 us)
    auto ctrig = [&](const char* n, std::vector<std::string> a) { std::lock_guard<std::mutex> l(cmd_m); return trig(radio, n, a); };
    std::atomic<uint64_t> tx_trig_to{0}, tx_dropped_bursts{0}, tx_unique{0}, tx_sent{0}, tx_bursts{0}, rx_pk{0}, rx_good{0}, rx_bad{0}, rx_dup{0}, rx_holes{0}, rx_bytes{0}, rx_self{0}, rx_rearm{0}, rx_reinit{0}, tx_fill{0}, tx_kicks{0}; std::atomic<uint64_t> r_sum{0}, r_n{0}; std::atomic<bool> tx_done{!do_tx};
    std::vector<uint8_t> dummy(TXB, 0); dummy[0] = 0xFF; dummy[1] = 0xFF;
    auto paced = [&](size_t B, const std::function<const uint8_t*(size_t)>& get) {     // one TX burst, clock-paced
        if (g_dead) return;
        while (g_txpause && !g_stop) usleep(500);
        struct Busy { Busy() { g_txbusy = 1; } ~Busy() { g_txbusy = 0; } } busy_guard;
        static const int test_n = getenv("ONEWAY_TEST_TRIGFAIL") ? atoi(getenv("ONEWAY_TEST_TRIGFAIL")) : 0; static int tcount = 0;   // test hook: pretend every Nth trigger timed out
        // 2026-11-13 ONEWAY_TXLOG=<file>: 24-byte record per burst (u64 t_before_trigger_ns, u64 t_confirmed_ns, u32 B, u32 flag 0 ok / 1 retried / 2 dropped)
        static FILE* txlog = getenv("ONEWAY_TXLOG") ? fopen(getenv("ONEWAY_TXLOG"), "wb") : nullptr;
        struct { uint64_t tq, ta; uint32_t b, f; } __attribute__((packed)) te{now(), 0, (uint32_t)B, 0};
        auto txl = [&] { if (txlog) { te.ta = now(); fwrite(&te, 1, sizeof te, txlog); fflush(txlog); } };
        // 2026-11-15: every burst carries a sequence number; helix_ctrl_service.py executes a sequence number once and only re-ACKs a
        // repeat, so retrying is safe: a trigger whose ACK was lost is never executed twice, and the host keeps retrying the same
        // trigger until it is confirmed and then sends its data (a trigger executed without its data used to stop the transmitter).
        static uint32_t txseq = 0; const std::vector<std::string> targs{std::to_string(B * TXB), std::to_string(++txseq)};
        if ((test_n && ++tcount % test_n == 0) || !ctrig("triggerTX ", targs)) { te.f = 1;
            // 2026-11-12: an unconfirmed trigger must NOT be followed by data.  Data and control share the FPGA network input, so
            // untriggered data fills the TX FIFO, the back-pressure then blocks every later control packet, and the transmitter is
            // dead until the bit is reloaded.  Tx-only mode: reset the TX path (full re-init) and trigger again; if that also
            // fails, drop this burst.
            tx_trig_to++; std::cerr << "ONEWAY_WARN TX trigger timeout (" << tx_trig_to.load() << ")" << (do_rx ? "" : ": waiting for a late ACK / retrying") << std::endl;
            { /* fdx: always wait for or retry the trigger, never send untriggered data */ bool ok = false;
                // 2026-11-13 bidi: the control lock is taken per attempt (not for all retries, up to ~5 s), so the receiver can
                // still re-trigger its next batch in between; otherwise a TX trigger time-out also stalls reception.
                // 2026-11-15 watchdog: when the trigger does not get through for ~3 s, ask helix_ctrl_service.py (through a file, the
                // network input may be blocked) to drain and reset the TX path (tx_kick); again every ~15 s while it stays blocked.
                static const char* kick = getenv("ONEWAY_KICK_FILE") ? getenv("ONEWAY_KICK_FILE") : "/dev/shm/helix_tx_kick";
                static const int dead_at = getenv("ONEWAY_DEAD_AT") ? atoi(getenv("ONEWAY_DEAD_AT")) : 0;   // attempts (~0.8 s each); 0 = never
                for (int attempt = 0; attempt < 100 && !ok && !g_stop; attempt++) {
                    if (attempt) usleep(20000);
                    if (dead_at && attempt >= dead_at) { g_dead = true; g_stop = true; std::cerr << "ONEWAY_DEAD TX trigger not confirmed after " << attempt << " attempts (seq " << txseq << "): exiting for a bit reload" << std::endl; break; }
                    if (*kick && attempt % 25 == 5) { FILE* kf = fopen(kick, "w");
                        if (kf) { fprintf(kf, "seq=%u attempt=%d\n", txseq, attempt); fclose(kf); tx_kicks++; std::cerr << "ONEWAY_WARN TX kick requested (seq " << txseq << ")" << std::endl; } }
                    std::lock_guard<std::mutex> l(cmd_m);
                    uint32_t late = 0; bool got = false;                                   // a late ACK means the trigger WAS executed
                    for (int i = 0; i < 3 && !got; i++) got = radio.udp->control_socket.recv(&late, sizeof late) > 0;   // 3 x 200 ms
                    if (got && late == UDP_CMD_ACK && !(test_n && attempt == 0)) { ok = true; break; }
                    ok = trig(radio, "triggerTX ", targs); }
                if (!ok) { tx_dropped_bursts++; te.f = 2; txl(); std::cerr << "ONEWAY_WARN trigger not confirmed after retries: burst dropped" << std::endl; return; } } }
        txl();
        const uint64_t t0 = now(); std::vector<uint8_t> p(TXB, 0);
        // 2026-11-17 ONEWAY_TXPRE (24): TBs handed to the FPGA at once before the clock pacing starts (diagnostic knob).
        static const size_t txpre = getenv("ONEWAY_TXPRE") ? (size_t)atoi(getenv("ONEWAY_TXPRE")) : 24;
        for (size_t k = 0; k < B; k++) { while (k >= txpre + (now() - t0) / period) usleep(40);
            memcpy(p.data(), get(k), TBB); radio.udp->data_socket.send(p.data(), TXB); }
        while (now() < t0 + (B + 2) * period + 1500000) usleep(100); };
    const uint64_t T0 = now();
    // 2026-11-16 latency knobs (defaults = previous fixed values; RTT run U64R1: ~3.45 ms of the ~4.1 ms per direction is TXWAIT):
    //   ONEWAY_TXWAIT_US (3000)  wait for more input when less than 32 TBs are queued (bigger bursts, fewer triggers)
    //   ONEWAY_FLUSH_MS  (20)    spread: send the remaining copies after this long without new input
    //   ONEWAY_HOLD_MS   (150)   receiver: release newer TBs past a missing one after this long (REPEAT=1: nothing will come)
    const unsigned txwait_us = getenv("ONEWAY_TXWAIT_US") ? atoi(getenv("ONEWAY_TXWAIT_US")) : 3000;
    const uint64_t flush_ns = (uint64_t)((getenv("ONEWAY_FLUSH_MS") ? atof(getenv("ONEWAY_FLUSH_MS")) : 20.0) * 1e6);
    const uint64_t hold_ns = (uint64_t)((getenv("ONEWAY_HOLD_MS") ? atof(getenv("ONEWAY_HOLD_MS")) : 150.0) * 1e6);
    //   ONEWAY_HOLD_FROM_PROGRESS (0)  1: the hold runs from the last in-order TB instead of from the arrival of the first TB past the hole.
    //     The receive socket only wakes every 200 ms (library) or at the next packet, so with sparse traffic (RTT V1300R1: one TB per
    //     50-75 ms) the TB after a loss waited for the next probe (+55-79 ms).  Only for REPEAT=1: no later copy of the missing TB can come.
    const bool hold_progress = getenv("ONEWAY_HOLD_FROM_PROGRESS") && atoi(getenv("ONEWAY_HOLD_FROM_PROGRESS")) != 0;
    // 2026-11-13 bidi: ONEWAY_SPREAD=1 (default) spreads the R copies of a TB over R consecutive bursts (burst k carries the new
    // TBs of k, k-1, ..., k-R+1) instead of repeating them inside one burst, so one burst lost while both boards transmit does not
    // lose those TBs.  When the input pauses, the remaining copies are flushed with bursts that carry no new TBs.
    const bool spread = !getenv("ONEWAY_SPREAD") || atoi(getenv("ONEWAY_SPREAD")) != 0;
    // ONEWAY_PREFILL=1: until the first input byte arrives, transmit bursts of 32 filler TBs (invalid length, every receiver counts
    // them as bad and drops them) so the SIC can be calibrated on this board's own signal before any real data is sent.
    const bool prefill = getenv("ONEWAY_PREFILL") && atoi(getenv("ONEWAY_PREFILL")) != 0;
    // 2026-11-15 ONEWAY_SEQ0: first TB sequence number.  After a bit reload bidi_run.sh starts the new instance 16384 past the old one's
    // tx_seq_next: the other receiver drops sequence numbers up to 20000 behind as duplicates, but resynchronises on a jump > 8192.
    std::atomic<uint16_t> seq{(uint16_t)(getenv("ONEWAY_SEQ0") ? atoi(getenv("ONEWAY_SEQ0")) : 0)};
    std::thread txt([&] { if (!do_tx) return; std::vector<uint8_t> txs; const size_t NU = std::max<size_t>(1, MAXB / (consec > 1 ? consec : R));
        std::deque<std::vector<uint8_t>> hist; std::vector<uint8_t> burst; uint64_t t_burst = now(); bool got_data = false; size_t r_eff = R; uint64_t t_radj = 0;
        auto send_hist = [&](std::vector<uint8_t>&& fresh) {      // fresh = new TBs (possibly none); send them with the older copies
            // 2026-11-13 bidi: adaptive repetition.  The camera's own H.264 rate varies 2..6 Mbit/s with the scene; 6 copies of 6 Mbit/s
            // would need ~85 % of the air time and the transmitter falls behind (trigger time-outs, dropped bursts).  When input
            // piles up the number of copies goes down (not below 2) and slowly back up when the backlog is gone.
            { size_t backlog; { std::lock_guard<std::mutex> l(in_m); backlog = in_buf.size(); }
              if (backlog > 96 * PAY && r_eff > 2 && now() - t_radj > 200000000ull) { r_eff--; t_radj = now(); }
              else if (backlog < 16 * PAY && r_eff < R && now() - t_radj > 2000000000ull) { r_eff++; t_radj = now(); }
              r_sum += r_eff; r_n++; }
            hist.push_front(std::move(fresh)); while (hist.size() > r_eff) hist.pop_back();
            burst.clear(); for (auto& h : hist) burst.insert(burst.end(), h.begin(), h.end());
            const size_t B = burst.size() / TBB; if (B) { paced(B, [&](size_t k) { return burst.data() + k * TBB; }); tx_sent += B; tx_bursts++; }
            bool any = false; for (auto& h : hist) any |= !h.empty(); if (!any) hist.clear(); t_burst = now(); };
        for (;;) { if (g_dead || stop_forced()) break; size_t avail; { std::lock_guard<std::mutex> l(in_m); avail = in_buf.size(); }
            if (avail) got_data = true;
            if (!avail && prefill && !got_data && !g_stop) { paced(32, [&](size_t) { return dummy.data(); }); tx_fill++; usleep(20000); continue; }
            if (!avail) { if (spread && !hist.empty() && now() - t_burst > flush_ns) { send_hist({}); continue; }
                if (in_eof || g_stop) break; usleep(500); continue; }
            if (avail < 32 * PAY && !in_eof && txwait_us) usleep(txwait_us);
            struct InRec { uint64_t ti, tp; uint32_t sq, len; } __attribute__((packed)); std::vector<InRec> inrec;
            size_t n = 0; { std::lock_guard<std::mutex> l(in_m); size_t off = 0; txs.assign(NU * TBB, 0);
                while (n < NU && off < in_buf.size()) { size_t len = std::min(PAY, in_buf.size() - off); uint8_t* t = txs.data() + n * TBB;
                    memcpy(t + HDR, in_buf.data() + off, len); uint16_t sq = seq++;
                    t[0] = len & 0xFF; t[1] = (len >> 8) | (node << 7); t[2] = sq & 0xFF; t[3] = sq >> 8; uint32_t c = crc32_tb(t, len); memcpy(t + 4, &c, 4); off += len; n++;
                    if (g_inlog) { while (!in_tm.empty() && in_tm.front().first <= out_cum) in_tm.pop_front();
                        inrec.push_back({in_tm.empty() ? 0 : in_tm.front().second, now(), sq, (uint32_t)len}); out_cum += len; } }
                in_buf.erase(in_buf.begin(), in_buf.begin() + off); }
            if (g_inlog && !inrec.empty()) { fwrite(inrec.data(), sizeof(InRec), inrec.size(), g_inlog); fflush(g_inlog); }
            if (consec > 1) { txs.resize(n * TBB); paced(n * consec, [&](size_t k) { return txs.data() + (k / consec) * TBB; }); tx_unique += n; tx_sent += n * consec; tx_bursts++; continue; }
            if (spread) { txs.resize(n * TBB); send_hist(std::move(txs)); tx_unique += n; continue; }
            paced(n * R, [&](size_t k) { return txs.data() + (k % n) * TBB; }); tx_unique += n; tx_sent += n * R; tx_bursts++; }
        tx_done = true; });
    std::atomic<bool> rx_done_flag{!do_rx};
    std::thread rxthr([&] { struct Fin { std::atomic<bool>& f; ~Fin() { f = true; } } fin{rx_done_flag}; if (!do_rx) return; std::vector<uint8_t> rx(RXB), tbv(TBB); bool have = false; uint16_t next = 0; uint64_t t_last = now(), t_stall = now();
        const uint16_t W = getenv("ONEWAY_REORDER") ? (uint16_t)atoi(getenv("ONEWAY_REORDER")) : (uint16_t)MAXB; std::map<uint16_t, std::vector<uint8_t>> pend;
        const double rearm_s = getenv("ONEWAY_REARM_S") ? atof(getenv("ONEWAY_REARM_S")) : 0.5; bool reinit = false; const double wd_s = getenv("ONEWAY_RX_WD_S") ? atof(getenv("ONEWAY_RX_WD_S")) : 0.0;
        size_t bad_run = 0; uint64_t t_good = 0, t_reinit = 0;
        const size_t stuck_n = getenv("ONEWAY_STUCK_N") ? std::stoul(getenv("ONEWAY_STUCK_N")) : 400; const double stuck_s = getenv("ONEWAY_STUCK_S") ? atof(getenv("ONEWAY_STUCK_S")) : 2.0;
        // 2026-11-20 (Claude, RECOVER test RC1): when the OTHER board reloads its bit (~35 s without its signal) this receiver also sees
        // >= 400 bad packets in a row, so it re-initialised and then exited for a bit reload of its own: one RECOVER dragged the other
        // board into a second one.  The two cases differ in content: the L1Q16 latch-up repeats stale blocks (115-162 distinct CRC
        // fields per 400 bad packets, all 2846 windows of the hour), a silent peer gives random content (RC1 Mac side: 400 of 400).
        // More than ONEWAY_STUCK_STALE_MAX (300) distinct = no valid remote signal: re-initialise at most every 8 s, never exit.
        // 2026-11-20 RCC1/RCD1/RCE1/RCF: with this on, the other board stayed up while this one reloaded, and then the link never came back
        // (0 packets both ways for 150 s; with both boards reloaded, RC1, it did).  So it is OFF by default (the old cascade, which recovers);
        // ONEWAY_STUCK_STALE_MAX=300 turns it on.  Open question: why a freshly reloaded board and a running one do not resynchronise.
        const size_t stale_max = getenv("ONEWAY_STUCK_STALE_MAX") ? std::stoul(getenv("ONEWAY_STUCK_STALE_MAX")) : (size_t)-1;
        std::vector<uint32_t> bad_ring(stuck_n ? stuck_n : 1); size_t bad_ri = 0;

        FILE* pktlog = getenv("ONEWAY_PKTLOG") ? fopen(getenv("ONEWAY_PKTLOG"), "wb") : nullptr;
        auto mark_drop = [&] { if (!raw) { std::lock_guard<std::mutex> l(out_m); dropping = true; carry.clear(); } };
        auto drain = [&](bool force) { for (;;) {
                for (auto it = pend.find(next); it != pend.end(); it = pend.find(next)) { rx_good++; rx_bytes += it->second.size(); emit(it->second.data(), it->second.size()); pend.erase(it); next++; t_stall = now(); }
                if (pend.empty()) return;
                uint16_t dmin = 65535, dmax = 0; for (auto& kv : pend) { uint16_t dd = kv.first - next; dmin = std::min(dmin, dd); dmax = std::max(dmax, dd); }
                if (!force && dmax < W && now() - t_stall < hold_ns) return;
                rx_holes += dmin; mark_drop(); next += dmin; } };
        // 2026-11-17 full-duplex receiver re-init: the transmitter is paused between bursts, the AGC and SSB registers (gain, hold-off,
        // PSS select) that bidi_run.sh/orchestrate2.py set after start-up are kept.
        auto rx_reinit_do = [&] {
            g_txpause = true; for (int i = 0; i < 4000 && g_txbusy; i++) usleep(1000);
            { std::lock_guard<std::mutex> l(cmd_m);
              const uint32_t agc = radio.cmd->readReg(0xB0016000), s1 = radio.cmd->readReg(0xB0009004), s2 = radio.cmd->readReg(0xB0009008);
              const uint32_t ce = radio.cmd->readReg(0xB0002004);   // 2026-11-20: CE scaling_nVar (NVAR x4, bidi_run.sh) was reset to 126 by setup()
              // 2026-11-21 (Claude, 4-2, kOBR OR1): the full setup(false) here made the OTHER board stop detecting this board's slots
              // (its B05 slot detection fell to 0 the moment this board re-initialised; only a bit reload cleared it).  Test:
              // ONEWAY_REINIT_LIGHT=1 -> only switch the receiver off, drain, switch it on again (no radio / encoder / TX reconfiguration).
              if (getenv("ONEWAY_REINIT_LIGHT")) { radio.control->enable_rx_radio(false); usleep(300000);
                  std::vector<uint8_t> d(RXB); for (int i = 0; i < 2000 && radio.udp->data_socket.recv(d.data(), RXB) > 0; i++) {}
                  // ONEWAY_REINIT_LIGHT=2: also rewrite the streaming parameters (UDP rx/tx segment size and gap), as setup() does
                  if (atoi(getenv("ONEWAY_REINIT_LIGHT")) >= 2) { helix::stream_str sc{}; sc.udp_rx_mss = RXB; sc.udp_rx_ifg = 128; sc.radio_tx_mss = TXB; sc.radio_tx_ifg = ifg; radio.control->set_streaming_param(sc); }
                  // ONEWAY_REINIT_LIGHT=3: also configure_radio (no split6::enable, no SSB, no TX trigger)
                  const int lv = atoi(getenv("ONEWAY_REINIT_LIGHT"));
                  if (lv == 3) radio.control->configure_radio(SPLIT_6, SPLIT_6, BW_MODE_HIGH, 73, g_prof->qm, g_prof->rate, 0);
                  // ONEWAY_REINIT_LIGHT=4: only the RX half of configure_radio (RX blocks + RX dynamic buffer), TX blocks untouched
                  if (lv == 4 || lv == 6) { radio.control->configure_rx_blocks(SPLIT_6); radio.control->set_dynamic_buffer_params(radio.control->get_num_of_rx_bytes(SPLIT_6)); }
                  // ONEWAY_REINIT_LIGHT=5: only the TX half (diagnostic: does it break the other board's reception?)
                  if (lv == 5) radio.control->configure_tx_blocks(SPLIT_6);
                  // ONEWAY_REINIT_LIGHT=6: RX half + split6::enable (flush) - in case the RX half alone does not re-acquire
                  if (lv == 6) { auto rp = radio.control->get_radio_config(); split6::enable(radio, rp->tbs, rp->num_sch * g_prof->qm, g_prof->qm, getenv("ONEWAY_FLUSH") ? atoi(getenv("ONEWAY_FLUSH")) : (qam_bit ? 0 : 3)); }
                  radio.control->enable_rx_radio(true); std::cerr << "ONEWAY_REINIT light" << getenv("ONEWAY_REINIT_LIGHT") << std::endl; }
              else if (getenv("ONEWAY_REINIT_NOTX")) { skip_tx_trig = true; setup(false); skip_tx_trig = false; std::cerr << "ONEWAY_REINIT notx" << std::endl; }
              else setup(false);
              radio.cmd->writeReg(0xB0016000, agc); radio.cmd->writeReg(0xB0009004, s1); radio.cmd->writeReg(0xB0009008, s2); radio.cmd->writeReg(0xB0002004, ce); }
            g_txpause = false; rx_reinit++; t_reinit = now(); bad_run = 0; drain(true); have = false; mark_drop(); };
        // ONEWAY_RX_WD_BIDI_S (3): full duplex, no packet at all for this long after good ones had come: re-initialise the receiver
        // (at most every 8 s, never a bit reload: the other board may simply be reloading its own bit).
        // 2026-11-21 (Claude, 4-2, kST ST1/SG1, kRC5 RB1): default 0 = OFF.  Any receiver re-init while the other board reloads (full, light1, light4)
        // kept this board from ever detecting the reloaded board again; with no re-init the running receiver picked it up by itself
        // within seconds.  The full re-init also broke this board's own TX (configure_radio).  ONEWAY_RX_WD_BIDI_S=3 restores the old behaviour.
        const double wd_bidi_s = getenv("ONEWAY_RX_WD_BIDI_S") ? atof(getenv("ONEWAY_RX_WD_BIDI_S")) : 0.0;
        // 2026-11-20 (Claude, RECOVER test RCC1): after a bit reload of THIS board the new instance's receiver delivered no packet at all
        // for 150 s (rx_packets=0) and nothing re-initialised it, because the watchdog above only runs once a good packet has come.
        // ONEWAY_RX_WD_NEVER_S (10): full duplex, not a single packet since start for this long -> the same re-init (every >= 8 s).
        // 2026-11-21: RCC1 was most likely the other board's TX broken by its own re-init (see above); only acts when wd_bidi_s > 0.
        const double wd_never_s = getenv("ONEWAY_RX_WD_NEVER_S") ? atof(getenv("ONEWAY_RX_WD_NEVER_S")) : 10.0;
        for (bool run = true; run;) {
            if (!ctrig("triggerRX ", {std::to_string(RXN * RXB), "0", "0", "0", std::to_string(RXN)})) std::cerr << "RX trigger timeout\n";
            for (size_t k = 0; k < RXN;) { if ((g_stop && !do_tx) || g_dead || stop_forced()) { run = false; break; }   // 2026-11-12: also stop while packets keep arriving
                ssize_t nb = radio.udp->data_socket.recv(rx.data(), RXB);
                if (nb != (ssize_t)RXB) { const double idle = (now() - t_last) / 1e9;
                    if (g_stop || (idle_s > 0 && idle > idle_s) || (do_tx && tx_done && idle > 0.6)) {
                        if (do_tx && !g_stop) { size_t rem = RXN - k;                  // single board: complete the armed count so the SM returns to idle
                            for (int a = 0; a < 6 && rem; a++) { std::thread f([&] { paced(rem, [&](size_t) { return dummy.data(); }); });
                                size_t got = 0; for (int miss = 0; got < rem && miss < 3;) { if (radio.udp->data_socket.recv(rx.data(), RXB) == (ssize_t)RXB) got++; else miss++; }
                                f.join(); rem -= got; }
                            if (rem) std::cerr << "ONEWAY_WARN receiver left armed (" << rem << " packets short); reload the bit before the next run\n"; }
                        run = false; break; }
                    drain(false);
                    // 2026-11-13 bidi: the host can lose datagrams, so the Stream Manager may finish its count of RXN while k < RXN
                    // and the receiver would then wait forever.  After rearm_s without packets in a partly received batch, trigger
                    // the next batch (if the SM is still counting, a new trigger just continues the old count).
                    if (k > 0 && idle > rearm_s) { std::cerr << "ONEWAY_RX_REARM partial_batch=" << k << "/" << RXN << std::endl; rx_rearm++; break; }
                    if (do_tx && do_rx && wd_bidi_s > 0 && (t_good || (rx_pk == 0 && wd_never_s > 0 && idle > wd_never_s)) && !tx_done && !g_stop && idle > wd_bidi_s && (!t_reinit || (now() - t_reinit) / 1e9 > 8)) {
                        std::cerr << "ONEWAY_WARN no packets for " << idle << " s: re-initialising the receiver" << std::endl; rx_reinit_do(); t_last = now(); break; }
                    if (!do_tx && wd_s > 0 && rx_pk > 0 && !reinit && idle > wd_s) {   // receive-only watchdog: the FPGA receive path sometimes stops delivering mid-batch
                        reinit = true; drain(true); have = false; mark_drop();   /* a restarted sender begins at seq 0 again */ std::cerr << "ONEWAY_WARN no packets for " << idle << " s: re-initialising the receiver" << std::endl; setup(false); break; }
                    continue; }
                k++; rx_pk++; t_last = now(); reinit = false; if (pktlog) { struct { uint64_t t; uint8_t ok; uint8_t z; uint16_t sq; uint32_t c; } __attribute__((packed)) e{t_last, 0, 0, 0, 0}; size_t l0 = (rx[0] | (rx[1] << 8)) & 0x7FFF; std::vector<uint8_t> tb0(TBB); unsegment(rx.data(), tb0.data()); uint32_t c0; memcpy(&c0, tb0.data() + 4, 4); e.ok = (l0 && l0 <= PAY && crc32_tb(tb0.data(), l0) == c0); e.z = rx[1] >> 7;   /* z = sender node id */ e.sq = tb0[2] | (tb0[3] << 8); e.c = c0; fwrite(&e, 1, sizeof e, pktlog); } unsegment(rx.data(), tbv.data());
                const uint8_t* t = tbv.data(); size_t len = (t[0] | (t[1] << 8)) & 0x7FFF; const unsigned from = t[1] >> 7; uint16_t sq = t[2] | (t[3] << 8); uint32_t c; memcpy(&c, t + 4, 4);
                if (len == 0 || len > PAY || crc32_tb(t, len) != c) { rx_bad++;
                    if (t[0] == 0xFF && t[1] == 0xFF) { bad_run = 0; t_good = now(); continue; }   // the other board's filler (decoded fine, invalid length on purpose)
                    // 2026-11-17 run L1Q16: after 27 min of 16QAM the PC-side receive tail latched up: every slot still produced a packet,
                    // but all of them were CRC-bad copies of the same 6 stale blocks, for the rest of the hour (a rate-recovery reset did
                    // not clear it).  Stuck = >= ONEWAY_STUCK_N (400) bad packets in a row and no good remote packet for ONEWAY_STUCK_S (2) s
                    // after one had been received: re-initialise the receiver (transmitter paused between bursts, AGC/SSB registers
                    // kept); if it is stuck again within 30 s, exit 3 so bidi_run.sh reloads the bit (RECOVER).
                    bad_ring[bad_ri++ % bad_ring.size()] = c;
                    if (++bad_run >= stuck_n && t_good && (now() - t_good) / 1e9 > stuck_s) {
                        std::vector<uint32_t> v(bad_ring); std::sort(v.begin(), v.end()); const size_t distinct = std::unique(v.begin(), v.end()) - v.begin();
                        if (stale_max != (size_t)-1 && distinct > stale_max) {
                            const bool may = !t_reinit || (now() - t_reinit) / 1e9 > 8;
                            std::cerr << "ONEWAY_WARN no valid remote signal (" << bad_run << " bad in a row, " << (now() - t_good) / 1e9 << " s without a good packet, "
                                      << distinct << "/" << v.size() << " distinct: random content, the other board may be reloading)"
                                      << (may ? ": re-initialising the receiver, no bit reload" : ": waiting") << std::endl;
                            if (may) { rx_reinit_do(); break; }
                            bad_run = 0; continue; }
                        const bool again = t_reinit && (now() - t_reinit) / 1e9 < 30;
                        std::cerr << "ONEWAY_WARN receiver stuck (" << bad_run << " bad in a row, " << (now() - t_good) / 1e9 << " s without a good packet" << (stale_max != (size_t)-1 ? ", stale content)" : ")")
                                  << (again ? ": again, exiting for a bit reload" : ": re-initialising the receiver") << std::endl;
                        if (again) { g_dead = true; g_stop = true; run = false; break; }
                        rx_reinit_do(); break; }
                    continue; }
                if (from != node) { bad_run = 0; t_good = now(); }
                if (from == node) { rx_self++; continue; }
                if (!have) { have = true; next = (sq < W) ? 0 : sq; t_stall = now(); }
                { int16_t d = (int16_t)(sq - next);
                  if (d < 0 && d > -20000) { rx_dup++; continue; }
                  if (d <= -20000 || d > 8192) { drain(true); rx_holes++; mark_drop(); next = sq; }      // sender restarted
                  if (pend.count(sq)) { rx_dup++; continue; }
                  if (pend.empty() && !hold_progress) t_stall = now();
                  pend.emplace(sq, std::vector<uint8_t>(t + HDR, t + HDR + len)); }
                drain(false); } }
        drain(true); if (pktlog) fclose(pktlog); });
    uint64_t bstat = 0, tstat = now();
    for (;;) { usleep(200000); if (!do_rx && tx_done) break;
        if (now() - tstat > 5000000000ull) { std::cerr << "ONEWAY_STAT t=" << (now() - T0) / 1000000000ull << "s tx_unique=" << tx_unique << " tx_sent=" << tx_sent << " rx_packets=" << rx_pk << " rx_good=" << rx_good
                << " rx_bad=" << rx_bad << " rx_dup=" << rx_dup << " rx_self=" << rx_self << " rx_holes=" << rx_holes << " rx_mbps=" << (rx_bytes - bstat) * 8 / ((now() - tstat) / 1e9) / 1e6 << " out_drops=" << out_drops.load() << std::endl; bstat = rx_bytes; tstat = now(); }
        if (do_rx && rx_done_flag.load()) break; }
    txt.join(); rxthr.join();
    int rc = g_dead ? 3 : 0; (void)setup;
    if (do_rx && !g_dead) radio.control->enable_rx_radio(false);
    { std::lock_guard<std::mutex> l(out_m); out_done = true; } out_cv.notify_one();
    if (rec) fclose(rec);
    std::cerr << "ONEWAY_RESULT mode=" << mode << " seconds=" << (now() - T0) / 1e9 << " repeat=" << R << " tx_unique=" << tx_unique << " tx_sent=" << tx_sent << " tx_bursts=" << tx_bursts
              << " rx_packets=" << rx_pk << " rx_good=" << rx_good << " rx_bad=" << rx_bad << " rx_dup=" << rx_dup << " rx_self=" << rx_self << " rx_rearm=" << rx_rearm << " rx_reinit=" << rx_reinit << " rx_holes=" << rx_holes << " rx_bytes=" << rx_bytes << " out_drops=" << out_drops.load() << " tx_trig_to=" << tx_trig_to.load() << " tx_dropped_bursts=" << tx_dropped_bursts.load() << " tx_kicks=" << tx_kicks.load() << " tx_fill_bursts=" << tx_fill.load() << " mean_copies=" << (r_n ? (double)r_sum / r_n : 0.0) << " tx_seq_next=" << seq.load() << std::endl;
    if (g_dead) { fflush(nullptr); _exit(3); }   // 2026-11-15 run L3: the normal teardown dumped core after ONEWAY_DEAD, so rc was not 3 and no reload happened
    writer.join(); reader.detach();
    return rc;
}
