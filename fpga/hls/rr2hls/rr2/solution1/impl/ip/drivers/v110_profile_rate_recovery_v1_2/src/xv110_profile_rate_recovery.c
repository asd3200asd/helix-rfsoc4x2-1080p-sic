// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2024.1.2 (64-bit)
// Tool Version Limit: 2024.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
/***************************** Include Files *********************************/
#include "xv110_profile_rate_recovery.h"

/************************** Function Implementation *************************/
#ifndef __linux__
int XV110_profile_rate_recovery_CfgInitialize(XV110_profile_rate_recovery *InstancePtr, XV110_profile_rate_recovery_Config *ConfigPtr) {
    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(ConfigPtr != NULL);

    InstancePtr->Ctrl_BaseAddress = ConfigPtr->Ctrl_BaseAddress;
    InstancePtr->IsReady = XIL_COMPONENT_IS_READY;

    return XST_SUCCESS;
}
#endif

void XV110_profile_rate_recovery_Start(XV110_profile_rate_recovery *InstancePtr) {
    u32 Data;

    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_AP_CTRL) & 0x80;
    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_AP_CTRL, Data | 0x01);
}

u32 XV110_profile_rate_recovery_IsDone(XV110_profile_rate_recovery *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_AP_CTRL);
    return (Data >> 1) & 0x1;
}

u32 XV110_profile_rate_recovery_IsIdle(XV110_profile_rate_recovery *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_AP_CTRL);
    return (Data >> 2) & 0x1;
}

u32 XV110_profile_rate_recovery_IsReady(XV110_profile_rate_recovery *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_AP_CTRL);
    // check ap_start to see if the pcore is ready for next input
    return !(Data & 0x1);
}

void XV110_profile_rate_recovery_EnableAutoRestart(XV110_profile_rate_recovery *InstancePtr) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_AP_CTRL, 0x80);
}

void XV110_profile_rate_recovery_DisableAutoRestart(XV110_profile_rate_recovery *InstancePtr) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_AP_CTRL, 0);
}

void XV110_profile_rate_recovery_Set_profile_id(XV110_profile_rate_recovery *InstancePtr, u32 Data) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_PROFILE_ID_DATA, Data);
}

u32 XV110_profile_rate_recovery_Get_profile_id(XV110_profile_rate_recovery *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_PROFILE_ID_DATA);
    return Data;
}

u32 XV110_profile_rate_recovery_Get_status(XV110_profile_rate_recovery *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_STATUS_DATA);
    return Data;
}

u32 XV110_profile_rate_recovery_Get_status_vld(XV110_profile_rate_recovery *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_STATUS_CTRL);
    return Data & 0x1;
}

void XV110_profile_rate_recovery_InterruptGlobalEnable(XV110_profile_rate_recovery *InstancePtr) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_GIE, 1);
}

void XV110_profile_rate_recovery_InterruptGlobalDisable(XV110_profile_rate_recovery *InstancePtr) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_GIE, 0);
}

void XV110_profile_rate_recovery_InterruptEnable(XV110_profile_rate_recovery *InstancePtr, u32 Mask) {
    u32 Register;

    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Register =  XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_IER);
    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_IER, Register | Mask);
}

void XV110_profile_rate_recovery_InterruptDisable(XV110_profile_rate_recovery *InstancePtr, u32 Mask) {
    u32 Register;

    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Register =  XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_IER);
    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_IER, Register & (~Mask));
}

void XV110_profile_rate_recovery_InterruptClear(XV110_profile_rate_recovery *InstancePtr, u32 Mask) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XV110_profile_rate_recovery_WriteReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_ISR, Mask);
}

u32 XV110_profile_rate_recovery_InterruptGetEnabled(XV110_profile_rate_recovery *InstancePtr) {
    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    return XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_IER);
}

u32 XV110_profile_rate_recovery_InterruptGetStatus(XV110_profile_rate_recovery *InstancePtr) {
    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    return XV110_profile_rate_recovery_ReadReg(InstancePtr->Ctrl_BaseAddress, XV110_PROFILE_RATE_RECOVERY_CTRL_ADDR_ISR);
}

