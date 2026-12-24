// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2024.1.2 (64-bit)
// Tool Version Limit: 2024.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
// ctrl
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

#define XLDPC_TX_ENC_CTRL_ADDR_ENABLE_DATA       0x10
#define XLDPC_TX_ENC_CTRL_BITS_ENABLE_DATA       32
#define XLDPC_TX_ENC_CTRL_ADDR_TB_BITS_DATA      0x18
#define XLDPC_TX_ENC_CTRL_BITS_TB_BITS_DATA      32
#define XLDPC_TX_ENC_CTRL_ADDR_NUM_CB_DATA       0x20
#define XLDPC_TX_ENC_CTRL_BITS_NUM_CB_DATA       32
#define XLDPC_TX_ENC_CTRL_ADDR_CB_CRC_DATA       0x28
#define XLDPC_TX_ENC_CTRL_BITS_CB_CRC_DATA       32
#define XLDPC_TX_ENC_CTRL_ADDR_KPRIME_DATA       0x30
#define XLDPC_TX_ENC_CTRL_BITS_KPRIME_DATA       32
#define XLDPC_TX_ENC_CTRL_ADDR_ZC_DATA           0x38
#define XLDPC_TX_ENC_CTRL_BITS_ZC_DATA           32
#define XLDPC_TX_ENC_CTRL_ADDR_ILS_DATA          0x40
#define XLDPC_TX_ENC_CTRL_BITS_ILS_DATA          32
#define XLDPC_TX_ENC_CTRL_ADDR_FILL_COL_DATA     0x48
#define XLDPC_TX_ENC_CTRL_BITS_FILL_COL_DATA     32
#define XLDPC_TX_ENC_CTRL_ADDR_FILL_IDX_DATA     0x50
#define XLDPC_TX_ENC_CTRL_BITS_FILL_IDX_DATA     32
#define XLDPC_TX_ENC_CTRL_ADDR_QM_DATA           0x58
#define XLDPC_TX_ENC_CTRL_BITS_QM_DATA           32
#define XLDPC_TX_ENC_CTRL_ADDR_N_FLOOR_DATA      0x60
#define XLDPC_TX_ENC_CTRL_BITS_N_FLOOR_DATA      32
#define XLDPC_TX_ENC_CTRL_ADDR_EQ_FLOOR_DATA     0x68
#define XLDPC_TX_ENC_CTRL_BITS_EQ_FLOOR_DATA     32
#define XLDPC_TX_ENC_CTRL_ADDR_EQ_CEIL_DATA      0x70
#define XLDPC_TX_ENC_CTRL_BITS_EQ_CEIL_DATA      32
#define XLDPC_TX_ENC_CTRL_ADDR_ROWS_FLOOR_DATA   0x78
#define XLDPC_TX_ENC_CTRL_BITS_ROWS_FLOOR_DATA   32
#define XLDPC_TX_ENC_CTRL_ADDR_ROWS_CEIL_DATA    0x80
#define XLDPC_TX_ENC_CTRL_BITS_ROWS_CEIL_DATA    32
#define XLDPC_TX_ENC_CTRL_ADDR_TOTAL_WORDS_DATA  0x88
#define XLDPC_TX_ENC_CTRL_BITS_TOTAL_WORDS_DATA  32
#define XLDPC_TX_ENC_CTRL_ADDR_PACKETS_DONE_DATA 0x90
#define XLDPC_TX_ENC_CTRL_BITS_PACKETS_DONE_DATA 32
#define XLDPC_TX_ENC_CTRL_ADDR_PACKETS_DONE_CTRL 0x94

