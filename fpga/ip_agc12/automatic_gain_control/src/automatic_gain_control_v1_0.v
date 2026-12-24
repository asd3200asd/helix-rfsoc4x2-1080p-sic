
`timescale 1 ns / 1 ps

	module automatic_gain_control_v1_0 #
	(
		// Parameters of Axi Slave Bus Interface S00_AXIS
		parameter integer AXIS_TDATA_WIDTH	= 32, //0.5 of full range
				// Parameters of Axi Slave Bus Interface S00_AXI
		parameter integer C_S00_AXI_DATA_WIDTH	= 32,
		parameter integer C_S00_AXI_ADDR_WIDTH	= 4
	)
	(
		// Ports of Axi Slave Bus Interface S00_AXIS
		input wire  aclk,
		input wire  aresetn,
		input wire  axi_resetn,
		
		
		input wire slot_finished,
		input wire slot_detected,
		
	    input wire [C_S00_AXI_ADDR_WIDTH-1 : 0] s00_axi_awaddr,
		input wire [2 : 0] s00_axi_awprot,
		input wire  s00_axi_awvalid,
		output wire  s00_axi_awready,
		input wire [C_S00_AXI_DATA_WIDTH-1 : 0] s00_axi_wdata,
		input wire [(C_S00_AXI_DATA_WIDTH/8)-1 : 0] s00_axi_wstrb,
		input wire  s00_axi_wvalid,
		output wire  s00_axi_wready,
		output wire [1 : 0] s00_axi_bresp,
		output wire  s00_axi_bvalid,
		input wire  s00_axi_bready,
		input wire [C_S00_AXI_ADDR_WIDTH-1 : 0] s00_axi_araddr,
		input wire [2 : 0] s00_axi_arprot,
		input wire  s00_axi_arvalid,
		output wire  s00_axi_arready,
		output wire [C_S00_AXI_DATA_WIDTH-1 : 0] s00_axi_rdata,
		output wire [1 : 0] s00_axi_rresp,
		output wire  s00_axi_rvalid,
		input wire  s00_axi_rready,
		
		output wire  s00_axis_tready,
		input wire  [AXIS_TDATA_WIDTH-1 : 0] s00_axis_tdata,
		input wire  s00_axis_tlast,
		input wire  s00_axis_tvalid,



		output wire  s01_axis_tready,
		input wire [AXIS_TDATA_WIDTH-1 : 0] s01_axis_tdata,
		input wire  s01_axis_tlast,
		input wire  s01_axis_tvalid,


		output wire  m00_axis_tvalid,
		output wire  [AXIS_TDATA_WIDTH-1 : 0] m00_axis_tdata,
		output wire  m00_axis_tlast,
		input wire  m00_axis_tready,


		output wire  m01_axis_tvalid,
		output wire [AXIS_TDATA_WIDTH-1 : 0] m01_axis_tdata,
		output wire  m01_axis_tlast,
		input wire  m01_axis_tready
	);
	
	// v1.2 (Claude 2026-11-17): manual gain.  control = slv_reg0:
	//   [31]    1 = gain applied, 0 = bypass (as before)
	//   [30]    1 = MANUAL: the gain is control[29:15] (unsigned Q7.8, 256 = x1, up to x127.99) and never changes by itself
	//           0 = automatic as in v1.1: gain = Vref / (64-sample mean of |I|+|Q|), limited to x7.996, tracking outside a slot,
	//               committed at slot_detected and held to slot_finished
	//   [14:0]  Vref (automatic mode)
	// Read-only: 0x4 = {level_avg[15:0], level_last[15:0]} (the 64-sample mean of |I|+|Q| at the INPUT, latched at each slot_detected;
	//            level_avg = mean over ~16 detections), 0x8 = {gain in use Q8.8 [15:0], slot_detected count [15:0]}.
	// The data path has one more register stage than v1.1 (product register before the saturation), bypass included.
	wire [23:0] agc_out;
	wire [16:0] level;
	reg signed [15:0] gain_b1;
	reg lock;
	reg [AXIS_TDATA_WIDTH-1:0] s00_axis_tdata_q, s00_axis_tdata_q2;
	reg [AXIS_TDATA_WIDTH-1:0] s01_axis_tdata_q, s01_axis_tdata_q2;
	reg s_axis_tvalid_q, s_axis_tvalid_q2;
	reg s_axis_tlast_q, s_axis_tlast_q2;
	reg m_axis_tvalid_q;
	reg m_axis_tlast_q;

	reg signed [15:0] data_out_1_I,data_out_0_I;
    reg signed [15:0] data_out_1_Q,data_out_0_Q;

    wire [31:0] control;
    wire manual = control[30];

    reg signed [31:0] prod_0, prod_1, prod_2, prod_3;
    wire downstream_ready;
    wire paired_input_valid;
    wire signed [11:0] limited_gain;

    reg slot_detected_q;
    reg [15:0] level_last;
    reg [19:0] level_acc;     // sum of ~16 detections (leaky)
    reg [15:0] slot_cnt;
    wire [15:0] level_sat = (level[16]) ? 16'hffff : level[15:0];

    // The divider output uses eight fractional bits.  A signed 12-bit Q4.8
    // value cannot represent +8.0: 12'h800 is -8.0.  Saturate at the largest
    // positive representable gain instead of wrapping the sign bit.
    assign limited_gain = (agc_out[22:8] >= 15'd8)
        ? 12'sh7ff
        : $signed(agc_out[11:0]);

    assign downstream_ready = m00_axis_tready && m01_axis_tready;
    assign paired_input_valid = s00_axis_tvalid && s01_axis_tvalid;
    assign s00_axis_tready = downstream_ready && s01_axis_tvalid;
    assign s01_axis_tready = downstream_ready && s00_axis_tvalid;

    function automatic signed [15:0] saturate_s24_to_s16;
        input signed [23:0] value;
        begin
            if (value > 24'sd32767)
                saturate_s24_to_s16 = 16'sh7fff;
            else if (value < -24'sd32768)
                saturate_s24_to_s16 = 16'sh8000;
            else
                saturate_s24_to_s16 = value[15:0];
        end
    endfunction

// Instantiation of Axi Bus Interface S00_AXI
	agc_S00_AXI # ( 
		.C_S_AXI_DATA_WIDTH(C_S00_AXI_DATA_WIDTH),
		.C_S_AXI_ADDR_WIDTH(C_S00_AXI_ADDR_WIDTH)
	) agc_S00_AXI_inst (
		.S_AXI_ACLK(aclk),
		
		.control(control),
		.status1({level_acc[19:4], level_last}),
		.status2({gain_b1, slot_cnt}),
		
		.S_AXI_ARESETN(axi_resetn),
		.S_AXI_AWADDR(s00_axi_awaddr),
		.S_AXI_AWPROT(s00_axi_awprot),
		.S_AXI_AWVALID(s00_axi_awvalid),
		.S_AXI_AWREADY(s00_axi_awready),
		.S_AXI_WDATA(s00_axi_wdata),
		.S_AXI_WSTRB(s00_axi_wstrb),
		.S_AXI_WVALID(s00_axi_wvalid),
		.S_AXI_WREADY(s00_axi_wready),
		.S_AXI_BRESP(s00_axi_bresp),
		.S_AXI_BVALID(s00_axi_bvalid),
		.S_AXI_BREADY(s00_axi_bready),
		.S_AXI_ARADDR(s00_axi_araddr),
		.S_AXI_ARPROT(s00_axi_arprot),
		.S_AXI_ARVALID(s00_axi_arvalid),
		.S_AXI_ARREADY(s00_axi_arready),
		.S_AXI_RDATA(s00_axi_rdata),
		.S_AXI_RRESP(s00_axi_rresp),
		.S_AXI_RVALID(s00_axi_rvalid),
		.S_AXI_RREADY(s00_axi_rready)
	);

    // Instantiate the AGC module -- This module uses 1 samples every 2 
    // Register both RFDC streams together before the AGC multiplier. This
    // removes the RFADC-to-DSP combinational timing path and preserves I/Q
    // alignment by adding exactly one sample of latency to both channels.
    always @(posedge aclk) begin
        if (!aresetn) begin
            s00_axis_tdata_q <= {AXIS_TDATA_WIDTH{1'b0}};
            s01_axis_tdata_q <= {AXIS_TDATA_WIDTH{1'b0}};
            s_axis_tvalid_q <= 1'b0;
            s_axis_tlast_q <= 1'b0;
        end else if (downstream_ready) begin
            s00_axis_tdata_q <= s00_axis_tdata;
            s01_axis_tdata_q <= s01_axis_tdata;
            s_axis_tvalid_q <= paired_input_valid;
            s_axis_tlast_q <= s00_axis_tlast || s01_axis_tlast;
        end
    end

    agc uut(
        .clk(aclk),
        .arst(aresetn),
        .sample_valid(s_axis_tvalid_q && downstream_ready),
        .data_in_I(s00_axis_tdata_q[15:0]),
        .data_in_Q(s01_axis_tdata_q[15:0]),
        .gain(agc_out),
        .level(level),
        .Vref(control[14:0])
    );

    always @(posedge aclk) begin
        if (!aresetn) begin
            gain_b1 <= 16'sd256;
        end
        else if (manual) begin
            gain_b1 <= {1'b0, control[29:15]};
        end
        else begin
            // Track before a slot, commit the current estimate at detection,
            // hold it through the slot, then resume tracking at slot end.
            if (!lock || slot_detected || slot_finished) begin
                gain_b1 <= {{4{limited_gain[11]}}, limited_gain};
            end
        end
    end

   always @(posedge aclk) begin
        if (!aresetn) begin
            lock <= 0;
        end
        else begin
            if (slot_detected) begin
                lock <= 1'b1;
            end else if (slot_finished) begin
                lock <= 1'b0;
            end
        end
    end

    // input level at each detection (for the host's gain choice in manual mode)
    always @(posedge aclk) begin
        if (!aresetn) begin
            slot_detected_q <= 1'b0; level_last <= 16'd0; level_acc <= 20'd0; slot_cnt <= 16'd0;
        end else begin
            slot_detected_q <= slot_detected;
            if (slot_detected && !slot_detected_q) begin
                level_last <= level_sat;
                level_acc <= level_acc - {4'd0, level_acc[19:4]} + {4'd0, level_sat};
                slot_cnt <= slot_cnt + 16'd1;
            end
        end
    end

    // stage 2: products (16 x Q8.8) and the delayed raw samples; stage 3: scale back, saturate
    always @(posedge aclk) begin
        if (!aresetn) begin
            prod_0 <= 32'sd0; prod_1 <= 32'sd0; prod_2 <= 32'sd0; prod_3 <= 32'sd0;
            s00_axis_tdata_q2 <= {AXIS_TDATA_WIDTH{1'b0}};
            s01_axis_tdata_q2 <= {AXIS_TDATA_WIDTH{1'b0}};
            s_axis_tvalid_q2 <= 1'b0;
            s_axis_tlast_q2 <= 1'b0;
        end
        else if (downstream_ready) begin
            prod_0 <= $signed(s00_axis_tdata_q[15:0])  * gain_b1;
            prod_1 <= $signed(s00_axis_tdata_q[31:16]) * gain_b1;
            prod_2 <= $signed(s01_axis_tdata_q[15:0])  * gain_b1;
            prod_3 <= $signed(s01_axis_tdata_q[31:16]) * gain_b1;
            s00_axis_tdata_q2 <= s00_axis_tdata_q;
            s01_axis_tdata_q2 <= s01_axis_tdata_q;
            s_axis_tvalid_q2 <= s_axis_tvalid_q;
            s_axis_tlast_q2 <= s_axis_tlast_q;
        end
    end

    always @(posedge aclk) begin
        if (!aresetn) begin 
            data_out_1_I <= 16'b0;
            data_out_1_Q <= 16'b0;
            data_out_0_I <= 16'b0;
            data_out_0_Q <= 16'b0;
            m_axis_tvalid_q <= 1'b0;
            m_axis_tlast_q <= 1'b0;
        end
        else if (downstream_ready) begin
            m_axis_tvalid_q <= s_axis_tvalid_q2;
            m_axis_tlast_q <= s_axis_tlast_q2;
            if (control[31]) begin
                data_out_0_I <= saturate_s24_to_s16(prod_0[31:8]);
                data_out_1_I <= saturate_s24_to_s16(prod_1[31:8]);
                data_out_0_Q <= saturate_s24_to_s16(prod_2[31:8]);
                data_out_1_Q <= saturate_s24_to_s16(prod_3[31:8]);
            end else begin 
                data_out_0_I <=s00_axis_tdata_q2[15:0];
                data_out_1_I <=s00_axis_tdata_q2[31:16];
                data_out_0_Q <=s01_axis_tdata_q2[15:0];
                data_out_1_Q <=s01_axis_tdata_q2[31:16];
            end
        end
    end

    assign m00_axis_tdata = {data_out_1_I, data_out_0_I};
    assign m01_axis_tdata = {data_out_1_Q, data_out_0_Q};
    assign m00_axis_tvalid = m_axis_tvalid_q;
    assign m01_axis_tvalid = m_axis_tvalid_q;
    assign m00_axis_tlast = m_axis_tlast_q;
    assign m01_axis_tlast = m_axis_tlast_q;
    
//        ila_0 ila (
//        .clk(aclk),
//        .probe0(s00_axis_tdata),
//        .probe1(m00_axis_tdata),
//        .probe2(lock),
//        .probe3(slot_finished),
//        .probe4(agc_out),
//        .probe5(gain_b1),
//        .probe6(data_out_0_I),
//        .probe7(control),
//        .probe8(mult_result_0),
//        .probe9(gain_b0),
//        .probe10(slot_detected)
//    );
    

	endmodule
