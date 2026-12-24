// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2024.1.2 (64-bit)
// Tool Version Limit: 2024.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
#ifndef __linux__

#include "xstatus.h"
#ifdef SDT
#include "xparameters.h"
#endif
#include "xarp_server.h"

extern XArp_server_Config XArp_server_ConfigTable[];

#ifdef SDT
XArp_server_Config *XArp_server_LookupConfig(UINTPTR BaseAddress) {
	XArp_server_Config *ConfigPtr = NULL;

	int Index;

	for (Index = (u32)0x0; XArp_server_ConfigTable[Index].Name != NULL; Index++) {
		if (!BaseAddress || XArp_server_ConfigTable[Index].S_axilite_BaseAddress == BaseAddress) {
			ConfigPtr = &XArp_server_ConfigTable[Index];
			break;
		}
	}

	return ConfigPtr;
}

int XArp_server_Initialize(XArp_server *InstancePtr, UINTPTR BaseAddress) {
	XArp_server_Config *ConfigPtr;

	Xil_AssertNonvoid(InstancePtr != NULL);

	ConfigPtr = XArp_server_LookupConfig(BaseAddress);
	if (ConfigPtr == NULL) {
		InstancePtr->IsReady = 0;
		return (XST_DEVICE_NOT_FOUND);
	}

	return XArp_server_CfgInitialize(InstancePtr, ConfigPtr);
}
#else
XArp_server_Config *XArp_server_LookupConfig(u16 DeviceId) {
	XArp_server_Config *ConfigPtr = NULL;

	int Index;

	for (Index = 0; Index < XPAR_XARP_SERVER_NUM_INSTANCES; Index++) {
		if (XArp_server_ConfigTable[Index].DeviceId == DeviceId) {
			ConfigPtr = &XArp_server_ConfigTable[Index];
			break;
		}
	}

	return ConfigPtr;
}

int XArp_server_Initialize(XArp_server *InstancePtr, u16 DeviceId) {
	XArp_server_Config *ConfigPtr;

	Xil_AssertNonvoid(InstancePtr != NULL);

	ConfigPtr = XArp_server_LookupConfig(DeviceId);
	if (ConfigPtr == NULL) {
		InstancePtr->IsReady = 0;
		return (XST_DEVICE_NOT_FOUND);
	}

	return XArp_server_CfgInitialize(InstancePtr, ConfigPtr);
}
#endif

#endif

