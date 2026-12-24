#pragma once

// Windows only: what a program without administrator rights may do to the running game, and
// where its libraries come from (docs/ANTICHEAT.md). Every step may fail quietly: the game
// plays on, NativeDiagnostics reports what holds.

#ifdef _WIN32
#include <windows.h>

#include <aclapi.h>
#include <sddl.h>

#ifdef _MSC_VER
#pragma comment(lib, "advapi32.lib")
#endif

namespace blackday::process_shield {

inline bool &held() {
	static bool value = false;
	return value;
}

// Others may look at the process, wait for it and end it (the task manager, our updater); they may
// not read or write its memory, start threads in it or take its handles. Administrators and
// the system keep full access: IntegrityGuard watches for their tools. The last entry holds
// the owner to the same: otherwise he simply gives himself the rights back.
inline bool close_memory() {
	constexpr const wchar_t *RIGHTS =
			L"D:P(A;;0x101401;;;WD)(A;;0x1fffff;;;SY)(A;;0x1fffff;;;BA)(A;;0x101401;;;OW)";
	PSECURITY_DESCRIPTOR text = nullptr;
	if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(RIGHTS, SDDL_REVISION_1, &text, nullptr)) {
		return false;
	}
	BOOL present = FALSE, defaulted = FALSE;
	PACL list = nullptr;
	bool done = GetSecurityDescriptorDacl(text, &present, &list, &defaulted) && present && list;
	done = done && SetSecurityInfo(GetCurrentProcess(), SE_KERNEL_OBJECT,
			DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION, nullptr, nullptr, list,
			nullptr) == ERROR_SUCCESS;
	LocalFree(text);
	return done;
}

// A library is looked for in the system folder first and never in the working folder: a
// version.dll put beside the game is not picked up by whatever loads after this.
inline void system_libraries_first() {
	SetDllDirectoryW(L"");
	using Policy = BOOL(WINAPI *)(int, PVOID, SIZE_T);
	const auto kernel = GetModuleHandleW(L"kernel32.dll");
	const auto found = kernel ? GetProcAddress(kernel, "SetProcessMitigationPolicy") : nullptr;
	if (!found) return;
	const auto set = reinterpret_cast<Policy>(reinterpret_cast<void *>(found));
	DWORD prefer_system32 = 4; // PROCESS_MITIGATION_IMAGE_LOAD_POLICY.PreferSystem32Images
	set(10 /* ProcessImageLoadPolicy */, &prefer_system32, sizeof(prefer_system32));
}

inline void raise() {
#ifndef DEBUG_ENABLED
	system_libraries_first();
	held() = close_memory();
#endif
}

} // namespace blackday::process_shield
#endif
