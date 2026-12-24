// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2024.1.2 (64-bit)
// Tool Version Limit: 2024.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
`timescale 1ns/1ps
module ldpc_tx_enc_ctrl_s_axi
#(parameter
    C_S_AXI_ADDR_WIDTH = 8,
    C_S_AXI_DATA_WIDTH = 32
)(
    input  wire                          ACLK,
    input  wire                          ARESET,
    input  wire                          ACLK_EN,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] AWADDR,
    input  wire                          AWVALID,
    output wire                          AWREADY,
    input  wire [C_S_AXI_DATA_WIDTH-1:0] WDATA,
    input  wire [C_S_AXI_DATA_WIDTH/8-1:0] WSTRB,
    input  wire                          WVALID,
    output wire                          WREADY,
    output wire [1:0]                    BRESP,
    output wire                          BVALID,
    input  wire                          BREADY,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] ARADDR,
    input  wire                          ARVALID,
    output wire                          ARREADY,
    output wire [C_S_AXI_DATA_WIDTH-1:0] RDATA,
    output wire [1:0]                    RRESP,
    output wire                          RVALID,
    input  wire                          RREADY,
    output wire [31:0]                   enable,
    output wire [31:0]                   tb_bits,
    output wire [31:0]                   num_cb,
    output wire [31:0]                   cb_crc,
    output wire [31:0]                   kprime,
    output wire [31:0]                   zc,
    output wire [31:0]                   ils,
    output wire [31:0]                   fill_col,
    output wire [31:0]                   fill_idx,
    output wire [31:0]                   qm,
    output wire [31:0]                   n_floor,
    output wire [31:0]                   eq_floor,
    output wire [31:0]                   eq_ceil,
    output wire [31:0]                   rows_floor,
    output wire [31:0]                   rows_ceil,
    output wire [31:0]                   total_words,
    input  wire [31:0]                   packets_done,
    input  wire                          packets_done_ap_vld
);
//------------------------Address Info-------------------
// Protocol Used: ap_ctrl_none
//
// 0x00 : reserved
// 0x04 : reserved
// 0x08 : reserved
// 0x0c : reserved
// 0x10 : Data signal of enable
//        bit 31~0 - enable[31:0] (Read/Write)
// 0x14 : reserved
// 0x18 : Data signal of tb_bits
//        bit 31~0 - tb_bits[31:0] (Read/Write)
// 0x1c : reserved
// 0x20 : Data signal of num_cb
//        bit 31~0 - num_cb[31:0] (Read/Write)
// 0x24 : reserved
// 0x28 : Data signal of cb_crc
//        bit 31~0 - cb_crc[31:0] (Read/Write)
// 0x2c : reserved
// 0x30 : Data signal of kprime
//        bit 31~0 - kprime[31:0] (Read/Write)
// 0x34 : reserved
// 0x38 : Data signal of zc
//        bit 31~0 - zc[31:0] (Read/Write)
// 0x3c : reserved
// 0x40 : Data signal of ils
//        bit 31~0 - ils[31:0] (Read/Write)
// 0x44 : reserved
// 0x48 : Data signal of fill_col
//        bit 31~0 - fill_col[31:0] (Read/Write)
// 0x4c : reserved
// 0x50 : Data signal of fill_idx
//        bit 31~0 - fill_idx[31:0] (Read/Write)
// 0x54 : reserved
// 0x58 : Data signal of qm
//        bit 31~0 - qm[31:0] (Read/Write)
// 0x5c : reserved
// 0x60 : Data signal of n_floor
//        bit 31~0 - n_floor[31:0] (Read/Write)
// 0x64 : reserved
// 0x68 : Data signal of eq_floor
//        bit 31~0 - eq_floor[31:0] (Read/Write)
// 0x6c : reserved
// 0x70 : Data signal of eq_ceil
//        bit 31~0 - eq_ceil[31:0] (Read/Write)
// 0x74 : reserved
// 0x78 : Data signal of rows_floor
//        bit 31~0 - rows_floor[31:0] (Read/Write)
// 0x7c : reserved
// 0x80 : Data signal of rows_ceil
//        bit 31~0 - rows_ceil[31:0] (Read/Write)
// 0x84 : reserved
// 0x88 : Data signal of total_words
//        bit 31~0 - total_words[31:0] (Read/Write)
// 0x8c : reserved
// 0x90 : Data signal of packets_done
//        bit 31~0 - packets_done[31:0] (Read)
// 0x94 : Control signal of packets_done
//        bit 0  - packets_done_ap_vld (Read/COR)
//        others - reserved
// (SC = Self Clear, COR = Clear on Read, TOW = Toggle on Write, COH = Clear on Handshake)

//------------------------Parameter----------------------
localparam
    ADDR_ENABLE_DATA_0       = 8'h10,
    ADDR_ENABLE_CTRL         = 8'h14,
    ADDR_TB_BITS_DATA_0      = 8'h18,
    ADDR_TB_BITS_CTRL        = 8'h1c,
    ADDR_NUM_CB_DATA_0       = 8'h20,
    ADDR_NUM_CB_CTRL         = 8'h24,
    ADDR_CB_CRC_DATA_0       = 8'h28,
    ADDR_CB_CRC_CTRL         = 8'h2c,
    ADDR_KPRIME_DATA_0       = 8'h30,
    ADDR_KPRIME_CTRL         = 8'h34,
    ADDR_ZC_DATA_0           = 8'h38,
    ADDR_ZC_CTRL             = 8'h3c,
    ADDR_ILS_DATA_0          = 8'h40,
    ADDR_ILS_CTRL            = 8'h44,
    ADDR_FILL_COL_DATA_0     = 8'h48,
    ADDR_FILL_COL_CTRL       = 8'h4c,
    ADDR_FILL_IDX_DATA_0     = 8'h50,
    ADDR_FILL_IDX_CTRL       = 8'h54,
    ADDR_QM_DATA_0           = 8'h58,
    ADDR_QM_CTRL             = 8'h5c,
    ADDR_N_FLOOR_DATA_0      = 8'h60,
    ADDR_N_FLOOR_CTRL        = 8'h64,
    ADDR_EQ_FLOOR_DATA_0     = 8'h68,
    ADDR_EQ_FLOOR_CTRL       = 8'h6c,
    ADDR_EQ_CEIL_DATA_0      = 8'h70,
    ADDR_EQ_CEIL_CTRL        = 8'h74,
    ADDR_ROWS_FLOOR_DATA_0   = 8'h78,
    ADDR_ROWS_FLOOR_CTRL     = 8'h7c,
    ADDR_ROWS_CEIL_DATA_0    = 8'h80,
    ADDR_ROWS_CEIL_CTRL      = 8'h84,
    ADDR_TOTAL_WORDS_DATA_0  = 8'h88,
    ADDR_TOTAL_WORDS_CTRL    = 8'h8c,
    ADDR_PACKETS_DONE_DATA_0 = 8'h90,
    ADDR_PACKETS_DONE_CTRL   = 8'h94,
    WRIDLE                   = 2'd0,
    WRDATA                   = 2'd1,
    WRRESP                   = 2'd2,
    WRRESET                  = 2'd3,
    RDIDLE                   = 2'd0,
    RDDATA                   = 2'd1,
    RDRESET                  = 2'd2,
    ADDR_BITS                = 8;

//------------------------Local signal-------------------
    reg  [1:0]                    wstate = WRRESET;
    reg  [1:0]                    wnext;
    reg  [ADDR_BITS-1:0]          waddr;
    wire [C_S_AXI_DATA_WIDTH-1:0] wmask;
    wire                          aw_hs;
    wire                          w_hs;
    reg  [1:0]                    rstate = RDRESET;
    reg  [1:0]                    rnext;
    reg  [C_S_AXI_DATA_WIDTH-1:0] rdata;
    wire                          ar_hs;
    wire [ADDR_BITS-1:0]          raddr;
    // internal registers
    reg  [31:0]                   int_enable = 'b0;
    reg  [31:0]                   int_tb_bits = 'b0;
    reg  [31:0]                   int_num_cb = 'b0;
    reg  [31:0]                   int_cb_crc = 'b0;
    reg  [31:0]                   int_kprime = 'b0;
    reg  [31:0]                   int_zc = 'b0;
    reg  [31:0]                   int_ils = 'b0;
    reg  [31:0]                   int_fill_col = 'b0;
    reg  [31:0]                   int_fill_idx = 'b0;
    reg  [31:0]                   int_qm = 'b0;
    reg  [31:0]                   int_n_floor = 'b0;
    reg  [31:0]                   int_eq_floor = 'b0;
    reg  [31:0]                   int_eq_ceil = 'b0;
    reg  [31:0]                   int_rows_floor = 'b0;
    reg  [31:0]                   int_rows_ceil = 'b0;
    reg  [31:0]                   int_total_words = 'b0;
    reg                           int_packets_done_ap_vld;
    reg  [31:0]                   int_packets_done = 'b0;

//------------------------Instantiation------------------


//------------------------AXI write fsm------------------
assign AWREADY = (wstate == WRIDLE);
assign WREADY  = (wstate == WRDATA);
assign BRESP   = 2'b00;  // OKAY
assign BVALID  = (wstate == WRRESP);
assign wmask   = { {8{WSTRB[3]}}, {8{WSTRB[2]}}, {8{WSTRB[1]}}, {8{WSTRB[0]}} };
assign aw_hs   = AWVALID & AWREADY;
assign w_hs    = WVALID & WREADY;

// wstate
always @(posedge ACLK) begin
    if (ARESET)
        wstate <= WRRESET;
    else if (ACLK_EN)
        wstate <= wnext;
end

// wnext
always @(*) begin
    case (wstate)
        WRIDLE:
            if (AWVALID)
                wnext = WRDATA;
            else
                wnext = WRIDLE;
        WRDATA:
            if (WVALID)
                wnext = WRRESP;
            else
                wnext = WRDATA;
        WRRESP:
            if (BREADY)
                wnext = WRIDLE;
            else
                wnext = WRRESP;
        default:
            wnext = WRIDLE;
    endcase
end

// waddr
always @(posedge ACLK) begin
    if (ACLK_EN) begin
        if (aw_hs)
            waddr <= {AWADDR[ADDR_BITS-1:2], {2{1'b0}}};
    end
end

//------------------------AXI read fsm-------------------
assign ARREADY = (rstate == RDIDLE);
assign RDATA   = rdata;
assign RRESP   = 2'b00;  // OKAY
assign RVALID  = (rstate == RDDATA);
assign ar_hs   = ARVALID & ARREADY;
assign raddr   = ARADDR[ADDR_BITS-1:0];

// rstate
always @(posedge ACLK) begin
    if (ARESET)
        rstate <= RDRESET;
    else if (ACLK_EN)
        rstate <= rnext;
end

// rnext
always @(*) begin
    case (rstate)
        RDIDLE:
            if (ARVALID)
                rnext = RDDATA;
            else
                rnext = RDIDLE;
        RDDATA:
            if (RREADY & RVALID)
                rnext = RDIDLE;
            else
                rnext = RDDATA;
        default:
            rnext = RDIDLE;
    endcase
end

// rdata
always @(posedge ACLK) begin
    if (ACLK_EN) begin
        if (ar_hs) begin
            rdata <= 'b0;
            case (raddr)
                ADDR_ENABLE_DATA_0: begin
                    rdata <= int_enable[31:0];
                end
                ADDR_TB_BITS_DATA_0: begin
                    rdata <= int_tb_bits[31:0];
                end
                ADDR_NUM_CB_DATA_0: begin
                    rdata <= int_num_cb[31:0];
                end
                ADDR_CB_CRC_DATA_0: begin
                    rdata <= int_cb_crc[31:0];
                end
                ADDR_KPRIME_DATA_0: begin
                    rdata <= int_kprime[31:0];
                end
                ADDR_ZC_DATA_0: begin
                    rdata <= int_zc[31:0];
                end
                ADDR_ILS_DATA_0: begin
                    rdata <= int_ils[31:0];
                end
                ADDR_FILL_COL_DATA_0: begin
                    rdata <= int_fill_col[31:0];
                end
                ADDR_FILL_IDX_DATA_0: begin
                    rdata <= int_fill_idx[31:0];
                end
                ADDR_QM_DATA_0: begin
                    rdata <= int_qm[31:0];
                end
                ADDR_N_FLOOR_DATA_0: begin
                    rdata <= int_n_floor[31:0];
                end
                ADDR_EQ_FLOOR_DATA_0: begin
                    rdata <= int_eq_floor[31:0];
                end
                ADDR_EQ_CEIL_DATA_0: begin
                    rdata <= int_eq_ceil[31:0];
                end
                ADDR_ROWS_FLOOR_DATA_0: begin
                    rdata <= int_rows_floor[31:0];
                end
                ADDR_ROWS_CEIL_DATA_0: begin
                    rdata <= int_rows_ceil[31:0];
                end
                ADDR_TOTAL_WORDS_DATA_0: begin
                    rdata <= int_total_words[31:0];
                end
                ADDR_PACKETS_DONE_DATA_0: begin
                    rdata <= int_packets_done[31:0];
                end
                ADDR_PACKETS_DONE_CTRL: begin
                    rdata[0] <= int_packets_done_ap_vld;
                end
            endcase
        end
    end
end


//------------------------Register logic-----------------
assign enable      = int_enable;
assign tb_bits     = int_tb_bits;
assign num_cb      = int_num_cb;
assign cb_crc      = int_cb_crc;
assign kprime      = int_kprime;
assign zc          = int_zc;
assign ils         = int_ils;
assign fill_col    = int_fill_col;
assign fill_idx    = int_fill_idx;
assign qm          = int_qm;
assign n_floor     = int_n_floor;
assign eq_floor    = int_eq_floor;
assign eq_ceil     = int_eq_ceil;
assign rows_floor  = int_rows_floor;
assign rows_ceil   = int_rows_ceil;
assign total_words = int_total_words;
// int_enable[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_enable[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_ENABLE_DATA_0)
            int_enable[31:0] <= (WDATA[31:0] & wmask) | (int_enable[31:0] & ~wmask);
    end
end

// int_tb_bits[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_tb_bits[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_TB_BITS_DATA_0)
            int_tb_bits[31:0] <= (WDATA[31:0] & wmask) | (int_tb_bits[31:0] & ~wmask);
    end
end

// int_num_cb[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_num_cb[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_NUM_CB_DATA_0)
            int_num_cb[31:0] <= (WDATA[31:0] & wmask) | (int_num_cb[31:0] & ~wmask);
    end
end

// int_cb_crc[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_cb_crc[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_CB_CRC_DATA_0)
            int_cb_crc[31:0] <= (WDATA[31:0] & wmask) | (int_cb_crc[31:0] & ~wmask);
    end
end

// int_kprime[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_kprime[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_KPRIME_DATA_0)
            int_kprime[31:0] <= (WDATA[31:0] & wmask) | (int_kprime[31:0] & ~wmask);
    end
end

// int_zc[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_zc[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_ZC_DATA_0)
            int_zc[31:0] <= (WDATA[31:0] & wmask) | (int_zc[31:0] & ~wmask);
    end
end

// int_ils[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_ils[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_ILS_DATA_0)
            int_ils[31:0] <= (WDATA[31:0] & wmask) | (int_ils[31:0] & ~wmask);
    end
end

// int_fill_col[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_fill_col[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_FILL_COL_DATA_0)
            int_fill_col[31:0] <= (WDATA[31:0] & wmask) | (int_fill_col[31:0] & ~wmask);
    end
end

// int_fill_idx[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_fill_idx[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_FILL_IDX_DATA_0)
            int_fill_idx[31:0] <= (WDATA[31:0] & wmask) | (int_fill_idx[31:0] & ~wmask);
    end
end

// int_qm[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_qm[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_QM_DATA_0)
            int_qm[31:0] <= (WDATA[31:0] & wmask) | (int_qm[31:0] & ~wmask);
    end
end

// int_n_floor[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_n_floor[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_N_FLOOR_DATA_0)
            int_n_floor[31:0] <= (WDATA[31:0] & wmask) | (int_n_floor[31:0] & ~wmask);
    end
end

// int_eq_floor[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_eq_floor[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_EQ_FLOOR_DATA_0)
            int_eq_floor[31:0] <= (WDATA[31:0] & wmask) | (int_eq_floor[31:0] & ~wmask);
    end
end

// int_eq_ceil[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_eq_ceil[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_EQ_CEIL_DATA_0)
            int_eq_ceil[31:0] <= (WDATA[31:0] & wmask) | (int_eq_ceil[31:0] & ~wmask);
    end
end

// int_rows_floor[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_rows_floor[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_ROWS_FLOOR_DATA_0)
            int_rows_floor[31:0] <= (WDATA[31:0] & wmask) | (int_rows_floor[31:0] & ~wmask);
    end
end

// int_rows_ceil[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_rows_ceil[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_ROWS_CEIL_DATA_0)
            int_rows_ceil[31:0] <= (WDATA[31:0] & wmask) | (int_rows_ceil[31:0] & ~wmask);
    end
end

// int_total_words[31:0]
always @(posedge ACLK) begin
    if (ARESET)
        int_total_words[31:0] <= 0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_TOTAL_WORDS_DATA_0)
            int_total_words[31:0] <= (WDATA[31:0] & wmask) | (int_total_words[31:0] & ~wmask);
    end
end

// int_packets_done
always @(posedge ACLK) begin
    if (ARESET)
        int_packets_done <= 0;
    else if (ACLK_EN) begin
        if (packets_done_ap_vld)
            int_packets_done <= packets_done;
    end
end

// int_packets_done_ap_vld
always @(posedge ACLK) begin
    if (ARESET)
        int_packets_done_ap_vld <= 1'b0;
    else if (ACLK_EN) begin
        if (packets_done_ap_vld)
            int_packets_done_ap_vld <= 1'b1;
        else if (ar_hs && raddr == ADDR_PACKETS_DONE_CTRL)
            int_packets_done_ap_vld <= 1'b0; // clear on read
    end
end


//------------------------Memory logic-------------------

endmodule
