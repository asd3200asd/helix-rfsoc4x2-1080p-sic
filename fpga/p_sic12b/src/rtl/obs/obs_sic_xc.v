`timescale 1ns/1ps
// ============================================================================
// obs_sic_xc v3 -- passive SIC measurement unit (observer side, ABI 1, BID 0x0C, CM 3 "measurement").
// Claude 2026-11-20 (siclink).  v1 (sic12): route WNS -0.59.  v2 (sic12b/c): 6.6k LUT, 6.7k FF, 101 DSP -> route
// congestion level 6 / WNS -0.65 in the full design.  v3 time-multiplexes the three correlations:
//   window w (counted from ARM) measures ONE correlation, sel = w mod 3:  0: r_e[k], 1: r_d[k], 2: r_x[k]
//   -> 32 multipliers and 16 accumulators instead of 96 / 48.  A full {r_e, r_d, r_x} set takes 3 windows (3.2 ms at
//   WLOG 18); the PS combines the three latest windows (stationary over a few ms; S1 cancel and powers are per window).
// Per window of 2**WLOG beats, n over the lane-1 samples (later sample of each beat):
//   a = e (sel 0) | d (sel 1) | x (sel 2);   r[k] = sum_n a[n] conj(x[n-k]),  k = 0..K-1
//   gated (|x_i|+|x_q| >= THR at lag 0), every window: P_d = sum d^2, P_e = sum e^2, P_x = sum x^2, N = gated samples.
//   x is delayed by LAT beats so x, d, e are sample aligned (H[0] = newest x1, H[1] = x0, H[2] = previous x1, ...).
// The window counter and sel live at stage S1 and travel down the pipeline with the samples (tags), so a sample is
// always accumulated with the correlation of its own window; a generation bit toggled by ARM discards in-flight terms.
// PASSIVITY: x/d/e are INPUTS (registers inside sic_0, extra loads only); outputs only to obs_collect; never
//   back-pressures anything functional (a window that ends while the previous one is still being emitted is dropped).
// RECORDS, K+2 = 10 per window:
//   w0 = {8'h01, flags, epoch, BID}  w1 = seq (window)  w2 = ts at window start  w3 = ts at window end
//   w4 = {8'd10, item, 8'h10 | sel (v3 marker + which correlation), WLOG}   w5 = {drops_since, 16'd0}
//   items 0..K-1: r[k] = (sat32(re >>> SH), sat32(im >>> SH)) for sel 0/1, (>>> SHX) for sel 2
//   K: {sat32(P_d >> SHP), sat32(P_e >> SHP)}   K+1: {N, sat32(P_x >> SHP)}
// ============================================================================
module obs_sic_xc #(
    parameter [7:0]   BID  = 8'h0C,
    parameter integer K    = 8,
    parameter integer LAT  = 8,
    parameter integer WLOG = 18,
    parameter integer SH   = 10,
    parameter integer SHX  = 16,
    parameter integer SHP  = 16,
    parameter [15:0]  THR  = 16'd512
)(
    input  wire          clk,
    input  wire          obs_rstn,
    input  wire [63:0]   x_in,          // {xq1, xi1, xq0, xi0}
    input  wire [63:0]   d_in,          // {dq1, di1, dq0, di0}
    input  wire [63:0]   e_in,          // {eq1, ei1, eq0, ei0}
    input  wire          en,
    input  wire          arm_pulse,
    input  wire [7:0]    epoch,
    input  wire [31:0]   ts,
    output reg           o_valid,
    output reg  [255:0]  o_data,
    input  wire          o_ready,
    output reg  [31:0]   drop_total
);
    localparam integer NI  = K + 2;
    localparam [7:0]   NI8 = NI;
    localparam [7:0]   WL8 = WLOG;
    localparam integer AW  = 33 + WLOG + 2;
    integer j, k;
    // ---------------- S0: input registers + x delay ----------------
    reg [63:0] x0r, d0r, e0r; reg en0;
    always @(posedge clk) begin
        en0 <= en;
        if (en) begin x0r <= x_in; d0r <= d_in; e0r <= e_in; end
    end
    reg [63:0] xd [0:LAT-1];
    always @(posedge clk) begin
        xd[0] <= x0r;
        for (j = 1; j < LAT; j = j + 1) xd[j] <= xd[j-1];
    end
    wire [63:0] xa = xd[LAT-1];
    initial begin
        x0r = 64'd0; d0r = 64'd0; e0r = 64'd0; en0 = 1'b0;
        for (j = 0; j < LAT; j = j + 1) xd[j] = 64'd0;
    end
    // ---------------- S1: history, selected signal, window counter (tags) ----------------
    (* max_fanout = 16 *) reg signed [15:0] hr [0:K], hi [0:K];
    reg signed [15:0] ar1, ai1, ei1, eq1, di1, dq1;
    reg [WLOG-1:0] cnt; reg [1:0] sel; reg act; reg gen;
    reg v1, last1, gen1; reg [1:0] sel1;
    initial begin for (j = 0; j <= K; j = j + 1) begin hr[j] = 16'sd0; hi[j] = 16'sd0; end
        cnt = 0; sel = 0; act = 1'b0; gen = 1'b0; v1 = 1'b0; last1 = 1'b0; gen1 = 1'b0; sel1 = 2'd0; end
    always @(posedge clk) begin
        hr[0] <= xa[47:32]; hi[0] <= xa[63:48];
        hr[1] <= xa[15:0];  hi[1] <= xa[31:16];
        for (j = 2; j <= K; j = j + 1) begin hr[j] <= hr[j-2]; hi[j] <= hi[j-2]; end
        ei1 <= e0r[47:32]; eq1 <= e0r[63:48]; di1 <= d0r[47:32]; dq1 <= d0r[63:48];
        case (sel)
            2'd0:    begin ar1 <= e0r[47:32]; ai1 <= e0r[63:48]; end
            2'd1:    begin ar1 <= d0r[47:32]; ai1 <= d0r[63:48]; end
            default: begin ar1 <= xa[47:32];  ai1 <= xa[63:48];  end
        endcase
        v1 <= en0 & act; last1 <= en0 & act & (&cnt); sel1 <= sel; gen1 <= gen;
        if (!obs_rstn) begin cnt <= 0; sel <= 2'd0; act <= 1'b0; end
        else if (arm_pulse) begin cnt <= 0; sel <= 2'd0; act <= 1'b1; gen <= ~gen; end
        else if (en0 & act) begin
            cnt <= cnt + 1'b1;
            if (&cnt) sel <= (sel == 2'd2) ? 2'd0 : sel + 2'd1;
        end
    end
    // ---------------- S2: products (selected signal vs H[k]) + powers ----------------
    reg signed [31:0] p_rr [0:K-1], p_ii [0:K-1], p_ir [0:K-1], p_ri [0:K-1];
    reg signed [33:0] sq_d, sq_e, sq_x; reg g; reg v2, last2, gen2; reg [1:0] sel2;
    function [16:0] mag1; input signed [15:0] a, b;
        mag1 = (a[15] ? -{a[15], a} : {a[15], a}) + (b[15] ? -{b[15], b} : {b[15], b});
    endfunction
    always @(posedge clk) begin
        for (k = 0; k < K; k = k + 1) begin
            p_rr[k] <= ar1 * hr[k]; p_ii[k] <= ai1 * hi[k]; p_ir[k] <= ai1 * hr[k]; p_ri[k] <= ar1 * hi[k];
        end
        g    <= (mag1(hr[0], hi[0]) >= {1'b0, THR});
        sq_d <= di1 * di1 + dq1 * dq1; sq_e <= ei1 * ei1 + eq1 * eq1; sq_x <= hr[0] * hr[0] + hi[0] * hi[0];
        v2 <= v1; last2 <= last1; sel2 <= sel1; gen2 <= gen1;
    end
    // ---------------- S3: per-beat terms ----------------
    reg signed [32:0] t_r [0:K-1], t_i [0:K-1];
    reg signed [33:0] tpd, tpe, tpx; reg tn; reg v3, last3, gen3; reg [1:0] sel3;
    always @(posedge clk) begin
        for (k = 0; k < K; k = k + 1) begin
            t_r[k] <= p_rr[k] + p_ii[k]; t_i[k] <= p_ir[k] - p_ri[k];
        end
        tpd <= g ? sq_d : 34'sd0; tpe <= g ? sq_e : 34'sd0; tpx <= g ? sq_x : 34'sd0; tn <= g;
        v3 <= v2; last3 <= last2; sel3 <= sel2; gen3 <= gen2;
    end
    // ---------------- S4: accumulate; at the window end latch the raw sums ----------------
    reg signed [AW-1:0] a_r [0:K-1], a_i [0:K-1], l_r [0:K-1], l_i [0:K-1];
    reg [AW-1:0] apd, ape, apx, lpd, lpe, lpx; reg [WLOG+1:0] an; reg [31:0] l_n, l_ts0, l_ts1, ts_w0;
    reg [1:0] l_sel; reg snap;
    wire take = v3 & (gen3 == gen);
    always @(posedge clk) begin
        snap <= 1'b0;
        if (!obs_rstn || arm_pulse) begin
            ts_w0 <= ts; an <= 0; apd <= 0; ape <= 0; apx <= 0;
            for (k = 0; k < K; k = k + 1) begin a_r[k] <= 0; a_i[k] <= 0; end
        end else if (take) begin
            if (last3) begin
                for (k = 0; k < K; k = k + 1) begin
                    l_r[k] <= a_r[k] + t_r[k]; l_i[k] <= a_i[k] + t_i[k]; a_r[k] <= 0; a_i[k] <= 0;
                end
                lpd <= apd + tpd; lpe <= ape + tpe; lpx <= apx + tpx; l_n <= an + tn; l_sel <= sel3;
                l_ts0 <= ts_w0; l_ts1 <= ts; ts_w0 <= ts;
                apd <= 0; ape <= 0; apx <= 0; an <= 0; snap <= 1'b1;
            end else begin
                for (k = 0; k < K; k = k + 1) begin a_r[k] <= a_r[k] + t_r[k]; a_i[k] <= a_i[k] + t_i[k]; end
                apd <= apd + tpd; ape <= ape + tpe; apx <= apx + tpx; an <= an + tn;
            end
        end
    end
    // ---------------- emitter: select (raw) -> shift + saturate -> record ----------------
    function [31:0] sats; input signed [AW-1:0] a; input integer sh;
        reg signed [AW-1:0] s;
        begin s = a >>> sh;
            if (s > $signed(32'sh7FFFFFFF)) sats = 32'h7FFFFFFF;
            else if (s < $signed(32'sh80000000)) sats = 32'h80000000;
            else sats = s[31:0];
        end
    endfunction
    function [31:0] satu; input [AW-1:0] a; input integer sh;
        reg [AW-1:0] s;
        begin s = a >> sh; satu = (|(s >> 32)) ? 32'hFFFFFFFF : s[31:0]; end
    endfunction
    reg busy; reg [7:0] item, item1; reg [1:0] ph, s_sel;
    reg signed [AW-1:0] sa, sb; reg [1:0] kind;
    reg [31:0] w6, w7, s_seq, seq, s_ts0, s_ts1; reg [15:0] drops_since;
    wire [7:0] flags = {2'b00, (drops_since != 16'd0), 4'b0000, (s_seq == 32'd0)};
    always @(posedge clk) begin
        if (!obs_rstn || arm_pulse) begin
            busy <= 1'b0; item <= 0; ph <= 0; o_valid <= 1'b0; seq <= 0; drops_since <= 0; drop_total <= 0; s_seq <= 0;
        end else begin
            if (snap) begin
                if (busy) begin drop_total <= drop_total + NI; drops_since <= drops_since + NI; end
                else begin busy <= 1'b1; item <= 0; ph <= 0; s_seq <= seq; s_ts0 <= l_ts0; s_ts1 <= l_ts1; s_sel <= l_sel; end
                seq <= seq + 1;
            end
            if (o_valid && o_ready) o_valid <= 1'b0;
            if (busy && !snap) begin
                case (ph)
                    2'd0: begin
                        item1 <= item;
                        if (item < K)           begin sa <= l_r[item]; sb <= l_i[item]; kind <= (s_sel == 2'd2) ? 2'd1 : 2'd0; end
                        else if (item == K)     begin sa <= lpd;       sb <= lpe;       kind <= 2'd2; end
                        else                    begin sa <= l_n;       sb <= lpx;       kind <= 2'd3; end
                        ph <= 2'd1;
                    end
                    2'd1: begin
                        case (kind)
                            2'd0: begin w6 <= sats(sa, SH);  w7 <= sats(sb, SH);  end
                            2'd1: begin w6 <= sats(sa, SHX); w7 <= sats(sb, SHX); end
                            2'd2: begin w6 <= satu(sa, SHP); w7 <= satu(sb, SHP); end
                            default: begin w6 <= sa[31:0];   w7 <= satu(sb, SHP); end
                        endcase
                        ph <= 2'd2;
                    end
                    default: if (!o_valid || o_ready) begin
                        o_data  <= {w7, w6, drops_since, 16'd0, NI8, item1, {6'b000100, s_sel}, WL8, s_ts1, s_ts0, s_seq, 8'h01, flags, epoch, BID};
                        o_valid <= 1'b1;
                        ph <= 2'd0;
                        if (item == NI - 1) begin busy <= 1'b0; drops_since <= 0; end
                        item <= item + 1'b1;
                    end
                endcase
            end
        end
    end
endmodule
