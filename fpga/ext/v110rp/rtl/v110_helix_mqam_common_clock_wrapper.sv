// HELIX M-QAM demapper integration wrapper for RFSoC4x2.
//
// The generated HELIX IP writes modOrder in ap_clk while its AXI-Lite
// handshake is clocked by AXIL_clk.  Driving those pins with unrelated clocks
// creates an unsafe multi-bit CDC.  This wrapper makes that relationship
// explicit: both interfaces inside the IP use the 245.76 MHz data clock.
// A system-level AXI Clock Converter must be placed between the PS AXI-Lite
// clock domain and s_axi_BUS_A when this wrapper is integrated into a BD.

module v110_helix_mqam_common_clock_wrapper (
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
    output wire        busyOut
);

    v110_helix_mqam_demapper u_helix_mqam_demapper (
        .s_axi_BUS_A_AWADDR  (s_axi_BUS_A_AWADDR),
        .s_axi_BUS_A_AWVALID (s_axi_BUS_A_AWVALID),
        .s_axi_BUS_A_AWREADY (s_axi_BUS_A_AWREADY),
        .s_axi_BUS_A_WDATA   (s_axi_BUS_A_WDATA),
        .s_axi_BUS_A_WSTRB   (s_axi_BUS_A_WSTRB),
        .s_axi_BUS_A_WVALID  (s_axi_BUS_A_WVALID),
        .s_axi_BUS_A_WREADY  (s_axi_BUS_A_WREADY),
        .s_axi_BUS_A_BRESP   (s_axi_BUS_A_BRESP),
        .s_axi_BUS_A_BVALID  (s_axi_BUS_A_BVALID),
        .s_axi_BUS_A_BREADY  (s_axi_BUS_A_BREADY),
        .s_axi_BUS_A_ARADDR  (s_axi_BUS_A_ARADDR),
        .s_axi_BUS_A_ARVALID (s_axi_BUS_A_ARVALID),
        .s_axi_BUS_A_ARREADY (s_axi_BUS_A_ARREADY),
        .s_axi_BUS_A_RDATA   (s_axi_BUS_A_RDATA),
        .s_axi_BUS_A_RRESP   (s_axi_BUS_A_RRESP),
        .s_axi_BUS_A_RVALID  (s_axi_BUS_A_RVALID),
        .s_axi_BUS_A_RREADY  (s_axi_BUS_A_RREADY),
        .ap_clk              (clk_245p76),
        .ap_rst_n            (resetn_245p76),
        .AXIL_clk            (clk_245p76),
        .AXIL_rst_n          (resetn_245p76),
        .symbolsIn_I_TVALID  (symbolsIn_I_TVALID),
        .symbolsIn_I_TREADY  (symbolsIn_I_TREADY),
        .symbolsIn_I_TDATA   (symbolsIn_I_TDATA),
        .symbolsIn_I_TLAST   (symbolsIn_I_TLAST),
        .symbolsIn_I_TKEEP   (symbolsIn_I_TKEEP),
        .symbolsIn_Q_TVALID  (symbolsIn_Q_TVALID),
        .symbolsIn_Q_TREADY  (symbolsIn_Q_TREADY),
        .symbolsIn_Q_TDATA   (symbolsIn_Q_TDATA),
        .symbolsIn_Q_TLAST   (symbolsIn_Q_TLAST),
        .symbolsIn_Q_TKEEP   (symbolsIn_Q_TKEEP),
        .LLRout_I_TVALID     (LLRout_I_TVALID),
        .LLRout_I_TREADY     (LLRout_I_TREADY),
        .LLRout_I_TDATA      (LLRout_I_TDATA),
        .LLRout_I_TLAST      (LLRout_I_TLAST),
        .LLRout_I_TKEEP      (LLRout_I_TKEEP),
        .LLRout_Q_TVALID     (LLRout_Q_TVALID),
        .LLRout_Q_TREADY     (LLRout_Q_TREADY),
        .LLRout_Q_TDATA      (LLRout_Q_TDATA),
        .LLRout_Q_TLAST      (LLRout_Q_TLAST),
        .LLRout_Q_TKEEP      (LLRout_Q_TKEEP),
        .triggerOut          (triggerOut),
        .debugg              (debugg),
        .busyOut             (busyOut)
    );

endmodule
