`timescale 1ns/1ps

// Profile-locked demapper selector.
//   Qm=2: original HELIX QPSK arithmetic with tail-safe AXI buffering.
//   Qm=4/6/8: unchanged HELIX M-QAM HLS path.
// The AXI-Lite interface always reaches the M-QAM IP so the existing PS ABI,
// readback, and profile-lineage guard remain unchanged.
module v119_helix_hybrid_demapper (
    input  wire [4:0]  s_axi_BUS_A_AWADDR,
    input  wire        s_axi_BUS_A_AWVALID,
    output wire        s_axi_BUS_A_AWREADY,
    input  wire [31:0] s_axi_BUS_A_WDATA,
    input  wire [3:0]  s_axi_BUS_A_WSTRB,
    input  wire        s_axi_BUS_A_WVALID,
    output wire        s_axi_BUS_A_WREADY,
    output wire [1:0]  s_axi_BUS_A_BRESP,
    output wire        s_axi_BUS_A_BVALID,
    input  wire        s_axi_BUS_A_BREADY,
    input  wire [4:0]  s_axi_BUS_A_ARADDR,
    input  wire        s_axi_BUS_A_ARVALID,
    output wire        s_axi_BUS_A_ARREADY,
    output wire [31:0] s_axi_BUS_A_RDATA,
    output wire [1:0]  s_axi_BUS_A_RRESP,
    output wire        s_axi_BUS_A_RVALID,
    input  wire        s_axi_BUS_A_RREADY,

    input  wire        clk_245p76,
    input  wire        resetn_245p76,
    input  wire [3:0]  mod_order,
    input  wire [4:0]  profile_id,

    input  wire        symbolsIn_I_TVALID,
    output wire        symbolsIn_I_TREADY,
    input  wire [31:0] symbolsIn_I_TDATA,
    input  wire        symbolsIn_I_TLAST,
    input  wire [3:0]  symbolsIn_I_TKEEP,
    input  wire        symbolsIn_Q_TVALID,
    output wire        symbolsIn_Q_TREADY,
    input  wire [31:0] symbolsIn_Q_TDATA,
    input  wire        symbolsIn_Q_TLAST,
    input  wire [3:0]  symbolsIn_Q_TKEEP,

    output wire        LLRout_I_TVALID,
    input  wire        LLRout_I_TREADY,
    output wire [31:0] LLRout_I_TDATA,
    output wire        LLRout_I_TLAST,
    output wire [3:0]  LLRout_I_TKEEP,
    output wire        LLRout_Q_TVALID,
    input  wire        LLRout_Q_TREADY,
    output wire [31:0] LLRout_Q_TDATA,
    output wire        LLRout_Q_TLAST,
    output wire [3:0]  LLRout_Q_TKEEP,

    output wire        triggerOut,
    output wire [5:0]  debugg,
    output wire        busyOut,
    output wire [7:0]  qpsk_protocol_error,
    output wire [31:0] qpsk_accepted_rows,
    output wire [31:0] qpsk_emitted_rows,
    output wire [31:0] qpsk_frame_count
);

    reg [3:0] active_mod_order;
    reg       mode_locked;
    reg       output_i_last_seen;
    reg       output_q_last_seen;
    reg [7:0] selector_error;
    wire [3:0] effective_mod_order = mode_locked ? active_mod_order : mod_order;
    wire select_qpsk = effective_mod_order == 4'd2;
    wire select_mqam = (effective_mod_order == 4'd4) ||
                       (effective_mod_order == 4'd6) ||
                       (effective_mod_order == 4'd8);

    wire mqam_i_ready;
    wire mqam_q_ready;
    wire mqam_i_valid;
    wire [31:0] mqam_i_data;
    wire mqam_i_last;
    wire [3:0] mqam_i_keep;
    wire mqam_q_valid;
    wire [31:0] mqam_q_data;
    wire mqam_q_last;
    wire [3:0] mqam_q_keep;
    wire mqam_trigger;
    wire [5:0] mqam_debug;
    wire mqam_busy;

    v110_helix_mqam_common_clock_wrapper u_mqam (
        .s_axi_BUS_A_AWADDR(s_axi_BUS_A_AWADDR),
        .s_axi_BUS_A_AWVALID(s_axi_BUS_A_AWVALID),
        .s_axi_BUS_A_AWREADY(s_axi_BUS_A_AWREADY),
        .s_axi_BUS_A_WDATA(s_axi_BUS_A_WDATA),
        .s_axi_BUS_A_WSTRB(s_axi_BUS_A_WSTRB),
        .s_axi_BUS_A_WVALID(s_axi_BUS_A_WVALID),
        .s_axi_BUS_A_WREADY(s_axi_BUS_A_WREADY),
        .s_axi_BUS_A_BRESP(s_axi_BUS_A_BRESP),
        .s_axi_BUS_A_BVALID(s_axi_BUS_A_BVALID),
        .s_axi_BUS_A_BREADY(s_axi_BUS_A_BREADY),
        .s_axi_BUS_A_ARADDR(s_axi_BUS_A_ARADDR),
        .s_axi_BUS_A_ARVALID(s_axi_BUS_A_ARVALID),
        .s_axi_BUS_A_ARREADY(s_axi_BUS_A_ARREADY),
        .s_axi_BUS_A_RDATA(s_axi_BUS_A_RDATA),
        .s_axi_BUS_A_RRESP(s_axi_BUS_A_RRESP),
        .s_axi_BUS_A_RVALID(s_axi_BUS_A_RVALID),
        .s_axi_BUS_A_RREADY(s_axi_BUS_A_RREADY),
        .clk_245p76(clk_245p76),
        .resetn_245p76(resetn_245p76),
        .symbolsIn_I_TVALID(symbolsIn_I_TVALID && select_mqam),
        .symbolsIn_I_TREADY(mqam_i_ready),
        .symbolsIn_I_TDATA(symbolsIn_I_TDATA),
        .symbolsIn_I_TLAST(symbolsIn_I_TLAST),
        .symbolsIn_I_TKEEP(symbolsIn_I_TKEEP),
        .symbolsIn_Q_TVALID(symbolsIn_Q_TVALID && select_mqam),
        .symbolsIn_Q_TREADY(mqam_q_ready),
        .symbolsIn_Q_TDATA(symbolsIn_Q_TDATA),
        .symbolsIn_Q_TLAST(symbolsIn_Q_TLAST),
        .symbolsIn_Q_TKEEP(symbolsIn_Q_TKEEP),
        .LLRout_I_TVALID(mqam_i_valid),
        .LLRout_I_TREADY(LLRout_I_TREADY && select_mqam),
        .LLRout_I_TDATA(mqam_i_data),
        .LLRout_I_TLAST(mqam_i_last),
        .LLRout_I_TKEEP(mqam_i_keep),
        .LLRout_Q_TVALID(mqam_q_valid),
        .LLRout_Q_TREADY(LLRout_Q_TREADY && select_mqam),
        .LLRout_Q_TDATA(mqam_q_data),
        .LLRout_Q_TLAST(mqam_q_last),
        .LLRout_Q_TKEEP(mqam_q_keep),
        .triggerOut(mqam_trigger),
        .debugg(mqam_debug),
        .busyOut(mqam_busy)
    );

    wire [7:0] qpsk_child_error;
    wire qpsk_i_ready;
    wire qpsk_q_ready;
    wire qpsk_i_valid;
    wire [31:0] qpsk_i_data;
    wire qpsk_i_last;
    wire [3:0] qpsk_i_keep;
    wire qpsk_q_valid;
    wire [31:0] qpsk_q_data;
    wire qpsk_q_last;
    wire [3:0] qpsk_q_keep;
    wire qpsk_trigger;
    wire qpsk_busy;

    v119_helix_qpsk_exact_axis u_qpsk (
        .aclk(clk_245p76), .aresetn(resetn_245p76),
        .enable(select_qpsk), .profile_id(profile_id),
        .symbols_i_tvalid(symbolsIn_I_TVALID),
        .symbols_i_tready(qpsk_i_ready), .symbols_i_tdata(symbolsIn_I_TDATA),
        .symbols_i_tlast(symbolsIn_I_TLAST), .symbols_i_tkeep(symbolsIn_I_TKEEP),
        .symbols_q_tvalid(symbolsIn_Q_TVALID),
        .symbols_q_tready(qpsk_q_ready), .symbols_q_tdata(symbolsIn_Q_TDATA),
        .symbols_q_tlast(symbolsIn_Q_TLAST), .symbols_q_tkeep(symbolsIn_Q_TKEEP),
        .llr_i_tvalid(qpsk_i_valid), .llr_i_tready(LLRout_I_TREADY && select_qpsk),
        .llr_i_tdata(qpsk_i_data), .llr_i_tlast(qpsk_i_last),
        .llr_i_tkeep(qpsk_i_keep), .llr_q_tvalid(qpsk_q_valid),
        .llr_q_tready(LLRout_Q_TREADY && select_qpsk),
        .llr_q_tdata(qpsk_q_data), .llr_q_tlast(qpsk_q_last),
        .llr_q_tkeep(qpsk_q_keep), .trigger_out(qpsk_trigger),
        .busy_out(qpsk_busy), .protocol_error(qpsk_child_error),
        .accepted_rows(qpsk_accepted_rows), .emitted_rows(qpsk_emitted_rows),
        .frame_count(qpsk_frame_count)
    );

    assign symbolsIn_I_TREADY = select_qpsk ? qpsk_i_ready :
                                (select_mqam ? mqam_i_ready : 1'b0);
    assign symbolsIn_Q_TREADY = select_qpsk ? qpsk_q_ready :
                                (select_mqam ? mqam_q_ready : 1'b0);
    assign LLRout_I_TVALID = select_qpsk ? qpsk_i_valid :
                             (select_mqam ? mqam_i_valid : 1'b0);
    assign LLRout_I_TDATA = select_qpsk ? qpsk_i_data : mqam_i_data;
    assign LLRout_I_TLAST = select_qpsk ? qpsk_i_last : mqam_i_last;
    assign LLRout_I_TKEEP = select_qpsk ? qpsk_i_keep : mqam_i_keep;
    assign LLRout_Q_TVALID = select_qpsk ? qpsk_q_valid :
                             (select_mqam ? mqam_q_valid : 1'b0);
    assign LLRout_Q_TDATA = select_qpsk ? qpsk_q_data : mqam_q_data;
    assign LLRout_Q_TLAST = select_qpsk ? qpsk_q_last : mqam_q_last;
    assign LLRout_Q_TKEEP = select_qpsk ? qpsk_q_keep : mqam_q_keep;
    assign triggerOut = select_qpsk ? qpsk_trigger :
                        (select_mqam ? mqam_trigger : 1'b0);
    assign qpsk_protocol_error = qpsk_child_error | selector_error;
    assign debugg = select_qpsk ? qpsk_protocol_error[5:0] : mqam_debug;
    assign busyOut = select_qpsk ? qpsk_busy :
                     (select_mqam ? mqam_busy : 1'b0);

    wire selected_input_fire = symbolsIn_I_TVALID && symbolsIn_Q_TVALID &&
                               symbolsIn_I_TREADY && symbolsIn_Q_TREADY;
    wire selected_i_last_fire = LLRout_I_TVALID && LLRout_I_TREADY &&
                                LLRout_I_TLAST;
    wire selected_q_last_fire = LLRout_Q_TVALID && LLRout_Q_TREADY &&
                                LLRout_Q_TLAST;
    wire selected_output_frame_done =
        (output_i_last_seen || selected_i_last_fire) &&
        (output_q_last_seen || selected_q_last_fire);
    always @(posedge clk_245p76) begin
        if (!resetn_245p76) begin
            active_mod_order <= 4'd0;
            mode_locked <= 1'b0;
            output_i_last_seen <= 1'b0;
            output_q_last_seen <= 1'b0;
            selector_error <= 8'd0;
        end else begin
            if (!mode_locked && selected_input_fire) begin
                active_mod_order <= mod_order;
                mode_locked <= 1'b1;
            end
            if (mode_locked && (mod_order != active_mod_order))
                selector_error[0] <= 1'b1;
            if ((symbolsIn_I_TVALID || symbolsIn_Q_TVALID) &&
                !(select_qpsk || select_mqam))
                selector_error[1] <= 1'b1;
            if (selected_i_last_fire)
                output_i_last_seen <= 1'b1;
            if (selected_q_last_fire)
                output_q_last_seen <= 1'b1;
            if (selected_output_frame_done) begin
                mode_locked <= 1'b0;
                output_i_last_seen <= 1'b0;
                output_q_last_seen <= 1'b0;
            end
        end
    end

endmodule
