
wire kernel_monitor_reset;
wire kernel_monitor_clock;
wire kernel_monitor_report;
assign kernel_monitor_reset = ~ap_rst_n;
assign kernel_monitor_clock = ap_clk;
assign kernel_monitor_report = 1'b0;
wire [8:0] axis_block_sigs;
wire [6:0] inst_idle_sigs;
wire [0:0] inst_block_sigs;
wire kernel_block;

assign axis_block_sigs[0] = ~s_axis_TDATA_blk_n;
assign axis_block_sigs[1] = ~m_axis_TDATA_blk_n;
assign axis_block_sigs[2] = ~grp_ldpc_tx_enc_Pipeline_BYPASS_fu_1265.s_axis_TDATA_blk_n;
assign axis_block_sigs[3] = ~grp_ldpc_tx_enc_Pipeline_BYPASS_fu_1265.m_axis_TDATA_blk_n;
assign axis_block_sigs[4] = ~grp_ldpc_tx_enc_Pipeline_FILL_fu_1286.s_axis_TDATA_blk_n;
assign axis_block_sigs[5] = ~grp_ldpc_tx_enc_Pipeline_PAD_fu_1316.m_axis_TDATA_blk_n;
assign axis_block_sigs[6] = ~grp_ldpc_tx_enc_Pipeline_OUT_fu_1421.m_axis_TDATA_blk_n;
assign axis_block_sigs[7] = ~grp_ldpc_tx_enc_Pipeline_FLUSH_fu_1484.m_axis_TDATA_blk_n;
assign axis_block_sigs[8] = ~grp_ldpc_tx_enc_Pipeline_DRAIN_fu_1499.s_axis_TDATA_blk_n;

assign inst_block_sigs[0] = 1'b0;

assign inst_idle_sigs[0] = 1'b0;
assign inst_idle_sigs[1] = grp_ldpc_tx_enc_Pipeline_BYPASS_fu_1265.ap_idle;
assign inst_idle_sigs[2] = grp_ldpc_tx_enc_Pipeline_FILL_fu_1286.ap_idle;
assign inst_idle_sigs[3] = grp_ldpc_tx_enc_Pipeline_PAD_fu_1316.ap_idle;
assign inst_idle_sigs[4] = grp_ldpc_tx_enc_Pipeline_OUT_fu_1421.ap_idle;
assign inst_idle_sigs[5] = grp_ldpc_tx_enc_Pipeline_FLUSH_fu_1484.ap_idle;
assign inst_idle_sigs[6] = grp_ldpc_tx_enc_Pipeline_DRAIN_fu_1499.ap_idle;

ldpc_tx_enc_hls_deadlock_idx0_monitor ldpc_tx_enc_hls_deadlock_idx0_monitor_U (
    .clock(kernel_monitor_clock),
    .reset(kernel_monitor_reset),
    .axis_block_sigs(axis_block_sigs),
    .inst_idle_sigs(inst_idle_sigs),
    .inst_block_sigs(inst_block_sigs),
    .block(kernel_block)
);


always @ (kernel_block or kernel_monitor_reset) begin
    if (kernel_block == 1'b1 && kernel_monitor_reset == 1'b0) begin
        find_kernel_block = 1'b1;
    end
    else begin
        find_kernel_block = 1'b0;
    end
end
