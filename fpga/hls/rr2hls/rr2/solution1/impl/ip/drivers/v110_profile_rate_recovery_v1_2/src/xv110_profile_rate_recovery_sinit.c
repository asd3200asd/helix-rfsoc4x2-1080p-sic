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
#include "xv110_profile_rate_recovery.h"

extern XV110_profile_rate_recovery_Config XV110_profile_rate_recovery_ConfigTable[];

#ifdef SDT
XV110_profile_rate_recovery_Config *XV110_profile_rate_recovery_LookupConfig(UINTPTR BaseAddress) {
	XV110_profile_rate_recovery_Config *ConfigPtr = NULL;

	int Index;

	for (Index = (u32)0x0; XV110_profile_rate_recovery_ConfigTable[Index].Name != NULL; Index++) {
		if (!BaseAddress || XV110_profile_rate_recovery_ConfigTable[Index].Ctrl_BaseAddress == BaseAddress) {
			ConfigPtr = &XV110_profile_rate_recovery_ConfigTable[Index];
			break;
		}
	}

	return ConfigPtr;
}

int XV110_profile_rate_recovery_Initialize(XV110_profile_rate_recovery *InstancePtr, UINTPTR BaseAddress) {
	XV110_profile_rate_recovery_Config *ConfigPtr;

	Xil_AssertNonvoid(InstancePtr != NULL);

	ConfigPtr = XV110_profile_rate_recovery_LookupConfig(BaseAddress);
	if (ConfigPtr == NULL) {
		InstancePtr->IsReady = 0;
		return (XST_DEVICE_NOT_FOUND);
	}

	return XV110_profile_rate_recovery_CfgInitialize(InstancePtr, ConfigPtr);
}
#else
XV110_profile_rate_recovery_Config *XV110_profile_rate_recovery_LookupConfig(u16 DeviceId) {
	XV110_profile_rate_recovery_Config *ConfigPtr = NULL;

	int Index;

	for (Index = 0; Index < XPAR_XV110_PROFILE_RATE_RECOVERY_NUM_INSTANCES; Index++) {
		if (XV110_profile_rate_recovery_ConfigTable[Index].DeviceId == DeviceId) {
			ConfigPtr = &XV110_profile_rate_recovery_ConfigTable[Index];
			break;
		}
	}

	return ConfigPtr;
}

int XV110_profile_rate_recovery_Initialize(XV110_profile_rate_recovery *InstancePtr, u16 DeviceId) {
	XV110_profile_rate_recovery_Config *ConfigPtr;

	Xil_AssertNonvoid(InstancePtr != NULL);

	ConfigPtr = XV110_profile_rate_recovery_LookupConfig(DeviceId);
	if (ConfigPtr == NULL) {
		InstancePtr->IsReady = 0;
		return (XST_DEVICE_NOT_FOUND);
	}

	return XV110_profile_rate_recovery_CfgInitialize(InstancePtr, ConfigPtr);
}
#endif

#endif

