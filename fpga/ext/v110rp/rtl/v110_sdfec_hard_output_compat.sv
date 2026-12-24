`timescale 1ns/1ps

// Convert the AMD SD-FEC fixed eight-word DOUT transaction to the two 32-bit
// output streams consumed by the existing RFSoC receive packetizer/DMA path.
// SD-FEC TLAST marks each code block.  Legacy HELIX exposes TLAST only on the
// final code block of the selected profile, so this block preserves that ABI.

module v110_sdfec_hard_output_compat (
    input  wire         aclk,
    input  wire         aresetn,
    input  wire [4:0]   profile_id,

    input  wire [127:0] s_axis_tdata,
    input  wire         s_axis_tvalid,
    output wire         s_axis_tready,
    input  wire         s_axis_tlast,

    output wire [31:0]  m00_axis_tdata,
    output wire [3:0]   m00_axis_tkeep,
    output wire         m00_axis_tvalid,
    input  wire         m00_axis_tready,
    output wire         m00_axis_tlast,

    output wire [31:0]  m01_axis_tdata,
    output wire [3:0]   m01_axis_tkeep,
    output wire         m01_axis_tvalid,
    input  wire         m01_axis_tready,
    output wire         m01_axis_tlast,

    output reg  [7:0]   protocol_error,
    output reg  [31:0]  output_beat_count,
    output reg  [31:0]  output_frame_count
);

    reg [4:0] block_index;
    reg [4:0] code_blocks;
    reg       profile_valid;

    always @* begin
        profile_valid = 1'b1;
        case (profile_id)
            5'd0, 5'd1, 5'd4, 5'd5: code_blocks = 5'd2;
            5'd2, 5'd3, 5'd8:       code_blocks = 5'd3;
            5'd12:                   code_blocks = 5'd4;
            5'd9:                    code_blocks = 5'd5;
            5'd6, 5'd16:             code_blocks = 5'd6;
            5'd10, 5'd13:            code_blocks = 5'd8;
            5'd7, 5'd17:             code_blocks = 5'd10;
            5'd14:                   code_blocks = 5'd11;
            5'd11:                   code_blocks = 5'd15;
            5'd15:                   code_blocks = 5'd19;
            default: begin
                code_blocks  = 5'd0;
                profile_valid = 1'b0;
            end
        endcase
    end

    wire outputs_ready = m00_axis_tready && m01_axis_tready;
    wire final_block = profile_valid && (block_index == code_blocks - 1'b1);
    wire transfer = s_axis_tvalid && outputs_ready;

    assign s_axis_tready  = outputs_ready;
    assign m00_axis_tdata = s_axis_tdata[31:0];
    assign m01_axis_tdata = s_axis_tdata[63:32];
    assign m00_axis_tkeep = 4'hf;
    assign m01_axis_tkeep = 4'hf;
    assign m00_axis_tvalid = s_axis_tvalid && m01_axis_tready;
    assign m01_axis_tvalid = s_axis_tvalid && m00_axis_tready;
    assign m00_axis_tlast = s_axis_tlast && final_block;
    assign m01_axis_tlast = s_axis_tlast && final_block;

    always @(posedge aclk) begin
        if (!aresetn) begin
            block_index       <= 5'd0;
            protocol_error    <= 8'd0;
            output_beat_count <= 32'd0;
            output_frame_count <= 32'd0;
        end else begin
            if (s_axis_tvalid && !profile_valid)
                protocol_error[0] <= 1'b1;
            if (transfer) begin
                output_beat_count <= output_beat_count + 1'b1;
                if (s_axis_tlast) begin
                    if (!profile_valid) begin
                        block_index <= 5'd0;
                    end else if (final_block) begin
                        block_index        <= 5'd0;
                        output_frame_count <= output_frame_count + 1'b1;
                    end else begin
                        block_index <= block_index + 1'b1;
                    end
                end
            end
        end
    end

endmodule
