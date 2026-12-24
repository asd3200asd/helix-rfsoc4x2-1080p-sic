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
#include "xldpc_tx_enc.h"

extern XLdpc_tx_enc_Config XLdpc_tx_enc_ConfigTable[];

#ifdef SDT
XLdpc_tx_enc_Config *XLdpc_tx_enc_LookupConfig(UINTPTR BaseAddress) {
	XLdpc_tx_enc_Config *ConfigPtr = NULL;

	int Index;

	for (Index = (u32)0x0; XLdpc_tx_enc_ConfigTable[Index].Name != NULL; Index++) {
		if (!BaseAddress || XLdpc_tx_enc_ConfigTable[Index].Ctrl_BaseAddress == BaseAddress) {
			ConfigPtr = &XLdpc_tx_enc_ConfigTable[Index];
			break;
		}
	}

	return ConfigPtr;
}

int XLdpc_tx_enc_Initialize(XLdpc_tx_enc *InstancePtr, UINTPTR BaseAddress) {
	XLdpc_tx_enc_Config *ConfigPtr;

	Xil_AssertNonvoid(InstancePtr != NULL);

	ConfigPtr = XLdpc_tx_enc_LookupConfig(BaseAddress);
	if (ConfigPtr == NULL) {
		InstancePtr->IsReady = 0;
		return (XST_DEVICE_NOT_FOUND);
	}

	return XLdpc_tx_enc_CfgInitialize(InstancePtr, ConfigPtr);
}
#else
XLdpc_tx_enc_Config *XLdpc_tx_enc_LookupConfig(u16 DeviceId) {
	XLdpc_tx_enc_Config *ConfigPtr = NULL;

	int Index;

	for (Index = 0; Index < XPAR_XLDPC_TX_ENC_NUM_INSTANCES; Index++) {
		if (XLdpc_tx_enc_ConfigTable[Index].DeviceId == DeviceId) {
			ConfigPtr = &XLdpc_tx_enc_ConfigTable[Index];
			break;
		}
	}

	return ConfigPtr;
}

int XLdpc_tx_enc_Initialize(XLdpc_tx_enc *InstancePtr, u16 DeviceId) {
	XLdpc_tx_enc_Config *ConfigPtr;

	Xil_AssertNonvoid(InstancePtr != NULL);

	ConfigPtr = XLdpc_tx_enc_LookupConfig(DeviceId);
	if (ConfigPtr == NULL) {
		InstancePtr->IsReady = 0;
		return (XST_DEVICE_NOT_FOUND);
	}

	return XLdpc_tx_enc_CfgInitialize(InstancePtr, ConfigPtr);
}
#endif

#endif

