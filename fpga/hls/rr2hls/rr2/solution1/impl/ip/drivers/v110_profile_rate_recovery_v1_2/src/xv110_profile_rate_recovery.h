// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2024.1.2 (64-bit)
// Tool Version Limit: 2024.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
#ifndef XV110_PROFILE_RATE_RECOVERY_H
#define XV110_PROFILE_RATE_RECOVERY_H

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
#include "xv110_profile_rate_recovery_hw.h"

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
} XV110_profile_rate_recovery_Config;
#endif

typedef struct {
    u64 Ctrl_BaseAddress;
    u32 IsReady;
} XV110_profile_rate_recovery;

typedef u32 word_type;

/***************** Macros (Inline Functions) Definitions *********************/
#ifndef __linux__
#define XV110_profile_rate_recovery_WriteReg(BaseAddress, RegOffset, Data) \
    Xil_Out32((BaseAddress) + (RegOffset), (u32)(Data))
#define XV110_profile_rate_recovery_ReadReg(BaseAddress, RegOffset) \
    Xil_In32((BaseAddress) + (RegOffset))
#else
#define XV110_profile_rate_recovery_WriteReg(BaseAddress, RegOffset, Data) \
    *(volatile u32*)((BaseAddress) + (RegOffset)) = (u32)(Data)
#define XV110_profile_rate_recovery_ReadReg(BaseAddress, RegOffset) \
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
int XV110_profile_rate_recovery_Initialize(XV110_profile_rate_recovery *InstancePtr, UINTPTR BaseAddress);
XV110_profile_rate_recovery_Config* XV110_profile_rate_recovery_LookupConfig(UINTPTR BaseAddress);
#else
int XV110_profile_rate_recovery_Initialize(XV110_profile_rate_recovery *InstancePtr, u16 DeviceId);
XV110_profile_rate_recovery_Config* XV110_profile_rate_recovery_LookupConfig(u16 DeviceId);
#endif
int XV110_profile_rate_recovery_CfgInitialize(XV110_profile_rate_recovery *InstancePtr, XV110_profile_rate_recovery_Config *ConfigPtr);
#else
int XV110_profile_rate_recovery_Initialize(XV110_profile_rate_recovery *InstancePtr, const char* InstanceName);
int XV110_profile_rate_recovery_Release(XV110_profile_rate_recovery *InstancePtr);
#endif

void XV110_profile_rate_recovery_Start(XV110_profile_rate_recovery *InstancePtr);
u32 XV110_profile_rate_recovery_IsDone(XV110_profile_rate_recovery *InstancePtr);
u32 XV110_profile_rate_recovery_IsIdle(XV110_profile_rate_recovery *InstancePtr);
u32 XV110_profile_rate_recovery_IsReady(XV110_profile_rate_recovery *InstancePtr);
void XV110_profile_rate_recovery_EnableAutoRestart(XV110_profile_rate_recovery *InstancePtr);
void XV110_profile_rate_recovery_DisableAutoRestart(XV110_profile_rate_recovery *InstancePtr);

void XV110_profile_rate_recovery_Set_profile_id(XV110_profile_rate_recovery *InstancePtr, u32 Data);
u32 XV110_profile_rate_recovery_Get_profile_id(XV110_profile_rate_recovery *InstancePtr);
u32 XV110_profile_rate_recovery_Get_status(XV110_profile_rate_recovery *InstancePtr);
u32 XV110_profile_rate_recovery_Get_status_vld(XV110_profile_rate_recovery *InstancePtr);

void XV110_profile_rate_recovery_InterruptGlobalEnable(XV110_profile_rate_recovery *InstancePtr);
void XV110_profile_rate_recovery_InterruptGlobalDisable(XV110_profile_rate_recovery *InstancePtr);
void XV110_profile_rate_recovery_InterruptEnable(XV110_profile_rate_recovery *InstancePtr, u32 Mask);
void XV110_profile_rate_recovery_InterruptDisable(XV110_profile_rate_recovery *InstancePtr, u32 Mask);
void XV110_profile_rate_recovery_InterruptClear(XV110_profile_rate_recovery *InstancePtr, u32 Mask);
u32 XV110_profile_rate_recovery_InterruptGetEnabled(XV110_profile_rate_recovery *InstancePtr);
u32 XV110_profile_rate_recovery_InterruptGetStatus(XV110_profile_rate_recovery *InstancePtr);

#ifdef __cplusplus
}
#endif

#endif
