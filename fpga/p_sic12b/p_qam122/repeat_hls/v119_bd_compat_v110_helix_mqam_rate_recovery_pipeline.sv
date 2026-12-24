`timescale 1ns/1ps

// v119 observer-preserving HELIX hybrid receive-tail integration.
// Qm=2 uses original fixed-QPSK arithmetic; Qm=4/6/8 retain M-QAM.
//
// One 245.76 MHz clock drives the HELIX M-QAM demapper, the exact HELIX
// 16-bit-to-8-bit LLR quantizer/packer, and the generalized profile rate
// recovery.  The two AXI-Lite slave interfaces are intentionally exposed
// separately.  A production BD must place AXI Clock Converters between the
// PS clock domain and both slave interfaces and must program a matching
// demapper modulation order / rate-recovery profile before starting a frame.

module v110_helix_mqam_rate_recovery_pipeline (
    input  wire         clk_245p76,
    input  wire         resetn_245p76,

    input  wire [4:0]   mqam_axi_awaddr,
    input  wire         mqam_axi_awvalid,
    output wire         mqam_axi_awready,
    input  wire [31:0]  mqam_axi_wdata,
    input  wire [3:0]   mqam_axi_wstrb,
    input  wire         mqam_axi_wvalid,
    output wire         mqam_axi_wready,
    output wire [1:0]   mqam_axi_bresp,
    output wire         mqam_axi_bvalid,
    input  wire         mqam_axi_bready,
    input  wire [4:0]   mqam_axi_araddr,
    input  wire         mqam_axi_arvalid,
    output wire         mqam_axi_arready,
    output wire [31:0]  mqam_axi_rdata,
    output wire [1:0]   mqam_axi_rresp,
    output wire         mqam_axi_rvalid,
    input  wire         mqam_axi_rready,

    input  wire [4:0]   rr_axi_awaddr,
    input  wire         rr_axi_awvalid,
    output wire         rr_axi_awready,
    input  wire [31:0]  rr_axi_wdata,
    input  wire [3:0]   rr_axi_wstrb,
    input  wire         rr_axi_wvalid,
    output wire         rr_axi_wready,
    output wire [1:0]   rr_axi_bresp,
    output wire         rr_axi_bvalid,
    input  wire         rr_axi_bready,
    input  wire [4:0]   rr_axi_araddr,
    input  wire         rr_axi_arvalid,
    output wire         rr_axi_arready,
    output wire [31:0]  rr_axi_rdata,
    output wire [1:0]   rr_axi_rresp,
    output wire         rr_axi_rvalid,
    input  wire         rr_axi_rready,

    input  wire         symbols_i_tvalid,
    output wire         symbols_i_tready,
    input  wire [31:0]  symbols_i_tdata,
    input  wire         symbols_i_tlast,
    input  wire [3:0]   symbols_i_tkeep,
    input  wire         symbols_q_tvalid,
    output wire         symbols_q_tready,
    input  wire [31:0]  symbols_q_tdata,
    input  wire         symbols_q_tlast,
    input  wire [3:0]   symbols_q_tkeep,

    output wire [127:0] sdfec_din_tdata,
    output wire         sdfec_din_tvalid,
    input  wire         sdfec_din_tready,
    output wire [15:0]  sdfec_din_tkeep,
    output wire         sdfec_din_tlast,
    output wire [7:0]   sdfec_words_tdata,
    output wire         sdfec_words_tvalid,
    input  wire         sdfec_words_tready,
    output wire         sdfec_words_tlast,
    output wire [39:0]  sdfec_ctrl_tdata,
    output wire         sdfec_ctrl_tvalid,
    input  wire         sdfec_ctrl_tready,
    output wire         sdfec_ctrl_tlast,

    // Passive copies of transactions accepted by the functional path.  These
    // outputs have no ready input and therefore cannot add backpressure.
    output wire [31:0]  mon_llr_i_tdata,
    output wire [3:0]   mon_llr_i_tkeep,
    output wire         mon_llr_i_tvalid,
    output wire         mon_llr_i_tlast,
    output wire [31:0]  mon_llr_q_tdata,
    output wire [3:0]   mon_llr_q_tkeep,
    output wire         mon_llr_q_tvalid,
    output wire         mon_llr_q_tlast,
    output wire [63:0]  mon_packed_tdata,
    output wire [7:0]   mon_packed_tkeep,
    output wire         mon_packed_tvalid,
    output wire         mon_packed_tlast,
    output wire [127:0] mon_rr_tdata,
    output wire [15:0]  mon_rr_tkeep,
    output wire         mon_rr_tvalid,
    output wire         mon_rr_tlast,

    output wire [7:0]   lineage_error,
    output wire [31:0]  llr_input_rows,
    output wire [31:0]  llr_output_beats,
    output wire [31:0]  llr_output_count,
    output wire [31:0]  llr_frame_count,
    output wire         config_match,
    output wire [3:0]   configured_qm,
    output wire [4:0]   configured_profile,
    output wire [7:0]   configuration_error,
    output wire [31:0]  config_epoch_count,
    output wire         mqam_trigger,
    output wire [5:0]   mqam_debug,
    output wire         mqam_busy,
    output wire         rr_interrupt
);

    wire        llr_i_tvalid;
    wire        llr_i_tready;
    wire [31:0] llr_i_tdata;
    wire        llr_i_tlast;
    wire [3:0]  llr_i_tkeep;
    wire        llr_q_tvalid;
    wire        llr_q_tready;
    wire [31:0] llr_q_tdata;
    wire        llr_q_tlast;
    wire [3:0]  llr_q_tkeep;
    wire        packed_tvalid;
    wire        packed_tready;
    wire [63:0] packed_tdata;
    wire        packed_tlast;
    wire [7:0]  packed_tkeep;
    wire mqam_symbols_i_tready;
    wire mqam_symbols_q_tready;
    wire symbol_pair_fire;
    wire pair_present = symbols_i_tvalid && symbols_q_tvalid;
    wire ingress_pair_tready;
    wire buffered_pair_tvalid;
    wire buffered_pair_tready;
    wire [31:0] buffered_i_tdata;
    wire [31:0] buffered_q_tdata;
    wire [3:0] buffered_i_tkeep;
    wire [3:0] buffered_q_tkeep;
    wire buffered_i_tlast;
    wire buffered_q_tlast;
    wire ingress_overflow_error;
    wire limited_pair_tvalid;
    wire [31:0] limited_i_tdata;
    wire [31:0] limited_q_tdata;
    wire [3:0] limited_i_tkeep;
    wire [3:0] limited_q_tkeep;
    wire limited_i_tlast;
    wire limited_q_tlast;
    wire [7:0] symbol_limit_error;
    wire [7:0] llr_adapter_lineage_error;
    wire [7:0] qpsk_exact_error;
    wire [31:0] qpsk_exact_accepted_rows;
    wire [31:0] qpsk_exact_emitted_rows;
    wire [31:0] qpsk_exact_frame_count;

    assign mon_llr_i_tdata = llr_i_tdata;
    assign mon_llr_i_tkeep = llr_i_tkeep;
    assign mon_llr_i_tvalid = llr_i_tvalid && llr_i_tready;
    assign mon_llr_i_tlast = llr_i_tlast;
    assign mon_llr_q_tdata = llr_q_tdata;
    assign mon_llr_q_tkeep = llr_q_tkeep;
    assign mon_llr_q_tvalid = llr_q_tvalid && llr_q_tready;
    assign mon_llr_q_tlast = llr_q_tlast;
    assign mon_packed_tdata = packed_tdata;
    assign mon_packed_tkeep = packed_tkeep;
    assign mon_packed_tvalid = packed_tvalid && packed_tready;
    assign mon_packed_tlast = packed_tlast;
    assign mon_rr_tdata = sdfec_din_tdata;
    assign mon_rr_tkeep = sdfec_din_tkeep;
    assign mon_rr_tvalid = sdfec_din_tvalid && sdfec_din_tready;
    assign mon_rr_tlast = sdfec_din_tlast;

    assign symbols_i_tready = config_match && symbols_q_tvalid && ingress_pair_tready;
    assign symbols_q_tready = config_match && symbols_i_tvalid && ingress_pair_tready;
    assign symbol_pair_fire = limited_pair_tvalid &&
                              mqam_symbols_i_tready && mqam_symbols_q_tready;

    v110_profile_lineage_guard u_profile_guard (
        .aclk(clk_245p76),
        .aresetn(resetn_245p76),
        .mqam_awaddr(mqam_axi_awaddr),
        .mqam_awvalid(mqam_axi_awvalid),
        .mqam_awready(mqam_axi_awready),
        .mqam_wdata(mqam_axi_wdata),
        .mqam_wstrb(mqam_axi_wstrb),
        .mqam_wvalid(mqam_axi_wvalid),
        .mqam_wready(mqam_axi_wready),
        .rr_awaddr(rr_axi_awaddr),
        .rr_awvalid(rr_axi_awvalid),
        .rr_awready(rr_axi_awready),
        .rr_wdata(rr_axi_wdata),
        .rr_wstrb(rr_axi_wstrb),
        .rr_wvalid(rr_axi_wvalid),
        .rr_wready(rr_axi_wready),
        .symbol_i_valid(symbols_i_tvalid),
        .symbol_q_valid(symbols_q_tvalid),
        .symbol_pair_fire(symbol_pair_fire),
        .symbol_pair_last(limited_i_tlast && limited_q_tlast),
        .config_match(config_match),
        .configured_qm(configured_qm),
        .configured_profile(configured_profile),
        .configuration_error(configuration_error),
        .config_epoch_count(config_epoch_count)
    );

    // HELIX PTRS is a non-stallable producer.  High-order M-QAM demapping can
    // deassert ready for thousands of cycles, so the old two-row limiter queue
    // lost valid rows before TLAST.  Buffer an entire maximum-profile PTRS
    // frame before the limiter.  This keeps ready asserted throughout the
    // immutable upstream burst while preserving the exact paired I/Q lineage.
    v110_axis_iq_frame_buffer #(
        .FIFO_DEPTH(16384)
    ) u_ptrs_frame_buffer (
        .aclk(clk_245p76),
        .aresetn(resetn_245p76),
        .s_pair_tvalid(pair_present && config_match),
        .s_pair_tready(ingress_pair_tready),
        .s_i_tdata(symbols_i_tdata),
        .s_i_tkeep(symbols_i_tkeep),
        .s_i_tlast(symbols_i_tlast),
        .s_q_tdata(symbols_q_tdata),
        .s_q_tkeep(symbols_q_tkeep),
        .s_q_tlast(symbols_q_tlast),
        .m_pair_tvalid(buffered_pair_tvalid),
        .m_pair_tready(buffered_pair_tready),
        .m_i_tdata(buffered_i_tdata),
        .m_i_tkeep(buffered_i_tkeep),
        .m_i_tlast(buffered_i_tlast),
        .m_q_tdata(buffered_q_tdata),
        .m_q_tkeep(buffered_q_tkeep),
        .m_q_tlast(buffered_q_tlast),
        .overflow_error(ingress_overflow_error)
    );

    // The immutable HELIX PTRS block interleaves PTRS and scheduled PDSCH
    // symbols.  Compact only the PDSCH-valid symbols and synthesize the exact
    // profile TLAST before every monitored receive-tail stage.
    v110_profile_symbol_frame_limiter u_symbol_frame_limiter (
        .aclk(clk_245p76),
        .aresetn(resetn_245p76),
        .config_match(config_match),
        .profile_id(configured_profile),
        .s_pair_tvalid(buffered_pair_tvalid),
        .s_pair_tready(buffered_pair_tready),
        .s_i_tdata(buffered_i_tdata),
        .s_i_tkeep(buffered_i_tkeep),
        .s_i_tlast(buffered_i_tlast),
        .s_q_tdata(buffered_q_tdata),
        .s_q_tkeep(buffered_q_tkeep),
        .s_q_tlast(buffered_q_tlast),
        .m_pair_tvalid(limited_pair_tvalid),
        .m_pair_tready(mqam_symbols_i_tready && mqam_symbols_q_tready),
        .m_i_tdata(limited_i_tdata),
        .m_i_tkeep(limited_i_tkeep),
        .m_i_tlast(limited_i_tlast),
        .m_q_tdata(limited_q_tdata),
        .m_q_tkeep(limited_q_tkeep),
        .m_q_tlast(limited_q_tlast),
        .protocol_error(symbol_limit_error)
    );

    v119_helix_hybrid_demapper u_mqam (
        .s_axi_BUS_A_AWADDR(mqam_axi_awaddr),
        .s_axi_BUS_A_AWVALID(mqam_axi_awvalid),
        .s_axi_BUS_A_AWREADY(mqam_axi_awready),
        .s_axi_BUS_A_WDATA(mqam_axi_wdata),
        .s_axi_BUS_A_WSTRB(mqam_axi_wstrb),
        .s_axi_BUS_A_WVALID(mqam_axi_wvalid),
        .s_axi_BUS_A_WREADY(mqam_axi_wready),
        .s_axi_BUS_A_BRESP(mqam_axi_bresp),
        .s_axi_BUS_A_BVALID(mqam_axi_bvalid),
        .s_axi_BUS_A_BREADY(mqam_axi_bready),
        .s_axi_BUS_A_ARADDR(mqam_axi_araddr),
        .s_axi_BUS_A_ARVALID(mqam_axi_arvalid),
        .s_axi_BUS_A_ARREADY(mqam_axi_arready),
        .s_axi_BUS_A_RDATA(mqam_axi_rdata),
        .s_axi_BUS_A_RRESP(mqam_axi_rresp),
        .s_axi_BUS_A_RVALID(mqam_axi_rvalid),
        .s_axi_BUS_A_RREADY(mqam_axi_rready),
        .clk_245p76(clk_245p76),
        .resetn_245p76(resetn_245p76),
        .mod_order(configured_qm),
        .profile_id(configured_profile),
        .symbolsIn_I_TVALID(limited_pair_tvalid),
        .symbolsIn_I_TREADY(mqam_symbols_i_tready),
        .symbolsIn_I_TDATA(limited_i_tdata),
        .symbolsIn_I_TLAST(limited_i_tlast),
        .symbolsIn_I_TKEEP(limited_i_tkeep),
        .symbolsIn_Q_TVALID(limited_pair_tvalid),
        .symbolsIn_Q_TREADY(mqam_symbols_q_tready),
        .symbolsIn_Q_TDATA(limited_q_tdata),
        .symbolsIn_Q_TLAST(limited_q_tlast),
        .symbolsIn_Q_TKEEP(limited_q_tkeep),
        .LLRout_I_TVALID(llr_i_tvalid),
        .LLRout_I_TREADY(llr_i_tready),
        .LLRout_I_TDATA(llr_i_tdata),
        .LLRout_I_TLAST(llr_i_tlast),
        .LLRout_I_TKEEP(llr_i_tkeep),
        .LLRout_Q_TVALID(llr_q_tvalid),
        .LLRout_Q_TREADY(llr_q_tready),
        .LLRout_Q_TDATA(llr_q_tdata),
        .LLRout_Q_TLAST(llr_q_tlast),
        .LLRout_Q_TKEEP(llr_q_tkeep),
        .triggerOut(mqam_trigger),
        .debugg(mqam_debug),
        .busyOut(mqam_busy),
        .qpsk_protocol_error(qpsk_exact_error),
        .qpsk_accepted_rows(qpsk_exact_accepted_rows),
        .qpsk_emitted_rows(qpsk_exact_emitted_rows),
        .qpsk_frame_count(qpsk_exact_frame_count)
    );

    v110_helix_llr16_to_axis64 u_llr_adapter (
        .aclk(clk_245p76),
        .aresetn(resetn_245p76),
        .mod_order(configured_qm),
        .s_axis_i_tvalid(llr_i_tvalid),
        .s_axis_i_tready(llr_i_tready),
        .s_axis_i_tdata(llr_i_tdata),
        .s_axis_i_tlast(llr_i_tlast),
        .s_axis_i_tkeep(llr_i_tkeep),
        .s_axis_q_tvalid(llr_q_tvalid),
        .s_axis_q_tready(llr_q_tready),
        .s_axis_q_tdata(llr_q_tdata),
        .s_axis_q_tlast(llr_q_tlast),
        .s_axis_q_tkeep(llr_q_tkeep),
        .m_axis_tvalid(packed_tvalid),
        .m_axis_tready(packed_tready),
        .m_axis_tdata(packed_tdata),
        .m_axis_tlast(packed_tlast),
        .m_axis_tkeep(packed_tkeep),
        .lineage_error(llr_adapter_lineage_error),
        .input_row_count(llr_input_rows),
        .output_beat_count(llr_output_beats),
        .output_llr_count(llr_output_count),
        .frame_count(llr_frame_count)
    );

    assign lineage_error = llr_adapter_lineage_error |
                           symbol_limit_error |
                           qpsk_exact_error |
                           {7'd0, ingress_overflow_error};

    wire [39:0] rr_ctrl_data;
    assign sdfec_ctrl_tdata = (configured_profile >= 5'd19 && configured_profile <= 5'd27)
        ? {rr_ctrl_data[39:24], 6'd63, rr_ctrl_data[17:0]} : rr_ctrl_data;

    v110_profile_rate_recovery_ip u_rate_recovery (
        .ap_clk(clk_245p76),
        .ap_rst_n(resetn_245p76),
        .S_AXIS_LLR_TDATA(packed_tdata),
        .S_AXIS_LLR_TVALID(packed_tvalid),
        .S_AXIS_LLR_TREADY(packed_tready),
        .S_AXIS_LLR_TKEEP(packed_tkeep),
        .S_AXIS_LLR_TSTRB(packed_tkeep),
        .S_AXIS_LLR_TUSER(1'b0),
        .S_AXIS_LLR_TLAST(packed_tlast),
        .S_AXIS_LLR_TID(1'b0),
        .S_AXIS_LLR_TDEST(1'b0),
        .M_AXIS_DIN_TDATA(sdfec_din_tdata),
        .M_AXIS_DIN_TVALID(sdfec_din_tvalid),
        .M_AXIS_DIN_TREADY(sdfec_din_tready),
        .M_AXIS_DIN_TKEEP(sdfec_din_tkeep),
        .M_AXIS_DIN_TSTRB(),
        .M_AXIS_DIN_TUSER(),
        .M_AXIS_DIN_TLAST(sdfec_din_tlast),
        .M_AXIS_DIN_TID(),
        .M_AXIS_DIN_TDEST(),
        .M_AXIS_DIN_WORDS_TDATA(sdfec_words_tdata),
        .M_AXIS_DIN_WORDS_TVALID(sdfec_words_tvalid),
        .M_AXIS_DIN_WORDS_TREADY(sdfec_words_tready),
        .M_AXIS_DIN_WORDS_TKEEP(),
        .M_AXIS_DIN_WORDS_TSTRB(),
        .M_AXIS_DIN_WORDS_TUSER(),
        .M_AXIS_DIN_WORDS_TLAST(sdfec_words_tlast),
        .M_AXIS_DIN_WORDS_TID(),
        .M_AXIS_DIN_WORDS_TDEST(),
        .M_AXIS_CTRL_TDATA(rr_ctrl_data),
        .M_AXIS_CTRL_TVALID(sdfec_ctrl_tvalid),
        .M_AXIS_CTRL_TREADY(sdfec_ctrl_tready),
        .M_AXIS_CTRL_TKEEP(),
        .M_AXIS_CTRL_TSTRB(),
        .M_AXIS_CTRL_TUSER(),
        .M_AXIS_CTRL_TLAST(sdfec_ctrl_tlast),
        .M_AXIS_CTRL_TID(),
        .M_AXIS_CTRL_TDEST(),
        .s_axi_CTRL_AWVALID(rr_axi_awvalid),
        .s_axi_CTRL_AWREADY(rr_axi_awready),
        .s_axi_CTRL_AWADDR(rr_axi_awaddr),
        .s_axi_CTRL_WVALID(rr_axi_wvalid),
        .s_axi_CTRL_WREADY(rr_axi_wready),
        .s_axi_CTRL_WDATA(rr_axi_wdata),
        .s_axi_CTRL_WSTRB(rr_axi_wstrb),
        .s_axi_CTRL_ARVALID(rr_axi_arvalid),
        .s_axi_CTRL_ARREADY(rr_axi_arready),
        .s_axi_CTRL_ARADDR(rr_axi_araddr),
        .s_axi_CTRL_RVALID(rr_axi_rvalid),
        .s_axi_CTRL_RREADY(rr_axi_rready),
        .s_axi_CTRL_RDATA(rr_axi_rdata),
        .s_axi_CTRL_RRESP(rr_axi_rresp),
        .s_axi_CTRL_BVALID(rr_axi_bvalid),
        .s_axi_CTRL_BREADY(rr_axi_bready),
        .s_axi_CTRL_BRESP(rr_axi_bresp),
        .interrupt(rr_interrupt)
    );

endmodule

// Full-frame elastic storage for the paired HELIX PTRS I/Q streams.  The
// payload keeps both independent TLAST/TKEEP fields so a mismatch remains
// observable by the downstream lineage checks rather than being normalized.
module v110_axis_iq_frame_buffer #(
    parameter integer FIFO_DEPTH = 16384
) (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire        s_pair_tvalid,
    output wire        s_pair_tready,
    input  wire [31:0] s_i_tdata,
    input  wire [3:0]  s_i_tkeep,
    input  wire        s_i_tlast,
    input  wire [31:0] s_q_tdata,
    input  wire [3:0]  s_q_tkeep,
    input  wire        s_q_tlast,
    output wire        m_pair_tvalid,
    input  wire        m_pair_tready,
    output wire [31:0] m_i_tdata,
    output wire [3:0]  m_i_tkeep,
    output wire        m_i_tlast,
    output wire [31:0] m_q_tdata,
    output wire [3:0]  m_q_tkeep,
    output wire        m_q_tlast,
    output wire        overflow_error
);

    localparam integer PAYLOAD_WIDTH = 74;
    localparam integer COUNT_WIDTH = $clog2(FIFO_DEPTH) + 1;

    wire [PAYLOAD_WIDTH-1:0] fifo_din = {
        s_i_tlast,
        s_q_tlast,
        s_i_tkeep,
        s_q_tkeep,
        s_i_tdata,
        s_q_tdata
    };
    wire [PAYLOAD_WIDTH-1:0] fifo_dout;
    wire fifo_full;
    wire fifo_empty;
    wire fifo_overflow;
    wire fifo_underflow;
    wire fifo_wr_rst_busy;
    wire fifo_rd_rst_busy;
    reg overflow_sticky;

    assign s_pair_tready = aresetn && !fifo_wr_rst_busy && !fifo_full;
    assign m_pair_tvalid = aresetn && !fifo_rd_rst_busy && !fifo_empty;
    assign {
        m_i_tlast,
        m_q_tlast,
        m_i_tkeep,
        m_q_tkeep,
        m_i_tdata,
        m_q_tdata
    } = fifo_dout;
    assign overflow_error = overflow_sticky;

    always @(posedge aclk) begin
        if (!aresetn)
            overflow_sticky <= 1'b0;
        else if (fifo_overflow)
            overflow_sticky <= 1'b1;
    end

    xpm_fifo_sync #(
        .CASCADE_HEIGHT(0),
        .DOUT_RESET_VALUE("0"),
        .ECC_MODE("no_ecc"),
        .FIFO_MEMORY_TYPE("block"),
        .FIFO_READ_LATENCY(0),
        .FIFO_WRITE_DEPTH(FIFO_DEPTH),
        .FULL_RESET_VALUE(0),
        .PROG_EMPTY_THRESH(10),
        .PROG_FULL_THRESH(FIFO_DEPTH - 10),
        .RD_DATA_COUNT_WIDTH(COUNT_WIDTH),
        .READ_DATA_WIDTH(PAYLOAD_WIDTH),
        .READ_MODE("fwft"),
        .SIM_ASSERT_CHK(1),
        .USE_ADV_FEATURES("0000"),
        .WAKEUP_TIME(0),
        .WRITE_DATA_WIDTH(PAYLOAD_WIDTH),
        .WR_DATA_COUNT_WIDTH(COUNT_WIDTH)
    ) u_frame_fifo (
        .almost_empty(),
        .almost_full(),
        .data_valid(),
        .dbiterr(),
        .dout(fifo_dout),
        .empty(fifo_empty),
        .full(fifo_full),
        .overflow(fifo_overflow),
        .prog_empty(),
        .prog_full(),
        .rd_data_count(),
        .rd_rst_busy(fifo_rd_rst_busy),
        .sbiterr(),
        .underflow(fifo_underflow),
        .wr_ack(),
        .wr_data_count(),
        .wr_rst_busy(fifo_wr_rst_busy),
        .din(fifo_din),
        .injectdbiterr(1'b0),
        .injectsbiterr(1'b0),
        .rd_en(m_pair_tvalid && m_pair_tready),
        .rst(!aresetn),
        .sleep(1'b0),
        .wr_clk(aclk),
        .wr_en(s_pair_tvalid && s_pair_tready)
    );

endmodule

// Profile-aware replacement for the implicit valid-symbol filtering performed
// by the original HELIX QPSK demapper.  The immutable PTRS output interleaves
// PTRS and PDSCH: Q lane bits 0/16 are the per-symbol PDSCH-valid markers.  A
// row-count limiter is therefore incorrect because it retains PTRS symbols and
// drops later PDSCH symbols.  This block compacts only marked symbols, preserves
// their lane order, and synthesizes TLAST from the exact profile symbol count.
module v110_profile_symbol_frame_limiter (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire        config_match,
    input  wire [4:0]  profile_id,
    input  wire        s_pair_tvalid,
    output wire        s_pair_tready,
    input  wire [31:0] s_i_tdata,
    input  wire [3:0]  s_i_tkeep,
    input  wire        s_i_tlast,
    input  wire [31:0] s_q_tdata,
    input  wire [3:0]  s_q_tkeep,
    input  wire        s_q_tlast,
    output wire        m_pair_tvalid,
    input  wire        m_pair_tready,
    output wire [31:0] m_i_tdata,
    output wire [3:0]  m_i_tkeep,
    output wire        m_i_tlast,
    output wire [31:0] m_q_tdata,
    output wire [3:0]  m_q_tkeep,
    output wire        m_q_tlast,
    output reg  [7:0]  protocol_error
);

    function automatic [15:0] profile_symbols(input [4:0] id);
        begin
            case (id)
                5'd0:  profile_symbols = 16'd14830; // QPSK N_RE100
                5'd1:  profile_symbols = 16'd14937; // QPSK N_RE101
                5'd2:  profile_symbols = 16'd21548; // QPSK N_RE143
                5'd3:  profile_symbols = 16'd21867; // QPSK N_RE145
                5'd4:  profile_symbols = 16'd10527; // QPSK N_RE73
                5'd5:  profile_symbols = 16'd10838; // QPSK N_RE75
                5'd6, 5'd7:   profile_symbols = 16'd21867; // 16QAM N_RE145
                5'd8, 5'd9:   profile_symbols = 16'd10527; // 16QAM N_RE73
                5'd10, 5'd11: profile_symbols = 16'd21867; // 64QAM N_RE145
                5'd12, 5'd13: profile_symbols = 16'd10527; // 64QAM N_RE73
                5'd14, 5'd15: profile_symbols = 16'd21867; // 256QAM N_RE145
                5'd16, 5'd17: profile_symbols = 16'd10527; // 256QAM N_RE73
                5'd18: profile_symbols = 16'd5380;         // QPSK N_RE40/SCS30
                5'd19, 5'd20, 5'd21, 5'd22, 5'd23, 5'd24, 5'd25, 5'd26, 5'd27: profile_symbols = 16'd10527;
                default: profile_symbols = 16'd0;
            endcase
        end
    endfunction

    reg [15:0] remaining_symbols;
    reg [4:0] active_profile;
    reg [15:0] active_symbols;
    reg frame_active;
    reg source_done;
    reg output_done;

    // Compact the marked symbol stream with a one-symbol carry and a two-row
    // registered output queue.  This removes the former 16-bit counter /
    // dynamic-FIFO / downstream-ready combinational chain from s_pair_tready.
    // The queue also keeps AXI outputs stable for arbitrary backpressure.
    reg        carry_valid;
    reg [15:0] carry_i;
    reg [15:0] carry_q;
    reg [31:0] out0_i;
    reg [31:0] out0_q;
    reg        out0_last;
    reg [31:0] out1_i;
    reg [31:0] out1_q;
    reg        out1_last;
    reg [1:0]  out_count;

    // Latch the table lookup at the profile epoch boundary.  Keeping the wide
    // case mux out of the 245.76 MHz accepted/emitted counters removes an
    // otherwise 18-level profile-to-counter setup path.
    wire [15:0] expected_symbols = active_symbols;
    wire profile_valid = (profile_id == active_profile) &&
                         (active_symbols != 0);
    wire start_marker = s_i_tdata[0];
    wire lane0_valid = s_q_tdata[0];
    wire lane1_valid = s_q_tdata[16];
    wire [15:0] lane0_i = s_i_tdata[15:0];
    wire [15:0] lane0_q = s_q_tdata[15:0];
    wire [15:0] lane1_i = s_i_tdata[31:16];
    wire [15:0] lane1_q = s_q_tdata[31:16];

    wire seeking_frame = !frame_active;
    wire row_starts_frame = seeking_frame && start_marker;
    wire row_can_collect = (frame_active && (remaining_symbols != 0)) ||
                           row_starts_frame;
    wire [15:0] collect_remaining = row_starts_frame ? expected_symbols :
                                                    remaining_symbols;
    wire take_lane0 = row_can_collect && lane0_valid &&
                      (collect_remaining != 0);
    wire [15:0] remaining_after_lane0 = collect_remaining -
                                        (take_lane0 ? 16'd1 : 16'd0);
    wire take_lane1 = row_can_collect && lane1_valid &&
                      (remaining_after_lane0 != 0);
    wire [1:0] push_count = (take_lane0 ? 2'd1 : 2'd0) +
                            (take_lane1 ? 2'd1 : 2'd0);
    wire [15:0] remaining_after_collect = remaining_after_lane0 -
                                          (take_lane1 ? 16'd1 : 16'd0);
    wire row_has_symbol = take_lane0 || take_lane1;
    wire [15:0] first_i = take_lane0 ? lane0_i : lane1_i;
    wire [15:0] first_q = take_lane0 ? lane0_q : lane1_q;
    wire [15:0] second_i = lane1_i;
    wire [15:0] second_q = lane1_q;

    wire row_emits_pair = row_can_collect &&
                          ((carry_valid && row_has_symbol) ||
                           (!carry_valid && take_lane0 && take_lane1));
    wire carry_after_row = row_can_collect &&
                           (carry_valid ?
                            (row_has_symbol ? (take_lane0 && take_lane1) : 1'b1) :
                            (take_lane0 ^ take_lane1));
    wire [15:0] carry_i_after_row =
        carry_valid ?
            ((row_has_symbol && take_lane0 && take_lane1) ? second_i : carry_i) :
            (take_lane0 ? lane0_i : lane1_i);
    wire [15:0] carry_q_after_row =
        carry_valid ?
            ((row_has_symbol && take_lane0 && take_lane1) ? second_q : carry_q) :
            (take_lane0 ? lane0_q : lane1_q);
    wire [31:0] row_pair_i = carry_valid ? {first_i, carry_i} :
                                                     {second_i, first_i};
    wire [31:0] row_pair_q = carry_valid ? {first_q, carry_q} :
                                                     {second_q, first_q};
    wire row_pair_last = row_emits_pair &&
                         (remaining_after_collect == 0) &&
                         !carry_after_row;

    // Before a frame, discard stale rows until the unique HELIX trigger.  Once
    // the programmed symbol count is accepted, drain any remaining upstream
    // rows through TLAST without presenting them to the M-QAM demapper.  While
    // collecting, two registered output slots decouple upstream ready from the
    // downstream M-QAM ready path.
    assign s_pair_tready = config_match && profile_valid &&
                           !source_done &&
                           (seeking_frame ? 1'b1 :
                            ((remaining_symbols != 0) ?
                             (out_count < 2) : 1'b1));
    wire source_fire = s_pair_tvalid && s_pair_tready;
    wire collect_fire = source_fire && row_can_collect;
    wire source_last_fire = source_fire && s_i_tlast && s_q_tlast &&
                            (frame_active || row_starts_frame);

    // An odd final symbol is flushed on the following cycle.  Deferring that
    // flush guarantees that each source row creates at most one output row and
    // avoids a second wide queue insertion path on the critical clock.
    wire flush_single = frame_active && (remaining_symbols == 0) &&
                        carry_valid && (out_count < 2);
    wire row_push = collect_fire && row_emits_pair;
    wire push_event = flush_single || row_push;
    wire [31:0] push_i = flush_single ? {16'd0, carry_i} : row_pair_i;
    wire [31:0] push_q = flush_single ? {16'd0, carry_q} : row_pair_q;
    wire push_last = flush_single ? 1'b1 : row_pair_last;

    assign m_pair_tvalid = config_match && profile_valid && frame_active &&
                           (out_count != 0);
    assign m_i_tdata = out0_i;
    assign m_i_tkeep = 4'hf;
    assign m_i_tlast = out0_last;
    assign m_q_tdata = out0_q;
    assign m_q_tkeep = 4'hf;
    assign m_q_tlast = out0_last;
    wire output_fire = m_pair_tvalid && m_pair_tready;
    wire output_last_fire = output_fire && out0_last;
    wire frame_complete = frame_active &&
                          (source_done || source_last_fire) &&
                          (output_done || output_last_fire);

    always @(posedge aclk) begin
        if (!aresetn) begin
            remaining_symbols <= 16'd0;
            active_profile <= 5'h1f;
            active_symbols <= 16'd0;
            frame_active <= 1'b0;
            source_done <= 1'b0;
            output_done <= 1'b0;
            carry_valid <= 1'b0;
            carry_i <= 16'd0;
            carry_q <= 16'd0;
            out0_i <= 32'd0;
            out0_q <= 32'd0;
            out0_last <= 1'b0;
            out1_i <= 32'd0;
            out1_q <= 32'd0;
            out1_last <= 1'b0;
            out_count <= 2'd0;
            protocol_error <= 8'd0;
        end else begin
            if (!config_match || profile_id != active_profile) begin
                remaining_symbols <= 16'd0;
                frame_active <= 1'b0;
                source_done <= 1'b0;
                output_done <= 1'b0;
                carry_valid <= 1'b0;
                carry_i <= 16'd0;
                carry_q <= 16'd0;
                out0_i <= 32'd0;
                out0_q <= 32'd0;
                out0_last <= 1'b0;
                out1_i <= 32'd0;
                out1_q <= 32'd0;
                out1_last <= 1'b0;
                out_count <= 2'd0;
                active_profile <= profile_id;
                active_symbols <= profile_symbols(profile_id);
                if (config_match && (profile_symbols(profile_id) == 0))
                    protocol_error[7] <= 1'b1;
            end else begin
                // Two-entry registered row queue with simultaneous push/pop.
                case ({push_event, output_fire})
                    2'b10: begin
                        if (out_count == 0) begin
                            out0_i <= push_i;
                            out0_q <= push_q;
                            out0_last <= push_last;
                            out_count <= 2'd1;
                        end else if (out_count == 1) begin
                            out1_i <= push_i;
                            out1_q <= push_q;
                            out1_last <= push_last;
                            out_count <= 2'd2;
                        end else begin
                            protocol_error[0] <= 1'b1;
                        end
                    end
                    2'b01: begin
                        if (out_count == 2) begin
                            out0_i <= out1_i;
                            out0_q <= out1_q;
                            out0_last <= out1_last;
                            out1_i <= 32'd0;
                            out1_q <= 32'd0;
                            out1_last <= 1'b0;
                            out_count <= 2'd1;
                        end else begin
                            out0_i <= 32'd0;
                            out0_q <= 32'd0;
                            out0_last <= 1'b0;
                            out_count <= 2'd0;
                        end
                    end
                    2'b11: begin
                        if (out_count == 2) begin
                            out0_i <= out1_i;
                            out0_q <= out1_q;
                            out0_last <= out1_last;
                            out1_i <= push_i;
                            out1_q <= push_q;
                            out1_last <= push_last;
                        end else begin
                            out0_i <= push_i;
                            out0_q <= push_q;
                            out0_last <= push_last;
                            out_count <= 2'd1;
                        end
                    end
                    default: begin end
                endcase

                if (output_last_fire)
                    output_done <= 1'b1;

                if (collect_fire) begin
                    remaining_symbols <= remaining_after_collect;
                    carry_valid <= carry_after_row;
                    carry_i <= carry_i_after_row;
                    carry_q <= carry_q_after_row;
                    if (row_starts_frame) begin
                        frame_active <= 1'b1;
                        source_done <= 1'b0;
                        output_done <= 1'b0;
                    end
                end
                if (flush_single)
                    carry_valid <= 1'b0;

                if (source_fire && frame_active && start_marker)
                    protocol_error[2] <= 1'b1;
                if (source_fire && frame_active &&
                    (remaining_symbols == 0) &&
                    (lane0_valid || lane1_valid))
                    protocol_error[4] <= 1'b1;

                if (source_last_fire) begin
                    if (remaining_after_collect != 0) begin
                        // Fail closed on a truncated frame.  A receive epoch
                        // reset clears the downstream HLS state before retry.
                        protocol_error[5] <= 1'b1;
                        frame_active <= 1'b0;
                        source_done <= 1'b0;
                        output_done <= 1'b0;
                        remaining_symbols <= 16'd0;
                        carry_valid <= 1'b0;
                        out_count <= 2'd0;
                    end else begin
                        source_done <= 1'b1;
                    end
                end

                if (frame_complete) begin
                    frame_active <= 1'b0;
                    source_done <= 1'b0;
                    output_done <= 1'b0;
                    remaining_symbols <= 16'd0;
                    carry_valid <= 1'b0;
                    out_count <= 2'd0;
                end
            end

            if (s_pair_tvalid && (s_i_tlast ^ s_q_tlast))
                protocol_error[6] <= 1'b1;
            if (s_pair_tvalid && ((s_i_tkeep != s_q_tkeep) ||
                                  (s_i_tkeep != 4'hf)))
                protocol_error[1] <= 1'b1;
            if (config_match && (profile_id == active_profile) &&
                (active_symbols == 0))
                protocol_error[7] <= 1'b1;
        end
    end

endmodule
