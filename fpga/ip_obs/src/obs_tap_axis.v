`timescale 1ns/1ps
// ============================================================================
// obs_tap_axis  --  sic10 passive AXI-Stream boundary observer (ABI 1)
//
// PASSIVITY CONTRACT (v107 principle 1):
//   * Every signal of the observed link (t_data/t_valid/t_ready/t_last) is an
//     INPUT of this module.  The module has no port that can reach the
//     functional datapath: its only outputs are the record interface and a
//     debug counter, which go to obs_collect / obs_ctrl_axil only.
//   * The observed signals are registered once (S0) so the functional net sees
//     exactly one extra flip-flop load and no combinational path.
//   * When the record buffer is full the record is DROPPED and counted; the
//     module never asks the functional link to wait.
//   * obs_rstn resets only observer state.
//
// IDENTITY (v107 principle 2):
//   * Records carry {epoch, seq}.  After arm_pulse, seq restarts at 0.  If a
//     slot is open at arm time, that partial slot is discarded and counting
//     starts at the next slot (SYNC state), so seq always names whole slots.
//   * seq increments on every closed slot, even when the record is dropped, so
//     the PS can tell exactly which slots are missing.
//
// RECORD (256 bit, little-endian 32-bit words):
//   w0 = {ver=8'h01, flags[7:0], epoch[7:0], bid[7:0]}
//   w1 = seq
//   w2 = ts_first (timestamp of first beat of the slot, at stage S3)
//   w3 = ts_last  (timestamp of the closing beat / timeout)
//   w4 = beats    (accepted beats in the slot)
//   w5 = {drops_since_last_record[15:0], stall_cycles[15:0] (saturating)}
//   w6, w7 = content (see CM)
//     CM=0 handshake : w6 = gap cycles inside slot (!valid, upstream starve)
//                      w7 = longest single gap
//     CM=1 IQ power  : w6 = sum(x^2 over all 16-bit lanes) >> PSHIFT (sat)
//                      w7 = {peak |x| [15:0], clip count [15:0] (sat)}
//     CM=2 CRC/TB    : w6 = CRC-32 (zlib/IEEE, reflected, byte0=t_data[7:0])
//                      w7 = t_data[31:0] of the first beat (TB header)
//   flags: b0 FIRST_IN_EPOCH  b1 CLOSE_IDLE_TIMEOUT (no TLAST)
//          b2 CLOSE_WINDOW    b3 STALL_SAT  b4 CLIP_SEEN
//          b5 DROPS_BEFORE    b6 GAP_SAT    b7 reserved
// ============================================================================
module obs_tap_axis #(
    parameter integer W       = 32,
    parameter [7:0]   BID     = 8'd0,
    parameter integer CM      = 0,       // 0 handshake, 1 IQ power, 2 CRC32
    parameter integer WINMODE = 0,       // 1: ignore TLAST, close every win_len beats
    parameter integer PSHIFT  = 8,
    parameter [15:0]  CLIP_TH = 16'd32000
)(
    input  wire          clk,
    input  wire          obs_rstn,
    // ---- observed link: inputs only ----
    input  wire [W-1:0]  t_data,
    input  wire          t_valid,
    input  wire          t_ready,
    input  wire          t_last,
    // ---- observer control ----
    input  wire          en,
    input  wire          arm_pulse,
    input  wire [7:0]    epoch,
    input  wire [31:0]   ts,
    input  wire [15:0]   idle_to,
    input  wire [15:0]   win_len,
    // ---- record output (observer side only) ----
    output wire          rec_valid,
    output wire [255:0]  rec_data,
    input  wire          rec_ready,
    output reg  [31:0]   drop_total
);
    localparam integer L  = (W >= 16) ? (W / 16) : 1;   // 16-bit lanes
    localparam integer PW = 32 + 8;                      // per-beat power width

    // ---------------- S0: single register load on the functional link -------
    reg [W-1:0] d0; reg v0, r0, l0;
    // sic10b: the data register loads only while the tap is enabled.  With en = 0 the whole data path behind it
    // (squares, reduction, CRC, accumulators) sees a constant and stops toggling -> no data-dependent switching
    // next to the RF ADC while the observer is idle (T0: SIC sir_after was ~5 dB lower with the free-running taps).
    // Handshake bits keep running so slot tracking stays valid.  EN changes require a re-ARM (spec 5.6).
    // f0..f2: the data register at that stage holds a sample loaded while en = 1 ("fresh").  A window that
    // accumulated any non-fresh beat is tainted and never emitted (no record ever carries held data).
    reg f0, f1, f2;
    always @(posedge clk) begin
        if (en) d0 <= t_data;
        f0 <= en;
        v0 <= t_valid; r0 <= t_ready; l0 <= t_last;
    end
    wire b0 = v0 & r0;
    wire s0 = v0 & ~r0;

    // ---------------- S1: per-lane squares / abs ----------------------------
    reg [W-1:0] d1; reg b1, s1, l1, v1;
    reg [32*L-1:0] sq1;
    reg [16*L-1:0] ab1;
    integer i;
    always @(posedge clk) begin
        d1 <= d0; b1 <= b0; s1 <= s0; l1 <= l0; v1 <= v0; f1 <= f0;
        for (i = 0; i < L; i = i + 1) begin : lanes
            sq1[32*i +: 32] <= $signed(d0[16*i +: 16]) * $signed(d0[16*i +: 16]);
            ab1[16*i +: 16] <= d0[16*i+15] ? (~d0[16*i +: 16] + 16'd1) : d0[16*i +: 16];
        end
    end

    // ---------------- S2: lane reduction -------------------------------------
    reg [W-1:0] d2; reg b2, s2, l2, v2;
    reg [PW-1:0] p2; reg [15:0] pk2; reg [7:0] cc2;
    reg [PW-1:0] psum; reg [15:0] pmax; reg [7:0] ccnt;
    always @(*) begin
        psum = 0; pmax = 0; ccnt = 0;
        for (i = 0; i < L; i = i + 1) begin
            psum = psum + sq1[32*i +: 32];
            if (ab1[16*i +: 16] > pmax) pmax = ab1[16*i +: 16];
            if (ab1[16*i +: 16] >= CLIP_TH) ccnt = ccnt + 8'd1;
        end
    end
    always @(posedge clk) begin
        d2 <= d1; b2 <= b1; s2 <= s1; l2 <= l1; v2 <= v1; f2 <= f1;
        p2 <= psum; pk2 <= pmax; cc2 <= ccnt;
    end

    // ---------------- CRC-32 (reflected, poly 0xEDB88320) --------------------
    function [31:0] crc_beat;
        input [31:0] c_in;
        input [W-1:0] d;
        integer bi, k;
        reg [31:0] c;
        begin
            c = c_in;
            for (bi = 0; bi < W/8; bi = bi + 1) begin
                c = c ^ {24'd0, d[8*bi +: 8]};
                for (k = 0; k < 8; k = k + 1)
                    c = c[0] ? ((c >> 1) ^ 32'hEDB88320) : (c >> 1);
            end
            crc_beat = c;
        end
    endfunction

    // ---------------- S3: slot accounting ------------------------------------
    reg        in_slot;      // stream-level: a slot is open (independent of arm)
    reg        active;       // armed
    reg        synced;       // counting whole slots
    reg        first;
    reg [31:0] seq, ts_first, beats;
    reg [15:0] stall_c, idle_c, gap_max_c;
    reg [31:0] gap_c;
    reg        stall_sat, gap_sat, clip_seen;
    reg [47:0] acc_p;
    reg [15:0] acc_pk, acc_cc;
    reg [31:0] crc_r, hdr_r;
    reg [15:0] drops_since;
    reg        taint;        // sic10b: this window holds a beat whose data was not fresh (en was 0)
    wire       taint_n = taint | (b2 & ~f2);
    // sic10b3 timing (2026-11-18): close_win / close_idle / (beats == 0) use flags registered one cycle earlier,
    // so the comparators run in parallel with close_any instead of in series with it (54d: t_b10_q idle_c -> beats/R).
    //   beats_nz_r == (beats != 0).  A write to idle_to / win_len takes effect one cycle later than before.
    // The tap itself uses idle_to / win_len one cycle late (idle_to_q / win_len_q); the flags are computed from the raw
    // inputs one cycle ahead, so idle_eq_r == (idle_c + 1 == idle_to_q) and win_eq_r == (beats + 1 == {16'd0, win_len_q})
    // hold exactly -> identical to the previous tap fed with a 1-cycle-delayed config (tb models get the same delay).
    reg        beats_nz_r, idle_eq_r, win_eq_r;
    reg [15:0] idle_to_q, win_len_q;
    always @(posedge clk) begin idle_to_q <= idle_to; win_len_q <= win_len; end

    // record buffer: 2 entries, observer side only
    reg [255:0] rb0, rb1; reg rbv0, rbv1;
    assign rec_valid = rbv0;
    assign rec_data  = rb0;

    wire use_win  = (WINMODE != 0) && (win_len_q != 16'd0);
    wire last_eff = (WINMODE != 0) ? 1'b0 : l2;
    wire [31:0] beats_n = beats + 32'd1;
    wire close_last = b2 & last_eff;
    wire close_win  = b2 & use_win & win_eq_r;
    wire close_idle = ~v2 & beats_nz_r & (idle_to_q != 16'd0) & idle_eq_r;
    wire close_any  = close_last | close_win | close_idle;

    // values including the current beat (used when closing on a beat)
    wire [47:0] acc_p_n  = acc_p + (b2 ? {8'd0, p2} : 48'd0);
    wire [15:0] acc_pk_n = (b2 && pk2 > acc_pk) ? pk2 : acc_pk;
    wire [16:0] acc_cc_s = acc_cc + (b2 ? {8'd0, cc2} : 16'd0);
    wire [15:0] acc_cc_n = acc_cc_s[16] ? 16'hFFFF : acc_cc_s[15:0];
    wire [31:0] crc_n    = b2 ? crc_beat(crc_r, d2) : crc_r;
    wire [W+31:0] d2x    = {32'd0, d2};          // zero-extend (W may be 16)
    wire [31:0] hdr_n    = (b2 && !beats_nz_r) ? d2x[31:0] : hdr_r;
    wire [31:0] tsf_n    = (b2 && !beats_nz_r) ? ts : ts_first;
    wire [31:0] beats_r  = b2 ? beats_n : beats;
    wire [16:0] stall_s  = stall_c + (s2 ? 17'd1 : 17'd0);
    wire        stall_sat_n = stall_sat | stall_s[16];
    wire [15:0] stall_n  = stall_s[16] ? 16'hFFFF : stall_s[15:0];
    wire        gap_now  = ~v2 & beats_nz_r;
    wire [31:0] gap_n    = gap_c + (gap_now ? 32'd1 : 32'd0);
    wire [15:0] idle_n   = gap_now ? idle_c + 16'd1 : 16'd0;
    wire [15:0] gmax_n   = (idle_n > gap_max_c) ? idle_n : gap_max_c;
    // next values of the registered compare flags (see sic10b3 note above)
    wire        idle_eq_0 = (idle_to == 16'd1);                                   // after idle_c <= 0
    wire        idle_eq_k = gap_now ? (idle_c + 16'd2 == idle_to) : idle_eq_0;    // after idle_c <= idle_n
    wire        win_eq_0  = (win_len == 16'd1);                                   // after beats <= 0
    wire        win_eq_k  = b2 ? (beats + 32'd2 == {16'd0, win_len}) : (beats + 32'd1 == {16'd0, win_len});

    wire [47:0] psh = acc_p_n >> PSHIFT;
    wire [31:0] pwr_rep = (psh[47:32] != 16'd0) ? 32'hFFFFFFFF : psh[31:0];

    reg [31:0] w6, w7;
    always @(*) begin
        case (CM)
            1:       begin w6 = pwr_rep; w7 = {acc_pk_n, acc_cc_n}; end
            2:       begin w6 = ~crc_n;  w7 = hdr_n; end
            default: begin w6 = gap_n;   w7 = {16'd0, gmax_n}; end
        endcase
    end
    wire [7:0] flags = {1'b0, gap_sat, (drops_since != 16'd0), (CM == 1 && acc_cc_n != 16'd0),
                        stall_sat_n, close_win, close_idle & ~close_last & ~close_win, first};
    wire [255:0] rec_new = {w7, w6, drops_since, stall_n, beats_r, ts, tsf_n, seq,
                            8'h01, flags, epoch, BID};

    // A slot that closes in the ARM cycle belongs to the old epoch; ARM discards it
    // (never emit it with the new epoch label and the old seq).
    // sic10b: a tainted window is closed (seq advances, like an en = 0 window in sic10) but not emitted.
    wire emit = close_any & active & synced & en & ~arm_pulse & ~taint_n;
    wire pop  = rbv0 & rec_ready;
    // buffer has room for a push this cycle?
    wire room = ~rbv1 | pop;

    always @(posedge clk) begin
        if (!obs_rstn) begin
            in_slot <= 1'b0; active <= 1'b0; synced <= 1'b0; first <= 1'b0;
            seq <= 0; ts_first <= 0; beats <= 0; stall_c <= 0; idle_c <= 0;
            gap_c <= 0; gap_max_c <= 0; stall_sat <= 0; gap_sat <= 0; clip_seen <= 0;
            acc_p <= 0; acc_pk <= 0; acc_cc <= 0; crc_r <= 32'hFFFFFFFF; hdr_r <= 0;
            drops_since <= 0; drop_total <= 0; taint <= 1'b0;
            beats_nz_r <= 1'b0; idle_eq_r <= idle_eq_0; win_eq_r <= win_eq_0;
            rbv0 <= 1'b0; rbv1 <= 1'b0;   // record data regs need no reset (timing)
        end else begin
            // ---- stream-level slot tracking (needed for arm sync) ----
            if (b2) in_slot <= ~last_eff;

            // ---- record buffer pop/push ----
            if (pop) begin
                rb0 <= rb1; rbv0 <= rbv1; rbv1 <= 1'b0;
            end
            if (emit) begin
                if (room) begin
                    if (pop) begin
                        if (rbv1) begin rb0 <= rb1; rb1 <= rec_new; rbv1 <= 1'b1; rbv0 <= 1'b1; end
                        else      begin rb0 <= rec_new; rbv0 <= 1'b1; end
                    end else if (!rbv0) begin rb0 <= rec_new; rbv0 <= 1'b1; end
                    else begin rb1 <= rec_new; rbv1 <= 1'b1; end
                end else begin
                    drop_total <= drop_total + 32'd1;
                end
            end

            if (arm_pulse) begin
                active <= 1'b1; first <= 1'b1; seq <= 0;
                // whole-slot identity: discard a slot that is open right now
                // window-mode taps have no TLAST-defined slots: always in sync
                synced <= (WINMODE != 0) | ~(b2 ? ~last_eff : in_slot);
                beats <= 0; stall_c <= 0; idle_c <= 0; gap_c <= 0; gap_max_c <= 0;
                stall_sat <= 0; gap_sat <= 0;
                acc_p <= 0; acc_pk <= 0; acc_cc <= 0; crc_r <= 32'hFFFFFFFF; hdr_r <= 0;
                drops_since <= 0; taint <= 1'b0;
                beats_nz_r <= 1'b0; idle_eq_r <= idle_eq_0; win_eq_r <= win_eq_0;
            end else if (close_any) begin
                // close slot (emitted only if active&synced&en)
                if (active & synced) begin
                    seq <= seq + 32'd1;
                    if (emit & room) begin
                        drops_since <= 16'd0; first <= 1'b0;
                    end else if (emit & ~room) begin
                        drops_since <= (drops_since == 16'hFFFF) ? drops_since : drops_since + 16'd1;
                    end
                end
                if (close_last & ~synced & active) synced <= 1'b1;
                beats <= 0; stall_c <= 0; idle_c <= 0; gap_c <= 0; gap_max_c <= 0;
                stall_sat <= 0; gap_sat <= 0; taint <= 1'b0;
                acc_p <= 0; acc_pk <= 0; acc_cc <= 0; crc_r <= 32'hFFFFFFFF; hdr_r <= 0;
                beats_nz_r <= 1'b0; idle_eq_r <= idle_eq_0; win_eq_r <= win_eq_0;
            end else begin
                taint <= taint_n;
                beats <= beats_r;
                beats_nz_r <= b2 | beats_nz_r; idle_eq_r <= idle_eq_k; win_eq_r <= win_eq_k;
                if (b2 && !beats_nz_r) ts_first <= ts;
                stall_c <= stall_n; stall_sat <= stall_sat_n;
                idle_c <= idle_n; gap_c <= gap_n; gap_max_c <= gmax_n;
                if (gap_n == 32'hFFFFFFFF) gap_sat <= 1'b1;
                acc_p <= acc_p_n; acc_pk <= acc_pk_n; acc_cc <= acc_cc_n;
                crc_r <= crc_n; hdr_r <= hdr_n;
            end
        end
    end
endmodule
