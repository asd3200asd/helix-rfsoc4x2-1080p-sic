`timescale 1ns/1ps
// ============================================================================
// obs_collect -- merges N tap record streams into one AXI-Stream (to AXI DMA
// S2MM).  Observer side only: back-pressure from the DMA fills this FIFO, then
// the taps' 2-entry buffers, then the taps drop+count.  Nothing here connects
// to a functional link.
//   * round-robin over taps
//   * m_tlast every PKT records; if a packet is open and the FIFO has been
//     empty for FLUSH cycles, a pad record (bid=8'hFF) closes the packet so the
//     DMA transfer completes.
//   * sic10b timing fix (2026-11-18): the selected record is registered (wr_v/wr_a/wr_d) and written to the
//     BRAM one cycle later; wp = reserved pointer (full), wc = committed pointer (empty), so a read never
//     targets the slot being written and the pad logic never runs while a write is in flight.
// ============================================================================
module obs_collect #(
    parameter integer N     = 4,
    parameter integer AW    = 9,        // FIFO depth 2^AW records
    parameter integer PKT   = 32,
    parameter integer FLUSH = 4096
)(
    input  wire             clk,
    input  wire             obs_rstn,
    input  wire [N-1:0]     rec_valid,
    input  wire [N*256-1:0] rec_data,
    output reg  [N-1:0]     rec_ready,
    output reg  [255:0]     m_tdata,
    output reg              m_tvalid,
    input  wire             m_tready,
    output reg              m_tlast,
    output reg  [31:0]      n_in,
    output reg  [31:0]      n_out,
    output wire [AW:0]      level
);
    localparam integer D = (1 << AW);
    (* ram_style = "block" *) reg [255:0] mem [0:D-1];
    reg [AW:0] wp, wc, rp;         // wp: reserved (accepted), wc: committed (written to mem)
    reg          wr_v;
    reg [AW-1:0] wr_a;
    reg [255:0]  wr_d;
    assign level = wp - rp;
    wire full  = (level == D[AW:0]);
    wire empty = (wc == rp);       // committed data only
    wire idle  = empty && !wr_v;   // nothing stored and nothing in flight

    // ---- round-robin pick ----
    reg [7:0] ptr;
    reg [7:0] sel; reg hit;
    integer k, idx;
    always @(*) begin
        hit = 1'b0; sel = 8'd0; rec_ready = {N{1'b0}};
        for (k = 0; k < N; k = k + 1) begin
            idx = (ptr + k) % N;
            if (!hit && rec_valid[idx]) begin hit = 1'b1; sel = idx[7:0]; end
        end
        if (hit && !full) rec_ready[sel] = 1'b1;
    end

    // ---- pad / flush ----
    reg [15:0] pkt_cnt;      // records already sent in the open packet
    reg [31:0] idle_cnt;
    wire want_pad = (pkt_cnt != 16'd0) && idle && !hit && (idle_cnt >= FLUSH) && !m_tvalid;
    wire [255:0] pad_rec = {224'd0, 8'h01, 8'h00, 8'h00, 8'hFF};

    wire load = (!m_tvalid || m_tready) && !empty;

    // BRAM write port: registered address/data, no reset (write gated by wr_v)
    always @(posedge clk) begin
        if (wr_v) mem[wr_a] <= wr_d;
    end

    always @(posedge clk) begin
        if (!obs_rstn) begin
            wp <= 0; wc <= 0; wr_v <= 1'b0; rp <= 0; ptr <= 0; m_tvalid <= 1'b0; m_tlast <= 1'b0;
            n_in <= 0; n_out <= 0; pkt_cnt <= 0; idle_cnt <= 0;
        end else begin
            wr_v <= hit && !full;
            if (wr_v) wc <= wc + 1'b1;
            if (hit && !full) begin
                wr_a <= wp[AW-1:0];
                wr_d <= rec_data[256*sel +: 256];
                wp <= wp + 1'b1;
                n_in <= n_in + 32'd1;
                ptr <= (sel + 8'd1) % N;
            end
            if (m_tvalid && m_tready) begin
                n_out <= n_out + 32'd1;
                pkt_cnt <= m_tlast ? 16'd0 : pkt_cnt + 16'd1;
            end
            if (load) begin
                m_tdata  <= mem[rp[AW-1:0]];
                m_tvalid <= 1'b1;
                m_tlast  <= ((m_tvalid && m_tready) ? (m_tlast ? 16'd0 : pkt_cnt + 16'd1) : pkt_cnt) == PKT - 1;
                rp <= rp + 1'b1;
            end else if (want_pad) begin
                m_tdata <= pad_rec; m_tvalid <= 1'b1; m_tlast <= 1'b1;
            end else if (m_tvalid && m_tready) begin
                m_tvalid <= 1'b0; m_tlast <= 1'b0;
            end
            if (idle && !hit && !m_tvalid) idle_cnt <= idle_cnt + 32'd1;
            else idle_cnt <= 0;
        end
    end
endmodule
