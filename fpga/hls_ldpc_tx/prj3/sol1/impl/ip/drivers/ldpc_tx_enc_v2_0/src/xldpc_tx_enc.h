// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2024.1.2 (64-bit)
// Tool Version Limit: 2024.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
#ifndef XLDPC_TX_ENC_H
#define XLDPC_TX_ENC_H

#ifdef __cplusplus
extern "C" {
#endif

/***************************** Include Files *********************************/
#ifndef __linux__
#include "xil_types.h"
#include "xil_assert.h"
#include "xstatus.h"
#include "xil_io.h"
#else
#include <stdint.h>
#include <assert.h>
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <stddef.h>
#endif
#include "xldpc_tx_enc_hw.h"

/**************************** Type Definitions ******************************/
#ifdef __linux__
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
#else
typedef struct {
#ifdef SDT
    char *Name;
#else
    u16 DeviceId;
#endif
    u64 Ctrl_BaseAddress;
} XLdpc_tx_enc_Config;
#endif

typedef struct {
    u64 Ctrl_BaseAddress;
    u32 IsReady;
} XLdpc_tx_enc;

typedef u32 word_type;

/***************** Macros (Inline Functions) Definitions *********************/
#ifndef __linux__
#define XLdpc_tx_enc_WriteReg(BaseAddress, RegOffset, Data) \
    Xil_Out32((BaseAddress) + (RegOffset), (u32)(Data))
#define XLdpc_tx_enc_ReadReg(BaseAddress, RegOffset) \
    Xil_In32((BaseAddress) + (RegOffset))
#else
#define XLdpc_tx_enc_WriteReg(BaseAddress, RegOffset, Data) \
    *(volatile u32*)((BaseAddress) + (RegOffset)) = (u32)(Data)
#define XLdpc_tx_enc_ReadReg(BaseAddress, RegOffset) \
    *(volatile u32*)((BaseAddress) + (RegOffset))

#define Xil_AssertVoid(expr)    assert(expr)
#define Xil_AssertNonvoid(expr) assert(expr)

#define XST_SUCCESS             0
#define XST_DEVICE_NOT_FOUND    2
#define XST_OPEN_DEVICE_FAILED  3
#define XIL_COMPONENT_IS_READY  1
#endif

/************************** Function Prototypes *****************************/
#ifndef __linux__
#ifdef SDT
int XLdpc_tx_enc_Initialize(XLdpc_tx_enc *InstancePtr, UINTPTR BaseAddress);
XLdpc_tx_enc_Config* XLdpc_tx_enc_LookupConfig(UINTPTR BaseAddress);
#else
int XLdpc_tx_enc_Initialize(XLdpc_tx_enc *InstancePtr, u16 DeviceId);
XLdpc_tx_enc_Config* XLdpc_tx_enc_LookupConfig(u16 DeviceId);
#endif
int XLdpc_tx_enc_CfgInitialize(XLdpc_tx_enc *InstancePtr, XLdpc_tx_enc_Config *ConfigPtr);
#else
int XLdpc_tx_enc_Initialize(XLdpc_tx_enc *InstancePtr, const char* InstanceName);
int XLdpc_tx_enc_Release(XLdpc_tx_enc *InstancePtr);
#endif


void XLdpc_tx_enc_Set_enable(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_enable(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_tb_bits(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_tb_bits(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_num_cb(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_num_cb(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_cb_crc(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_cb_crc(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_kprime(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_kprime(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_zc(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_zc(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_ils(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_ils(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_fill_col(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_fill_col(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_fill_idx(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_fill_idx(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_qm(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_qm(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_n_floor(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_n_floor(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_eq_floor(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_eq_floor(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_eq_ceil(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_eq_ceil(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_rows_floor(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_rows_floor(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_rows_ceil(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_rows_ceil(XLdpc_tx_enc *InstancePtr);
void XLdpc_tx_enc_Set_total_words(XLdpc_tx_enc *InstancePtr, u32 Data);
u32 XLdpc_tx_enc_Get_total_words(XLdpc_tx_enc *InstancePtr);
u32 XLdpc_tx_enc_Get_packets_done(XLdpc_tx_enc *InstancePtr);
u32 XLdpc_tx_enc_Get_packets_done_vld(XLdpc_tx_enc *InstancePtr);

#ifdef __cplusplus
}
#endif

#endif
