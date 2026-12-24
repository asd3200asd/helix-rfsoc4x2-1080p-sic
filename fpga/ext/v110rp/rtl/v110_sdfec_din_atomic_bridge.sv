`timescale 1ns/1ps

// Pair the AMD SD-FEC DIN and DIN_WORDS channels without assuming that the
// upstream HLS block presents both channels in the same cycle.  The HLS block
// performs blocking writes (DIN followed by DIN_WORDS), so a combinational
// cross-ready scheme would deadlock.  Independent one-entry buffers allow the
// sequential HLS handshakes, while the SD-FEC sees one atomic paired transfer.

module v110_sdfec_din_atomic_bridge (
    input  wire         aclk,
    input  wire         aresetn,

    input  wire [127:0] s_din_tdata,
    input  wire         s_din_tvalid,
    output wire         s_din_tready,
    input  wire         s_din_tlast,

    input  wire [7:0]   s_words_tdata,
    input  wire         s_words_tvalid,
    output wire         s_words_tready,
    input  wire         s_words_tlast,

    output wire [127:0] m_din_tdata,
    output wire         m_din_tvalid,
    input  wire         m_din_tready,
    output wire         m_din_tlast,

    output wire [7:0]   m_words_tdata,
    output wire         m_words_tvalid,
    input  wire         m_words_tready,
    output wire         m_words_tlast,

    output reg  [7:0]   protocol_error,
    output reg  [31:0]  paired_transfer_count
);

    reg [127:0] din_data_q;
    reg         din_last_q;
    reg         din_full_q;
    reg [7:0]   words_data_q;
    reg         words_last_q;
    reg         words_full_q;

    wire pair_valid = din_full_q && words_full_q;
    wire pair_ready = m_din_tready && m_words_tready;
    wire pair_fire  = pair_valid && pair_ready;

    assign s_din_tready   = !din_full_q;
    assign s_words_tready = !words_full_q;

    assign m_din_tdata    = din_data_q;
    assign m_din_tlast    = din_last_q;
    assign m_din_tvalid   = pair_valid && m_words_tready;
    assign m_words_tdata  = words_data_q;
    assign m_words_tlast  = words_last_q;
    assign m_words_tvalid = pair_valid && m_din_tready;

    always @(posedge aclk) begin
        if (!aresetn) begin
            din_data_q            <= 128'd0;
            din_last_q            <= 1'b0;
            din_full_q            <= 1'b0;
            words_data_q          <= 8'd0;
            words_last_q          <= 1'b0;
            words_full_q          <= 1'b0;
            protocol_error        <= 8'd0;
            paired_transfer_count <= 32'd0;
        end else begin
            if (s_din_tvalid && s_din_tready) begin
                din_data_q <= s_din_tdata;
                din_last_q <= s_din_tlast;
                din_full_q <= 1'b1;
            end
            if (s_words_tvalid && s_words_tready) begin
                words_data_q <= s_words_tdata;
                words_last_q <= s_words_tlast;
                words_full_q <= 1'b1;
                if (s_words_tdata == 0 || s_words_tdata > 16)
                    protocol_error[1] <= 1'b1;
            end
            if (pair_fire) begin
                din_full_q            <= 1'b0;
                words_full_q          <= 1'b0;
                paired_transfer_count <= paired_transfer_count + 1'b1;
                if (din_last_q != words_last_q)
                    protocol_error[0] <= 1'b1;
            end
        end
    end

endmodule
