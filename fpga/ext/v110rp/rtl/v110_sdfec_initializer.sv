`timescale 1ns/1ps

// Reproduce the HELIX SD-FEC general initialization write, but with a complete
// AXI-Lite handshake.  HELIX writes address 0x10 with 0x3f after reset.  AW and
// W are tracked independently, then B is consumed before configured is raised.

module v110_sdfec_initializer #(
    parameter integer RESET_GUARD_CYCLES = 32
) (
    input  wire         aclk,
    input  wire         aresetn,
    output wire [17:0]  m_axi_awaddr,
    output wire         m_axi_awvalid,
    input  wire         m_axi_awready,
    output wire [31:0]  m_axi_wdata,
    output wire         m_axi_wvalid,
    input  wire         m_axi_wready,
    output wire         m_axi_bready,
    input  wire         m_axi_bvalid,
    output reg          configured,
    output reg  [7:0]   init_error
);

    localparam integer GUARD_WIDTH = (RESET_GUARD_CYCLES < 2) ? 1 : $clog2(RESET_GUARD_CYCLES + 1);

    reg [GUARD_WIDTH-1:0] guard_count;
    reg aw_pending;
    reg w_pending;
    reg response_pending;

    assign m_axi_awaddr  = 18'h00010;
    assign m_axi_wdata   = 32'h0000003f;
    assign m_axi_awvalid = aw_pending;
    assign m_axi_wvalid  = w_pending;
    assign m_axi_bready  = response_pending;

    always @(posedge aclk) begin
        if (!aresetn) begin
            guard_count      <= {GUARD_WIDTH{1'b0}};
            aw_pending       <= 1'b0;
            w_pending        <= 1'b0;
            response_pending <= 1'b0;
            configured       <= 1'b0;
            init_error       <= 8'd0;
        end else if (!configured) begin
            if (guard_count < RESET_GUARD_CYCLES) begin
                guard_count <= guard_count + 1'b1;
                if (m_axi_bvalid)
                    init_error[0] <= 1'b1;
            end else begin
                if (!aw_pending && !w_pending && !response_pending) begin
                    aw_pending <= 1'b1;
                    w_pending  <= 1'b1;
                end
                if (aw_pending && m_axi_awready)
                    aw_pending <= 1'b0;
                if (w_pending && m_axi_wready)
                    w_pending <= 1'b0;
                if ((aw_pending ? m_axi_awready : 1'b1) &&
                    (w_pending  ? m_axi_wready  : 1'b1) &&
                    (aw_pending || w_pending))
                    response_pending <= 1'b1;
                if (response_pending && m_axi_bvalid) begin
                    response_pending <= 1'b0;
                    configured       <= 1'b1;
                end
            end
        end
    end

endmodule
