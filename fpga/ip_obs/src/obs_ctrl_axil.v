`timescale 1ns/1ps
// ============================================================================
// obs_ctrl_axil -- AXI4-Lite control/status for one sic10 observer domain.
//   0x00 R  ID        "OBS1" = 0x4F425331
//   0x04 R  VERSION   {abi_major=1, abi_minor (0 sic10, 1 sic10b), n_taps[7:0], domain_id[7:0]}
//   0x08 W  CTRL      b0: ARM (self-clearing pulse, epoch += 1)
//                     b1: OBS_SOFT_RESET (observer only, self-clearing)
//   0x0C R  EPOCH
//   0x10 RW EN_MASK   one bit per tap
//   0x14 RW IDLE_TO   [15:0] cycles without a beat inside a slot -> close
//   0x18 RW WIN_LEN   [15:0] window for WINMODE taps (continuous streams)
//   0x20 R  N_IN      records accepted into FIFO
//   0x24 R  N_OUT     records delivered to DMA
//   0x28 R  LEVEL     FIFO level
//   0x2C R  DROPS     total records dropped at taps (sum)
//   0x30 R  TS        free-running timestamp (same counter that stamps records)
//   0x34 R  ARM_TS    timestamp of the last ARM
// Nothing in this block reaches a functional datapath.
// ============================================================================
module obs_ctrl_axil #(
    parameter integer NT        = 4,
    parameter [7:0]   DOMAIN_ID = 8'd0
)(
    input  wire        clk,
    input  wire        rstn,          // AXI-Lite reset
    // AXI4-Lite slave
    input  wire [7:0]  s_awaddr, input wire s_awvalid, output reg s_awready,
    input  wire [31:0] s_wdata,  input wire [3:0] s_wstrb, input wire s_wvalid, output reg s_wready,
    output reg  [1:0]  s_bresp,  output reg s_bvalid, input wire s_bready,
    input  wire [7:0]  s_araddr, input wire s_arvalid, output reg s_arready,
    output reg  [31:0] s_rdata,  output reg [1:0] s_rresp, output reg s_rvalid, input wire s_rready,
    // to taps / collector
    output reg         arm_pulse,
    output reg         obs_rstn,
    output reg  [7:0]  epoch,
    output reg  [31:0] en_mask,
    output reg  [15:0] idle_to,
    output reg  [15:0] win_len,
    output reg  [31:0] ts,
    // status in
    input  wire [31:0] n_in, input wire [31:0] n_out, input wire [15:0] level,
    input  wire [31:0] drops
);
    reg [31:0] arm_ts;
    reg [3:0]  srst_cnt;
    reg aw_hold, w_hold; reg [7:0] aw_a; reg [31:0] w_d;

    always @(posedge clk) begin
        if (!rstn) begin
            s_awready <= 0; s_wready <= 0; s_bvalid <= 0; s_bresp <= 0;
            s_arready <= 0; s_rvalid <= 0; s_rresp <= 0; s_rdata <= 0;
            aw_hold <= 0; w_hold <= 0; aw_a <= 0; w_d <= 0;
            arm_pulse <= 0; obs_rstn <= 0; srst_cnt <= 4'hF; epoch <= 0;
            en_mask <= 32'h00000000; idle_to <= 16'd4096; win_len <= 16'd4096;   // sic10b: EN_MASK 0 = quiet by default (reader enables before ARM)
            ts <= 0; arm_ts <= 0;
        end else begin
            ts <= ts + 32'd1;
            arm_pulse <= 1'b0;
            if (srst_cnt != 0) begin srst_cnt <= srst_cnt - 1'b1; obs_rstn <= 1'b0; end
            else obs_rstn <= 1'b1;

            // write address / data capture
            s_awready <= ~aw_hold & ~s_awready & s_awvalid;
            s_wready  <= ~w_hold  & ~s_wready  & s_wvalid;
            if (s_awready & s_awvalid) begin aw_hold <= 1'b1; aw_a <= s_awaddr; end
            if (s_wready  & s_wvalid)  begin w_hold  <= 1'b1; w_d  <= s_wdata;  end
            if (aw_hold & w_hold & ~s_bvalid) begin
                aw_hold <= 1'b0; w_hold <= 1'b0; s_bvalid <= 1'b1; s_bresp <= 2'b00;
                case (aw_a)
                    8'h08: begin
                        if (w_d[0]) begin arm_pulse <= 1'b1; epoch <= epoch + 8'd1; arm_ts <= ts; end
                        if (w_d[1]) srst_cnt <= 4'hF;
                    end
                    8'h10: en_mask <= w_d;
                    8'h14: idle_to <= w_d[15:0];
                    8'h18: win_len <= w_d[15:0];
                    default: ;
                endcase
            end
            if (s_bvalid & s_bready) s_bvalid <= 1'b0;

            // read
            s_arready <= ~s_arready & ~s_rvalid & s_arvalid;
            if (s_arready & s_arvalid) begin
                s_rvalid <= 1'b1; s_rresp <= 2'b00;
                case (s_araddr)
                    8'h00: s_rdata <= 32'h4F425331;
                    8'h04: s_rdata <= {8'd1, 8'd1, NT[7:0], DOMAIN_ID};   // abi_minor 1 = sic10b (idle taps quiet, EN_MASK resets to 0)
                    8'h0C: s_rdata <= {24'd0, epoch};
                    8'h10: s_rdata <= en_mask;
                    8'h14: s_rdata <= {16'd0, idle_to};
                    8'h18: s_rdata <= {16'd0, win_len};
                    8'h20: s_rdata <= n_in;
                    8'h24: s_rdata <= n_out;
                    8'h28: s_rdata <= {16'd0, level};
                    8'h2C: s_rdata <= drops;
                    8'h30: s_rdata <= ts;
                    8'h34: s_rdata <= arm_ts;
                    default: s_rdata <= 32'hDEADBEEF;
                endcase
            end
            if (s_rvalid & s_rready) s_rvalid <= 1'b0;
        end
    end
endmodule
