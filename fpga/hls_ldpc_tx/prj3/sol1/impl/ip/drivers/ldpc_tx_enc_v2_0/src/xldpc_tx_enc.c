// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2024.1.2 (64-bit)
// Tool Version Limit: 2024.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
/***************************** Include Files *********************************/
#include "xldpc_tx_enc.h"

/************************** Function Implementation *************************/
#ifndef __linux__
int XLdpc_tx_enc_CfgInitialize(XLdpc_tx_enc *InstancePtr, XLdpc_tx_enc_Config *ConfigPtr) {
    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(ConfigPtr != NULL);

    InstancePtr->Ctrl_BaseAddress = ConfigPtr->Ctrl_BaseAddress;
    InstancePtr->IsReady = XIL_COMPONENT_IS_READY;

    return XST_SUCCESS;
}
#endif

void XLdpc_tx_enc_Set_enable(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ENABLE_DATA, Data);
}

u32 XLdpc_tx_enc_Get_enable(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ENABLE_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_tb_bits(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_TB_BITS_DATA, Data);
}

u32 XLdpc_tx_enc_Get_tb_bits(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_TB_BITS_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_num_cb(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_NUM_CB_DATA, Data);
}

u32 XLdpc_tx_enc_Get_num_cb(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_NUM_CB_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_cb_crc(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_CB_CRC_DATA, Data);
}

u32 XLdpc_tx_enc_Get_cb_crc(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_CB_CRC_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_kprime(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_KPRIME_DATA, Data);
}

u32 XLdpc_tx_enc_Get_kprime(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_KPRIME_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_zc(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ZC_DATA, Data);
}

u32 XLdpc_tx_enc_Get_zc(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ZC_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_ils(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ILS_DATA, Data);
}

u32 XLdpc_tx_enc_Get_ils(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ILS_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_fill_col(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_FILL_COL_DATA, Data);
}

u32 XLdpc_tx_enc_Get_fill_col(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_FILL_COL_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_fill_idx(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_FILL_IDX_DATA, Data);
}

u32 XLdpc_tx_enc_Get_fill_idx(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_FILL_IDX_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_qm(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_QM_DATA, Data);
}

u32 XLdpc_tx_enc_Get_qm(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_QM_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_n_floor(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_N_FLOOR_DATA, Data);
}

u32 XLdpc_tx_enc_Get_n_floor(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_N_FLOOR_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_eq_floor(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_EQ_FLOOR_DATA, Data);
}

u32 XLdpc_tx_enc_Get_eq_floor(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_EQ_FLOOR_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_eq_ceil(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_EQ_CEIL_DATA, Data);
}

u32 XLdpc_tx_enc_Get_eq_ceil(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_EQ_CEIL_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_rows_floor(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ROWS_FLOOR_DATA, Data);
}

u32 XLdpc_tx_enc_Get_rows_floor(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ROWS_FLOOR_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_rows_ceil(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ROWS_CEIL_DATA, Data);
}

u32 XLdpc_tx_enc_Get_rows_ceil(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_ROWS_CEIL_DATA);
    return Data;
}

void XLdpc_tx_enc_Set_total_words(XLdpc_tx_enc *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XLdpc_tx_enc_WriteReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_TOTAL_WORDS_DATA, Data);
}

u32 XLdpc_tx_enc_Get_total_words(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_TOTAL_WORDS_DATA);
    return Data;
}

u32 XLdpc_tx_enc_Get_packets_done(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_PACKETS_DONE_DATA);
    return Data;
}

u32 XLdpc_tx_enc_Get_packets_done_vld(XLdpc_tx_enc *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XLdpc_tx_enc_ReadReg(InstancePtr->Ctrl_BaseAddress, XLDPC_TX_ENC_CTRL_ADDR_PACKETS_DONE_CTRL);
    return Data & 0x1;
}

