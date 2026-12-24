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
#include "xudp.h"

extern XUdp_Config XUdp_ConfigTable[];

#ifdef SDT
XUdp_Config *XUdp_LookupConfig(UINTPTR BaseAddress) {
	XUdp_Config *ConfigPtr = NULL;

	int Index;

	for (Index = (u32)0x0; XUdp_ConfigTable[Index].Name != NULL; Index++) {
		if (!BaseAddress || XUdp_ConfigTable[Index].S_axilite_BaseAddress == BaseAddress) {
			ConfigPtr = &XUdp_ConfigTable[Index];
			break;
		}
	}

	return ConfigPtr;
}

int XUdp_Initialize(XUdp *InstancePtr, UINTPTR BaseAddress) {
	XUdp_Config *ConfigPtr;

	Xil_AssertNonvoid(InstancePtr != NULL);

	ConfigPtr = XUdp_LookupConfig(BaseAddress);
	if (ConfigPtr == NULL) {
		InstancePtr->IsReady = 0;
		return (XST_DEVICE_NOT_FOUND);
	}

	return XUdp_CfgInitialize(InstancePtr, ConfigPtr);
}
#else
XUdp_Config *XUdp_LookupConfig(u16 DeviceId) {
	XUdp_Config *ConfigPtr = NULL;

	int Index;

	for (Index = 0; Index < XPAR_XUDP_NUM_INSTANCES; Index++) {
		if (XUdp_ConfigTable[Index].DeviceId == DeviceId) {
			ConfigPtr = &XUdp_ConfigTable[Index];
			break;
		}
	}

	return ConfigPtr;
}

int XUdp_Initialize(XUdp *InstancePtr, u16 DeviceId) {
	XUdp_Config *ConfigPtr;

	Xil_AssertNonvoid(InstancePtr != NULL);

	ConfigPtr = XUdp_LookupConfig(DeviceId);
	if (ConfigPtr == NULL) {
		InstancePtr->IsReady = 0;
		return (XST_DEVICE_NOT_FOUND);
	}

	return XUdp_CfgInitialize(InstancePtr, ConfigPtr);
}
#endif

#endif

