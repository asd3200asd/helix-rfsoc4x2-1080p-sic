`timescale 1ns/1ps

// HELIX M-QAM LLR output adapter for the generalized v110 rate recovery.
//
// The immutable HELIX demapper emits four signed 16-bit LLR values per
// non-dummy output row through two 32-bit streams.  The proven HELIX LDPC
// wrapper converts each value with:
//
//     llr8 = resize(-signed(llr16(15 downto 10)), 8)
//
// This module preserves that exact quantization and the observed HELIX lane
// order I0,Q0,I1,Q1.  Qm=6 uses two output rows per symbol; only I0,Q0 are
// meaningful in the second row.  Rows are compacted into an 8-byte AXI4-
// Stream without inserting those two dummy 64-QAM lanes.
//
// The HELIX wrapper internally uses only LLRout_I_TREADY.  Therefore the two
// input streams are accepted atomically and both TREADY outputs are identical
// for a valid pair.  Metadata disagreements are fail-closed and reported by
// sticky error bits rather than silently corrupting LLR lineage.

module v110_helix_llr16_to_axis64 (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire [3:0]  mod_order,

    input  wire        s_axis_i_tvalid,
    output wire        s_axis_i_tready,
    input  wire [31:0] s_axis_i_tdata,
    input  wire        s_axis_i_tlast,
    input  wire [3:0]  s_axis_i_tkeep,

    input  wire        s_axis_q_tvalid,
    output wire        s_axis_q_tready,
    input  wire [31:0] s_axis_q_tdata,
    input  wire        s_axis_q_tlast,
    input  wire [3:0]  s_axis_q_tkeep,

    output wire        m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire [63:0] m_axis_tdata,
    output wire        m_axis_tlast,
    output wire [7:0]  m_axis_tkeep,

    output reg  [7:0]  lineage_error,
    output reg  [31:0] input_row_count,
    output reg  [31:0] output_beat_count,
    output reg  [31:0] output_llr_count,
    output reg  [31:0] frame_count
);

    function automatic [7:0] helix_llr16_to_sdfec8(input [15:0] value);
        reg signed [5:0] helix_top6;
        reg signed [7:0] extended;
        begin
            helix_top6 = value[15:10];
            extended = {{2{helix_top6[5]}}, helix_top6};
            helix_llr16_to_sdfec8 = (extended == -8'sd32) ? 8'd31 : -extended;
        end
    endfunction

    function automatic [3:0] popcount8(input [7:0] value);
        integer bit_index;
        begin
            popcount8 = 0;
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                popcount8 = popcount8 + value[bit_index];
        end
    endfunction

    wire [31:0] row_data = {
        helix_llr16_to_sdfec8(s_axis_q_tdata[31:16]),
        helix_llr16_to_sdfec8(s_axis_i_tdata[31:16]),
        helix_llr16_to_sdfec8(s_axis_q_tdata[15:0]),
        helix_llr16_to_sdfec8(s_axis_i_tdata[15:0])
    };

    wire mod_valid = (mod_order == 4'd2) || (mod_order == 4'd4) ||
                     (mod_order == 4'd6) || (mod_order == 4'd8);
    wire metadata_match = (s_axis_i_tlast == s_axis_q_tlast) &&
                          (s_axis_i_tkeep == s_axis_q_tkeep) &&
                          (s_axis_i_tkeep == 4'hf);

    reg        in_frame;
    reg [3:0]  frame_mod_order;
    reg        qm6_second_row;
    wire       frame_mod_match = !in_frame || (frame_mod_order == mod_order);
    wire       qm6_last_is_legal = (mod_order != 4'd6) || qm6_second_row ||
                                   !s_axis_i_tlast;

    reg [63:0] accumulator;
    reg [3:0]  accumulator_count;
    reg        flush_pending;

    reg        out_valid;
    reg [63:0] out_data;
    reg [7:0]  out_keep;
    reg        out_last;

    // A new row is intentionally not accepted while an output beat is live.
    // This keeps the atomic two-stream contract simple and deterministic.
    wire input_slot = !out_valid && !flush_pending;
    wire pair_legal = metadata_match && mod_valid && frame_mod_match &&
                      qm6_last_is_legal;
    wire pair_idle = !s_axis_i_tvalid && !s_axis_q_tvalid;
    wire pair_ready = input_slot && (pair_idle ||
                      (pair_legal && s_axis_i_tvalid && s_axis_q_tvalid));
    assign s_axis_i_tready = pair_ready;
    assign s_axis_q_tready = pair_ready;
    wire pair_fire = s_axis_i_tvalid && s_axis_i_tready &&
                     s_axis_q_tvalid && s_axis_q_tready;

    wire [2:0] row_byte_count =
        ((mod_order == 4'd6) && qm6_second_row) ? 3'd2 : 3'd4;

    reg [95:0] appended_data;
    reg [4:0]  appended_count;
    integer append_index;
    always @* begin
        appended_data = {32'b0, accumulator};
        appended_count = accumulator_count + row_byte_count;
        for (append_index = 0; append_index < 4; append_index = append_index + 1) begin
            if (append_index < row_byte_count)
                appended_data[8 * (accumulator_count + append_index) +: 8] =
                    row_data[8 * append_index +: 8];
        end
    end

    wire output_fire = out_valid && m_axis_tready;
    assign m_axis_tvalid = out_valid;
    assign m_axis_tdata  = out_data;
    assign m_axis_tkeep  = out_keep;
    assign m_axis_tlast  = out_last;

    always @(posedge aclk) begin
        if (!aresetn) begin
            lineage_error    <= 8'b0;
            input_row_count  <= 32'b0;
            output_beat_count <= 32'b0;
            output_llr_count <= 32'b0;
            frame_count      <= 32'b0;
            in_frame         <= 1'b0;
            frame_mod_order  <= 4'b0;
            qm6_second_row   <= 1'b0;
            accumulator      <= 64'b0;
            accumulator_count <= 4'b0;
            flush_pending    <= 1'b0;
            out_valid        <= 1'b0;
            out_data         <= 64'b0;
            out_keep         <= 8'b0;
            out_last         <= 1'b0;
        end else begin
            // Sticky diagnostics.  Bits are intentionally stable across
            // packet boundaries and clear only on the cold reset.
            if (s_axis_i_tvalid ^ s_axis_q_tvalid)
                lineage_error[0] <= 1'b1;
            if (s_axis_i_tvalid && s_axis_q_tvalid &&
                (s_axis_i_tlast != s_axis_q_tlast))
                lineage_error[1] <= 1'b1;
            if (s_axis_i_tvalid && s_axis_q_tvalid &&
                ((s_axis_i_tkeep != s_axis_q_tkeep) ||
                 (s_axis_i_tkeep != 4'hf)))
                lineage_error[2] <= 1'b1;
            if ((s_axis_i_tvalid || s_axis_q_tvalid) && !mod_valid)
                lineage_error[3] <= 1'b1;
            if (s_axis_i_tvalid && s_axis_q_tvalid &&
                (mod_order == 4'd6) && !qm6_second_row && s_axis_i_tlast)
                lineage_error[4] <= 1'b1;
            if (s_axis_i_tvalid && s_axis_q_tvalid && in_frame &&
                (frame_mod_order != mod_order))
                lineage_error[5] <= 1'b1;

            if (output_fire) begin
                output_beat_count <= output_beat_count + 1'b1;
                output_llr_count <= output_llr_count + popcount8(out_keep);
                if (out_last)
                    frame_count <= frame_count + 1'b1;

                if (flush_pending) begin
                    out_valid <= 1'b1;
                    out_data <= accumulator;
                    out_keep <= (8'h01 << accumulator_count) - 1'b1;
                    out_last <= 1'b1;
                    accumulator <= 64'b0;
                    accumulator_count <= 4'b0;
                    flush_pending <= 1'b0;
                end else begin
                    out_valid <= 1'b0;
                    out_data <= 64'b0;
                    out_keep <= 8'b0;
                    out_last <= 1'b0;
                end
            end

            if (pair_fire) begin
                input_row_count <= input_row_count + 1'b1;

                if (!in_frame) begin
                    in_frame <= !s_axis_i_tlast;
                    frame_mod_order <= mod_order;
                end else if (s_axis_i_tlast) begin
                    in_frame <= 1'b0;
                end

                if (mod_order == 4'd6)
                    qm6_second_row <= s_axis_i_tlast ? 1'b0 : !qm6_second_row;
                else
                    qm6_second_row <= 1'b0;

                if (appended_count >= 8) begin
                    out_valid <= 1'b1;
                    out_data <= appended_data[63:0];
                    out_keep <= 8'hff;
                    if (appended_count == 8) begin
                        accumulator <= 64'b0;
                        accumulator_count <= 4'b0;
                        out_last <= s_axis_i_tlast;
                        flush_pending <= 1'b0;
                    end else begin
                        accumulator <= {{32{1'b0}}, appended_data[95:64]};
                        accumulator_count <= appended_count - 8;
                        out_last <= 1'b0;
                        flush_pending <= s_axis_i_tlast;
                    end
                end else if (s_axis_i_tlast) begin
                    out_valid <= 1'b1;
                    out_data <= appended_data[63:0];
                    out_keep <= (8'h01 << appended_count) - 1'b1;
                    out_last <= 1'b1;
                    accumulator <= 64'b0;
                    accumulator_count <= 4'b0;
                    flush_pending <= 1'b0;
                end else begin
                    accumulator <= appended_data[63:0];
                    accumulator_count <= appended_count[3:0];
                end
            end
        end
    end

endmodule
