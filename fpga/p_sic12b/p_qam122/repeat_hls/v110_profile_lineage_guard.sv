// Passive AXI-Lite configuration observer and fail-closed profile guard.
// Both HELIX M-QAM and v110 rate recovery expose their configuration at 0x10.
// This block reconstructs independent AW/W handshakes, maps profile_id to Qm,
// and only permits symbol traffic when both programmed values agree.

`timescale 1ns/1ps

module v110_profile_lineage_guard (
    input  wire        aclk,
    input  wire        aresetn,

    input  wire [4:0]  mqam_awaddr,
    input  wire        mqam_awvalid,
    input  wire        mqam_awready,
    input  wire [31:0] mqam_wdata,
    input  wire [3:0]  mqam_wstrb,
    input  wire        mqam_wvalid,
    input  wire        mqam_wready,

    input  wire [4:0]  rr_awaddr,
    input  wire        rr_awvalid,
    input  wire        rr_awready,
    input  wire [31:0] rr_wdata,
    input  wire [3:0]  rr_wstrb,
    input  wire        rr_wvalid,
    input  wire        rr_wready,

    input  wire        symbol_i_valid,
    input  wire        symbol_q_valid,
    input  wire        symbol_pair_fire,
    input  wire        symbol_pair_last,

    output wire        config_match,
    output reg  [3:0]  configured_qm,
    output reg  [4:0]  configured_profile,
    output reg  [7:0]  configuration_error,
    output reg  [31:0] config_epoch_count
);

    function automatic [3:0] profile_to_qm(input [4:0] profile_id);
        begin
            if ((profile_id == 5'd19 || profile_id == 5'd22 || profile_id == 5'd25)) profile_to_qm = 4'd4;
            else if ((profile_id == 5'd20 || profile_id == 5'd23 || profile_id == 5'd26)) profile_to_qm = 4'd6;
            else if ((profile_id == 5'd21 || profile_id == 5'd24 || profile_id == 5'd27)) profile_to_qm = 4'd8;
            else if (profile_id <= 5'd5 || profile_id == 5'd18)
                profile_to_qm = 4'd2;
            else if (profile_id <= 5'd9)
                profile_to_qm = 4'd4;
            else if (profile_id <= 5'd13)
                profile_to_qm = 4'd6;
            else if (profile_id <= 5'd17)
                profile_to_qm = 4'd8;
            else
                profile_to_qm = 4'd0;
        end
    endfunction

    reg mqam_aw_pending;
    reg [4:0] mqam_awaddr_pending;
    reg mqam_w_pending;
    reg [31:0] mqam_wdata_pending;
    reg [3:0] mqam_wstrb_pending;
    reg rr_aw_pending;
    reg [4:0] rr_awaddr_pending;
    reg rr_w_pending;
    reg [31:0] rr_wdata_pending;
    reg [3:0] rr_wstrb_pending;
    reg mqam_config_valid;
    reg rr_config_valid;
    reg in_frame;
    reg [3:0] frame_qm;
    reg [4:0] frame_profile;

    wire mqam_aw_fire = mqam_awvalid && mqam_awready;
    wire mqam_w_fire = mqam_wvalid && mqam_wready;
    wire mqam_commit = (mqam_aw_pending || mqam_aw_fire) &&
                       (mqam_w_pending || mqam_w_fire);
    wire [4:0] mqam_commit_addr = mqam_aw_pending ?
                                  mqam_awaddr_pending : mqam_awaddr;
    wire [31:0] mqam_commit_data = mqam_w_pending ?
                                   mqam_wdata_pending : mqam_wdata;
    wire [3:0] mqam_commit_strb = mqam_w_pending ?
                                  mqam_wstrb_pending : mqam_wstrb;

    wire rr_aw_fire = rr_awvalid && rr_awready;
    wire rr_w_fire = rr_wvalid && rr_wready;
    wire rr_commit = (rr_aw_pending || rr_aw_fire) &&
                     (rr_w_pending || rr_w_fire);
    wire [4:0] rr_commit_addr = rr_aw_pending ?
                                rr_awaddr_pending : rr_awaddr;
    wire [31:0] rr_commit_data = rr_w_pending ?
                                 rr_wdata_pending : rr_wdata;
    wire [3:0] rr_commit_strb = rr_w_pending ?
                                rr_wstrb_pending : rr_wstrb;

    wire [3:0] profile_qm = profile_to_qm(configured_profile);
    assign config_match = mqam_config_valid && rr_config_valid &&
                          (profile_qm != 0) &&
                          (configured_qm == profile_qm);

    always @(posedge aclk) begin
        if (!aresetn) begin
            mqam_aw_pending <= 1'b0;
            mqam_awaddr_pending <= 5'b0;
            mqam_w_pending <= 1'b0;
            mqam_wdata_pending <= 32'b0;
            mqam_wstrb_pending <= 4'b0;
            rr_aw_pending <= 1'b0;
            rr_awaddr_pending <= 5'b0;
            rr_w_pending <= 1'b0;
            rr_wdata_pending <= 32'b0;
            rr_wstrb_pending <= 4'b0;
            mqam_config_valid <= 1'b0;
            rr_config_valid <= 1'b0;
            configured_qm <= 4'b0;
            configured_profile <= 5'b0;
            configuration_error <= 8'b0;
            config_epoch_count <= 32'b0;
            in_frame <= 1'b0;
            frame_qm <= 4'b0;
            frame_profile <= 5'b0;
        end else begin
            if (mqam_commit) begin
                mqam_aw_pending <= 1'b0;
                mqam_w_pending <= 1'b0;
                if ((mqam_commit_addr == 5'h10) && mqam_commit_strb[0]) begin
                    configured_qm <= mqam_commit_data[3:0];
                    mqam_config_valid <= 1'b1;
                end
            end else begin
                if (mqam_aw_fire) begin
                    mqam_aw_pending <= 1'b1;
                    mqam_awaddr_pending <= mqam_awaddr;
                end
                if (mqam_w_fire) begin
                    mqam_w_pending <= 1'b1;
                    mqam_wdata_pending <= mqam_wdata;
                    mqam_wstrb_pending <= mqam_wstrb;
                end
            end

            if (rr_commit) begin
                rr_aw_pending <= 1'b0;
                rr_w_pending <= 1'b0;
                if ((rr_commit_addr == 5'h10) && rr_commit_strb[0]) begin
                    configured_profile <= rr_commit_data[4:0];
                    rr_config_valid <= 1'b1;
                end
            end else begin
                if (rr_aw_fire) begin
                    rr_aw_pending <= 1'b1;
                    rr_awaddr_pending <= rr_awaddr;
                end
                if (rr_w_fire) begin
                    rr_w_pending <= 1'b1;
                    rr_wdata_pending <= rr_wdata;
                    rr_wstrb_pending <= rr_wstrb;
                end
            end

            if (symbol_i_valid ^ symbol_q_valid)
                configuration_error[2] <= 1'b1;
            if (symbol_i_valid && symbol_q_valid && !config_match)
                configuration_error[0] <= 1'b1;
            if (in_frame && ((configured_qm != frame_qm) ||
                             (configured_profile != frame_profile)))
                configuration_error[1] <= 1'b1;

            if (symbol_pair_fire) begin
                if (!in_frame) begin
                    frame_qm <= configured_qm;
                    frame_profile <= configured_profile;
                    config_epoch_count <= config_epoch_count + 1'b1;
                end
                in_frame <= !symbol_pair_last;
            end
        end
    end

endmodule
