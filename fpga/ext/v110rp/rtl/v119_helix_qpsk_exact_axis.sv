`timescale 1ns/1ps

// Backpressure-safe AXI4-Stream shell around the isolated HELIX QPSK
// demapper arithmetic.  The child `demapper_top` is the source-hash-locked
// v108i tail-safe derivative of original HELIX 170abd8; this shell does not
// alter its numeric outputs.  It only throttles accepted dense symbol rows,
// buffers the non-stallable child output, and checks frame/profile metadata.
module v119_helix_qpsk_exact_axis #(
    parameter integer FIFO_DEPTH = 64,
    parameter integer PIPELINE_RESERVE = 8
) (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire        enable,
    input  wire [4:0]  profile_id,

    input  wire        symbols_i_tvalid,
    output wire        symbols_i_tready,
    input  wire [31:0] symbols_i_tdata,
    input  wire        symbols_i_tlast,
    input  wire [3:0]  symbols_i_tkeep,
    input  wire        symbols_q_tvalid,
    output wire        symbols_q_tready,
    input  wire [31:0] symbols_q_tdata,
    input  wire        symbols_q_tlast,
    input  wire [3:0]  symbols_q_tkeep,

    output wire        llr_i_tvalid,
    input  wire        llr_i_tready,
    output wire [31:0] llr_i_tdata,
    output wire        llr_i_tlast,
    output wire [3:0]  llr_i_tkeep,
    output wire        llr_q_tvalid,
    input  wire        llr_q_tready,
    output wire [31:0] llr_q_tdata,
    output wire        llr_q_tlast,
    output wire [3:0]  llr_q_tkeep,

    output wire        trigger_out,
    output wire        busy_out,
    output reg  [7:0]  protocol_error,
    output reg  [31:0] accepted_rows,
    output reg  [31:0] emitted_rows,
    output reg  [31:0] frame_count
);

    function automatic [15:0] profile_symbols(input [4:0] id);
        begin
            case (id)
                5'd0:  profile_symbols = 16'd14830;
                5'd1:  profile_symbols = 16'd14937;
                5'd2:  profile_symbols = 16'd21548;
                5'd3:  profile_symbols = 16'd21867;
                5'd4:  profile_symbols = 16'd10527;
                5'd5:  profile_symbols = 16'd10838;
                5'd18: profile_symbols = 16'd5380;
                default: profile_symbols = 16'd0;
            endcase
        end
    endfunction

    localparam integer PTR_WIDTH = $clog2(FIFO_DEPTH);
    localparam integer COUNT_WIDTH = $clog2(FIFO_DEPTH + 1);
    initial begin
        if (FIFO_DEPTH < PIPELINE_RESERVE + 4)
            $error("v119 QPSK FIFO_DEPTH is too small for the pipeline reserve");
        if ((FIFO_DEPTH & (FIFO_DEPTH - 1)) != 0)
            $error("v119 QPSK FIFO_DEPTH must be a power of two");
    end

    wire [15:0] selected_symbols = profile_symbols(profile_id);
    wire [13:0] selected_rows = (selected_symbols + 1'b1) >> 1;
    wire selected_profile_valid = selected_symbols != 0;
    reg  [15:0] frame_symbols;
    reg  [13:0] frame_rows;
    reg  [13:0] input_row_index;
    reg         frame_active;
    reg         input_done;

    wire pair_present = symbols_i_tvalid && symbols_q_tvalid;
    wire metadata_match = (symbols_i_tlast == symbols_q_tlast) &&
                          (symbols_i_tkeep == symbols_q_tkeep) &&
                          (symbols_i_tkeep == 4'hf);

    reg [72:0] fifo_mem [0:FIFO_DEPTH-1];
    reg [PTR_WIDTH-1:0] fifo_write_ptr;
    reg [PTR_WIDTH-1:0] fifo_read_ptr;
    reg [COUNT_WIDTH-1:0] fifo_count;
    reg                   head_i_consumed;
    reg                   head_q_consumed;
    wire fifo_has_reserve = fifo_count <= FIFO_DEPTH - PIPELINE_RESERVE;
    wire pair_ready = enable && selected_profile_valid && !input_done &&
                      metadata_match && fifo_has_reserve && pair_present;
    assign symbols_i_tready = pair_ready;
    assign symbols_q_tready = pair_ready;
    wire input_fire = pair_ready && pair_present;
    wire frame_start = input_fire && !frame_active;
    assign trigger_out = frame_start;

    // NumBLK must stay constant while the original child is active.  The
    // profile lookup is used on the start edge; the latched value is used for
    // the rest of the frame.
    wire [13:0] demap_num_blocks = frame_active ? frame_rows : selected_rows;
    wire [31:0] demap_i;
    wire [31:0] demap_q;
    wire [1:0]  demap_valid;
    wire        demap_trigger;
    wire        demap_last;

    demapper_top u_helix_qpsk (
        .clk(aclk),
        .rstn(aresetn),
        .triggerIn(symbols_i_tdata[0]),
        .dataIn_re(symbols_i_tdata),
        .dataIn_im(symbols_q_tdata),
        .validIn(input_fire),
        .NumBLK(demap_num_blocks),
        .triggerOut(demap_trigger),
        .lastOut(demap_last),
        .dataOut_re(demap_i),
        .dataOut_im(demap_q),
        .validOut(demap_valid)
    );

    wire demap_output_valid = |demap_valid;
    wire [31:0] wrapped_i = {
        demap_i[31:17], demap_trigger, demap_i[15:1], demap_trigger
    };
    wire [31:0] wrapped_q = {
        demap_q[31:17], demap_valid[1], demap_q[15:1], demap_valid[0]
    };
    wire fifo_push = demap_output_valid;
    wire [72:0] fifo_head = fifo_mem[fifo_read_ptr];
    wire llr_i_fire = llr_i_tvalid && llr_i_tready;
    wire llr_q_fire = llr_q_tvalid && llr_q_tready;
    wire fifo_pop = (fifo_count != 0) &&
                    (head_i_consumed || llr_i_fire) &&
                    (head_q_consumed || llr_q_fire);

    // The two AXI streams may apply backpressure independently.  Once one
    // lane accepts the current row, suppress that lane until the peer accepts
    // the same row; only then advance the shared FIFO head.  This preserves
    // one-to-one I/Q pairing without making TVALID combinationally depend on
    // the peer TREADY.
    assign llr_i_tvalid = (fifo_count != 0) && !head_i_consumed;
    assign llr_q_tvalid = (fifo_count != 0) && !head_q_consumed;
    assign llr_i_tdata = fifo_head[31:0];
    assign llr_q_tdata = fifo_head[63:32];
    assign llr_i_tkeep = fifo_head[67:64];
    assign llr_q_tkeep = fifo_head[71:68];
    assign llr_i_tlast = fifo_head[72];
    assign llr_q_tlast = fifo_head[72];
    assign busy_out = frame_active || input_done || (fifo_count != 0);

    always @(posedge aclk) begin
        if (!aresetn) begin
            frame_symbols <= 16'd0;
            frame_rows <= 14'd0;
            input_row_index <= 14'd0;
            frame_active <= 1'b0;
            input_done <= 1'b0;
            fifo_write_ptr <= {PTR_WIDTH{1'b0}};
            fifo_read_ptr <= {PTR_WIDTH{1'b0}};
            fifo_count <= {COUNT_WIDTH{1'b0}};
            head_i_consumed <= 1'b0;
            head_q_consumed <= 1'b0;
            protocol_error <= 8'd0;
            accepted_rows <= 32'd0;
            emitted_rows <= 32'd0;
            frame_count <= 32'd0;
        end else begin
            if ((symbols_i_tvalid ^ symbols_q_tvalid) && enable)
                protocol_error[0] <= 1'b1;
            if (pair_present && enable && !metadata_match)
                protocol_error[1] <= 1'b1;
            if (pair_present && enable && !selected_profile_valid)
                protocol_error[2] <= 1'b1;
            if (input_fire && !frame_active && !symbols_i_tdata[0])
                protocol_error[3] <= 1'b1;
            if (input_fire && frame_active && symbols_i_tdata[0])
                protocol_error[4] <= 1'b1;

            if (input_fire) begin
                accepted_rows <= accepted_rows + 1'b1;
                if (!frame_active) begin
                    frame_symbols <= selected_symbols;
                    frame_rows <= selected_rows;
                    input_row_index <= 14'd1;
                    frame_active <= 1'b1;
                end else begin
                    input_row_index <= input_row_index + 1'b1;
                end

                if (symbols_i_tlast != (input_row_index == selected_rows - 1'b1))
                    protocol_error[5] <= 1'b1;
                if (!symbols_q_tdata[0] ||
                    (symbols_q_tdata[16] !=
                     ((input_row_index != selected_rows - 1'b1) || !selected_symbols[0])))
                    protocol_error[6] <= 1'b1;
                if (symbols_i_tlast)
                    input_done <= 1'b1;
            end

            if (fifo_push) begin
                if (fifo_count == FIFO_DEPTH)
                    protocol_error[7] <= 1'b1;
                else begin
                    fifo_mem[fifo_write_ptr] <= {
                        demap_last, 4'hf, 4'hf, wrapped_q, wrapped_i
                    };
                    fifo_write_ptr <= fifo_write_ptr + 1'b1;
                end
                if (demap_last) begin
                    if (!input_done)
                        protocol_error[5] <= 1'b1;
                    frame_active <= 1'b0;
                    input_done <= 1'b0;
                    input_row_index <= 14'd0;
                end
            end else if (demap_last) begin
                protocol_error[7] <= 1'b1;
            end

            if (fifo_pop) begin
                fifo_read_ptr <= fifo_read_ptr + 1'b1;
                emitted_rows <= emitted_rows + 1'b1;
                head_i_consumed <= 1'b0;
                head_q_consumed <= 1'b0;
                if (fifo_head[72])
                    frame_count <= frame_count + 1'b1;
            end else begin
                if (llr_i_fire)
                    head_i_consumed <= 1'b1;
                if (llr_q_fire)
                    head_q_consumed <= 1'b1;
            end

            case ({fifo_push && (fifo_count != FIFO_DEPTH), fifo_pop})
                2'b10: fifo_count <= fifo_count + 1'b1;
                2'b01: fifo_count <= fifo_count - 1'b1;
                default: begin end
            endcase
        end
    end

    // Keep the fixed source's numeric lineage explicit for implementation
    // and lint reports; these values are otherwise observed through outputs.
    wire unused_frame_contract = frame_symbols[0] ^ frame_rows[0];

endmodule
