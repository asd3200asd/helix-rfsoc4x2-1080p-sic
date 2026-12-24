`timescale 1ns/1ps
// ============================================================================
// obs_merge4 -- 4:1 record merge with a 2-entry registered output (sic10).
// Observer side only.  Acceptance from the taps depends only on this block's
// own registers (no combinational ready chain through the collector), so the
// tree stays short at 245.76 MHz.  Round-robin, power-of-2 pointer.
// ============================================================================
module obs_merge4 (
    input  wire          clk,
    input  wire          obs_rstn,
    input  wire [3:0]    i_valid,
    input  wire [1023:0] i_data,
    output reg  [3:0]    i_ready,
    output wire          o_valid,
    output wire [255:0]  o_data,
    input  wire          o_ready
);
    reg [255:0] q0, q1; reg v0, v1; reg [1:0] ptr;
    reg hit; reg [1:0] sel, idx; integer k;
    always @(*) begin
        hit = 1'b0; sel = 2'd0; i_ready = 4'd0;
        for (k = 0; k < 4; k = k + 1) begin
            idx = ptr + k[1:0];
            if (!hit && i_valid[idx]) begin hit = 1'b1; sel = idx; end
        end
        if (hit && !v1) i_ready[sel] = 1'b1;
    end
    wire push = hit & ~v1;
    wire pop  = v0 & o_ready;
    wire [255:0] nd = i_data[256*sel +: 256];
    assign o_valid = v0;
    assign o_data  = q0;
    always @(posedge clk) begin
        if (!obs_rstn) begin
            v0 <= 1'b0; v1 <= 1'b0; ptr <= 2'd0;
        end else begin
            if (push) ptr <= sel + 2'd1;
            case ({push, pop})
                2'b10: if (!v0) begin q0 <= nd; v0 <= 1'b1; end
                       else begin q1 <= nd; v1 <= 1'b1; end
                2'b01: begin q0 <= q1; v0 <= v1; v1 <= 1'b0; end
                2'b11: if (v1) begin q0 <= q1; q1 <= nd; end   // v1 is 0 here (push needs ~v1)
                       else q0 <= nd;
                default: ;
            endcase
        end
    end
endmodule
