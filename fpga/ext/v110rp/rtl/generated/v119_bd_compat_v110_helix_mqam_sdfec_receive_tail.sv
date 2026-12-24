`timescale 1ns/1ps

// v119 observer-preserving complete isolated receive tail:
// HELIX M-QAM demapper -> exact LLR quantizer/packer -> profile-aware rate
// recovery -> AMD SD-FEC -> legacy dual-32-bit packetizer/DMA ABI.

module v110_helix_mqam_sdfec_receive_tail (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk_245p76 CLK",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME clk_245p76, ASSOCIATED_BUSIF MQAM_AXI:RR_AXI:SYMBOLS_I:SYMBOLS_Q:MON_LLR_I:MON_LLR_Q:MON_PACKED:MON_RR_DIN:M00_AXIS:M01_AXIS:sdfec_status, ASSOCIATED_RESET resetn_245p76, FREQ_HZ 245760000" *)
    input  wire         clk_245p76,
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 core_clk_614p4 CLK",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME core_clk_614p4, FREQ_HZ 614400000" *)
    input  wire         core_clk_614p4,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 resetn_245p76 RST",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME resetn_245p76, POLARITY ACTIVE_LOW" *)
    input  wire         resetn_245p76,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI AWADDR",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME MQAM_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 5" *)
    input  wire [4:0]   mqam_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI AWVALID" *)
    input  wire         mqam_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI AWREADY" *)
    output wire         mqam_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI WDATA" *)
    input  wire [31:0]  mqam_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI WSTRB" *)
    input  wire [3:0]   mqam_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI WVALID" *)
    input  wire         mqam_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI WREADY" *)
    output wire         mqam_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI BRESP" *)
    output wire [1:0]   mqam_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI BVALID" *)
    output wire         mqam_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI BREADY" *)
    input  wire         mqam_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI ARADDR" *)
    input  wire [4:0]   mqam_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI ARVALID" *)
    input  wire         mqam_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI ARREADY" *)
    output wire         mqam_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI RDATA" *)
    output wire [31:0]  mqam_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI RRESP" *)
    output wire [1:0]   mqam_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI RVALID" *)
    output wire         mqam_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 MQAM_AXI RREADY" *)
    input  wire         mqam_axi_rready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI AWADDR",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME RR_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 5" *)
    input  wire [4:0]   rr_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI AWVALID" *)
    input  wire         rr_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI AWREADY" *)
    output wire         rr_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI WDATA" *)
    input  wire [31:0]  rr_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI WSTRB" *)
    input  wire [3:0]   rr_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI WVALID" *)
    input  wire         rr_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI WREADY" *)
    output wire         rr_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI BRESP" *)
    output wire [1:0]   rr_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI BVALID" *)
    output wire         rr_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI BREADY" *)
    input  wire         rr_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI ARADDR" *)
    input  wire [4:0]   rr_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI ARVALID" *)
    input  wire         rr_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI ARREADY" *)
    output wire         rr_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI RDATA" *)
    output wire [31:0]  rr_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI RRESP" *)
    output wire [1:0]   rr_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI RVALID" *)
    output wire         rr_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 RR_AXI RREADY" *)
    input  wire         rr_axi_rready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_I TVALID" *)
    input  wire         symbols_i_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_I TREADY" *)
    output wire         symbols_i_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_I TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME SYMBOLS_I, TDATA_NUM_BYTES 4, HAS_TKEEP 1, HAS_TLAST 1" *)
    input  wire [31:0]  symbols_i_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_I TLAST" *)
    input  wire         symbols_i_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_I TKEEP" *)
    input  wire [3:0]   symbols_i_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_Q TVALID" *)
    input  wire         symbols_q_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_Q TREADY" *)
    output wire         symbols_q_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_Q TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME SYMBOLS_Q, TDATA_NUM_BYTES 4, HAS_TKEEP 1, HAS_TLAST 1" *)
    input  wire [31:0]  symbols_q_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_Q TLAST" *)
    input  wire         symbols_q_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 SYMBOLS_Q TKEEP" *)
    input  wire [3:0]   symbols_q_tkeep,

    // Debug-only passive transaction copies.  TVALID is asserted only for a
    // beat accepted by the functional receive tail.  The monitor TREADY pins
    // are observed solely to make the duplicate AXIS interfaces well formed;
    // they are never used to control the functional path.
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_I TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME MON_LLR_I, TDATA_NUM_BYTES 4, HAS_TKEEP 1, HAS_TLAST 1" *)
    output wire [31:0]  mon_llr_i_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_I TKEEP" *)
    output wire [3:0]   mon_llr_i_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_I TVALID" *)
    output wire         mon_llr_i_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_I TREADY" *)
    input  wire         mon_llr_i_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_I TLAST" *)
    output wire         mon_llr_i_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_Q TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME MON_LLR_Q, TDATA_NUM_BYTES 4, HAS_TKEEP 1, HAS_TLAST 1" *)
    output wire [31:0]  mon_llr_q_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_Q TKEEP" *)
    output wire [3:0]   mon_llr_q_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_Q TVALID" *)
    output wire         mon_llr_q_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_Q TREADY" *)
    input  wire         mon_llr_q_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_LLR_Q TLAST" *)
    output wire         mon_llr_q_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_PACKED TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME MON_PACKED, TDATA_NUM_BYTES 8, HAS_TKEEP 1, HAS_TLAST 1" *)
    output wire [63:0]  mon_packed_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_PACKED TKEEP" *)
    output wire [7:0]   mon_packed_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_PACKED TVALID" *)
    output wire         mon_packed_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_PACKED TREADY" *)
    input  wire         mon_packed_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_PACKED TLAST" *)
    output wire         mon_packed_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_RR_DIN TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME MON_RR_DIN, TDATA_NUM_BYTES 16, HAS_TKEEP 1, HAS_TLAST 1" *)
    output wire [127:0] mon_rr_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_RR_DIN TKEEP" *)
    output wire [15:0]  mon_rr_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_RR_DIN TVALID" *)
    output wire         mon_rr_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_RR_DIN TREADY" *)
    input  wire         mon_rr_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 MON_RR_DIN TLAST" *)
    output wire         mon_rr_tlast,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M00_AXIS TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M00_AXIS, TDATA_NUM_BYTES 4, HAS_TKEEP 1, HAS_TLAST 1" *)
    output wire [31:0]  m00_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M00_AXIS TKEEP" *)
    output wire [3:0]   m00_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M00_AXIS TVALID" *)
    output wire         m00_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M00_AXIS TREADY" *)
    input  wire         m00_axis_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M00_AXIS TLAST" *)
    output wire         m00_axis_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M01_AXIS TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M01_AXIS, TDATA_NUM_BYTES 4, HAS_TKEEP 1, HAS_TLAST 1" *)
    output wire [31:0]  m01_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M01_AXIS TKEEP" *)
    output wire [3:0]   m01_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M01_AXIS TVALID" *)
    output wire         m01_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M01_AXIS TREADY" *)
    input  wire         m01_axis_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M01_AXIS TLAST" *)
    output wire         m01_axis_tlast,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 sdfec_status TDATA",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME sdfec_status, TDATA_NUM_BYTES 5, HAS_TKEEP 0, HAS_TLAST 0" *)
    output wire [39:0]  sdfec_status_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 sdfec_status TVALID" *)
    output wire         sdfec_status_tvalid,
    output wire         sdfec_configured,
    output wire [7:0]   init_error,
    output wire [7:0]   din_protocol_error,
    output wire [7:0]   dout_protocol_error,
    output wire [31:0]  din_pair_count,
    output wire [31:0]  hard_output_beat_count,
    output wire [31:0]  hard_output_frame_count,
    output wire         hard_output_frame_pulse,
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
    output wire         rr_interrupt,
    output wire         sdfec_interrupt
);

    // The production BD may assert reset asynchronously.  Only this two-flop
    // chain sees that asynchronous assertion; every custom 245.76 MHz block
    // below receives a reset that deasserts synchronously.  The AMD SD-FEC
    // still performs its documented internal synchronization into core_clk.
    (* ASYNC_REG = "TRUE" *) reg [1:0] resetn_sync_pipe;
    always @(posedge clk_245p76 or negedge resetn_245p76) begin
        if (!resetn_245p76)
            resetn_sync_pipe <= 2'b00;
        else
            resetn_sync_pipe <= {resetn_sync_pipe[0], 1'b1};
    end
    wire resetn_data = resetn_sync_pipe[1];

    wire pipeline_i_ready;
    wire pipeline_q_ready;
    assign symbols_i_tready = sdfec_configured && pipeline_i_ready;
    assign symbols_q_tready = sdfec_configured && pipeline_q_ready;

    wire [127:0] rr_din_tdata;
    wire rr_din_tvalid;
    wire rr_din_tready;
    wire rr_din_tlast;
    wire [15:0] rr_din_tkeep;
    wire [7:0] rr_words_tdata;
    wire rr_words_tvalid;
    wire rr_words_tready;
    wire rr_words_tlast;
    wire [39:0] rr_ctrl_tdata;
    wire rr_ctrl_tvalid;
    wire rr_ctrl_tready;
    wire rr_ctrl_tlast;

    v110_helix_mqam_rate_recovery_pipeline u_pipeline (
        .clk_245p76(clk_245p76), .resetn_245p76(resetn_data),
        .mqam_axi_awaddr(mqam_axi_awaddr), .mqam_axi_awvalid(mqam_axi_awvalid),
        .mqam_axi_awready(mqam_axi_awready), .mqam_axi_wdata(mqam_axi_wdata),
        .mqam_axi_wstrb(mqam_axi_wstrb), .mqam_axi_wvalid(mqam_axi_wvalid),
        .mqam_axi_wready(mqam_axi_wready), .mqam_axi_bresp(mqam_axi_bresp),
        .mqam_axi_bvalid(mqam_axi_bvalid), .mqam_axi_bready(mqam_axi_bready),
        .mqam_axi_araddr(mqam_axi_araddr), .mqam_axi_arvalid(mqam_axi_arvalid),
        .mqam_axi_arready(mqam_axi_arready), .mqam_axi_rdata(mqam_axi_rdata),
        .mqam_axi_rresp(mqam_axi_rresp), .mqam_axi_rvalid(mqam_axi_rvalid),
        .mqam_axi_rready(mqam_axi_rready),
        .rr_axi_awaddr(rr_axi_awaddr), .rr_axi_awvalid(rr_axi_awvalid),
        .rr_axi_awready(rr_axi_awready), .rr_axi_wdata(rr_axi_wdata),
        .rr_axi_wstrb(rr_axi_wstrb), .rr_axi_wvalid(rr_axi_wvalid),
        .rr_axi_wready(rr_axi_wready), .rr_axi_bresp(rr_axi_bresp),
        .rr_axi_bvalid(rr_axi_bvalid), .rr_axi_bready(rr_axi_bready),
        .rr_axi_araddr(rr_axi_araddr), .rr_axi_arvalid(rr_axi_arvalid),
        .rr_axi_arready(rr_axi_arready), .rr_axi_rdata(rr_axi_rdata),
        .rr_axi_rresp(rr_axi_rresp), .rr_axi_rvalid(rr_axi_rvalid),
        .rr_axi_rready(rr_axi_rready),
        .symbols_i_tvalid(symbols_i_tvalid && sdfec_configured),
        .symbols_i_tready(pipeline_i_ready), .symbols_i_tdata(symbols_i_tdata),
        .symbols_i_tlast(symbols_i_tlast), .symbols_i_tkeep(symbols_i_tkeep),
        .symbols_q_tvalid(symbols_q_tvalid && sdfec_configured),
        .symbols_q_tready(pipeline_q_ready), .symbols_q_tdata(symbols_q_tdata),
        .symbols_q_tlast(symbols_q_tlast), .symbols_q_tkeep(symbols_q_tkeep),
        .sdfec_din_tdata(rr_din_tdata), .sdfec_din_tvalid(rr_din_tvalid),
        .sdfec_din_tready(rr_din_tready), .sdfec_din_tkeep(rr_din_tkeep),
        .sdfec_din_tlast(rr_din_tlast),
        .sdfec_words_tdata(rr_words_tdata), .sdfec_words_tvalid(rr_words_tvalid),
        .sdfec_words_tready(rr_words_tready), .sdfec_words_tlast(rr_words_tlast),
        .sdfec_ctrl_tdata(rr_ctrl_tdata), .sdfec_ctrl_tvalid(rr_ctrl_tvalid),
        .sdfec_ctrl_tready(rr_ctrl_tready), .sdfec_ctrl_tlast(rr_ctrl_tlast),
        .mon_llr_i_tdata(mon_llr_i_tdata), .mon_llr_i_tkeep(mon_llr_i_tkeep),
        .mon_llr_i_tvalid(mon_llr_i_tvalid), .mon_llr_i_tlast(mon_llr_i_tlast),
        .mon_llr_q_tdata(mon_llr_q_tdata), .mon_llr_q_tkeep(mon_llr_q_tkeep),
        .mon_llr_q_tvalid(mon_llr_q_tvalid), .mon_llr_q_tlast(mon_llr_q_tlast),
        .mon_packed_tdata(mon_packed_tdata), .mon_packed_tkeep(mon_packed_tkeep),
        .mon_packed_tvalid(mon_packed_tvalid), .mon_packed_tlast(mon_packed_tlast),
        .mon_rr_tdata(mon_rr_tdata), .mon_rr_tkeep(mon_rr_tkeep),
        .mon_rr_tvalid(mon_rr_tvalid), .mon_rr_tlast(mon_rr_tlast),
        .lineage_error(lineage_error), .llr_input_rows(llr_input_rows),
        .llr_output_beats(llr_output_beats), .llr_output_count(llr_output_count),
        .llr_frame_count(llr_frame_count), .config_match(config_match),
        .configured_qm(configured_qm), .configured_profile(configured_profile),
        .configuration_error(configuration_error),
        .config_epoch_count(config_epoch_count), .mqam_trigger(mqam_trigger),
        .mqam_debug(mqam_debug), .mqam_busy(mqam_busy),
        .rr_interrupt(rr_interrupt)
    );

    v110_sdfec_endpoint u_endpoint (
        .clk_245p76(clk_245p76), .core_clk_614p4(core_clk_614p4),
        .resetn_245p76(resetn_data), .profile_id(configured_profile),
        .rr_din_tdata(rr_din_tdata), .rr_din_tvalid(rr_din_tvalid),
        .rr_din_tready(rr_din_tready), .rr_din_tlast(rr_din_tlast),
        .rr_words_tdata(rr_words_tdata), .rr_words_tvalid(rr_words_tvalid),
        .rr_words_tready(rr_words_tready), .rr_words_tlast(rr_words_tlast),
        .rr_ctrl_tdata(rr_ctrl_tdata), .rr_ctrl_tvalid(rr_ctrl_tvalid),
        .rr_ctrl_tready(rr_ctrl_tready),
        .m00_axis_tdata(m00_axis_tdata), .m00_axis_tkeep(m00_axis_tkeep),
        .m00_axis_tvalid(m00_axis_tvalid), .m00_axis_tready(m00_axis_tready),
        .m00_axis_tlast(m00_axis_tlast), .m01_axis_tdata(m01_axis_tdata),
        .m01_axis_tkeep(m01_axis_tkeep), .m01_axis_tvalid(m01_axis_tvalid),
        .m01_axis_tready(m01_axis_tready), .m01_axis_tlast(m01_axis_tlast),
        .status_tdata(sdfec_status_tdata), .status_tvalid(sdfec_status_tvalid),
        .sdfec_configured(sdfec_configured), .init_error(init_error),
        .din_protocol_error(din_protocol_error),
        .dout_protocol_error(dout_protocol_error), .din_pair_count(din_pair_count),
        .hard_output_beat_count(hard_output_beat_count),
        .hard_output_frame_count(hard_output_frame_count),
        .sdfec_interrupt(sdfec_interrupt)
    );

    // Compatibility event for the legacy RX hierarchy.  Count a frame only
    // when both 32-bit halves of the hard-output word are atomically accepted.
    assign hard_output_frame_pulse =
        m00_axis_tvalid && m00_axis_tready && m00_axis_tlast &&
        m01_axis_tvalid && m01_axis_tready && m01_axis_tlast;

    // The HLS oracle always emits full 128-bit DIN transactions in this
    // profile set.  Preserve the signal as an observer assertion point.
    wire unused_rr_contract = &rr_din_tkeep && rr_ctrl_tlast;
    wire unused_monitor_ready_contract = mon_llr_i_tready &&
        mon_llr_q_tready && mon_packed_tready && mon_rr_tready;

endmodule
