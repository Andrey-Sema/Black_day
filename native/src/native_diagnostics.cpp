#include "native_diagnostics.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <cstdint>

#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
#include <tlhelp32.h>
#include "process_shield.hpp"
#endif

namespace blackday {

void NativeDiagnostics::_bind_methods() {
	godot::ClassDB::bind_method(godot::D_METHOD("process_memory"),
			&NativeDiagnostics::process_memory);
	godot::ClassDB::bind_method(godot::D_METHOD("environment"),
			&NativeDiagnostics::environment);
	godot::ClassDB::bind_method(godot::D_METHOD("shielded"), &NativeDiagnostics::shielded);
}

bool NativeDiagnostics::shielded() const {
#ifdef _WIN32
	return process_shield::held();
#else
	return false;
#endif
}

godot::Dictionary NativeDiagnostics::process_memory() const {
	godot::Dictionary result;
#ifdef _WIN32
	PROCESS_MEMORY_COUNTERS counters{};
	counters.cb = static_cast<DWORD>(sizeof(counters));
	if (K32GetProcessMemoryInfo(GetCurrentProcess(), &counters, counters.cb)) {
		result["process_ram_bytes"] = static_cast<int64_t>(counters.WorkingSetSize);
		result["process_ram_peak_bytes"] = static_cast<int64_t>(counters.PeakWorkingSetSize);
	}
#endif
	return result;
}

// What IntegrityGuard (src/core/integrity_guard.gd) checks on Windows: whether a debugger is
// attached, the base names of the modules loaded into this process (Cheat Engine injects
// speedhack and vehdebug DLLs) and the names of running processes. The names are matched against
// known cheat tools in GDScript and are never logged or sent as a whole.
godot::Dictionary NativeDiagnostics::environment() const {
	godot::Dictionary result;
#ifdef _WIN32
	HANDLE self = GetCurrentProcess();
	BOOL remote = FALSE;
	CheckRemoteDebuggerPresent(self, &remote);
	result["debugger"] = IsDebuggerPresent() != 0 || remote != 0;

	// Libraries that lie beside the game: only its own belong there (IntegrityProbes.planted).
	godot::PackedStringArray beside;
	wchar_t home[MAX_PATH];
	const DWORD length = GetModuleFileNameW(nullptr, home, MAX_PATH);
	const godot::String folder = length > 0 && length < MAX_PATH ?
			godot::String(home).get_base_dir().to_lower() : godot::String();

	godot::PackedStringArray modules;
	HMODULE handles[1024];
	DWORD needed = 0;
	if (K32EnumProcessModules(self, handles, static_cast<DWORD>(sizeof(handles)), &needed)) {
		DWORD count = needed / static_cast<DWORD>(sizeof(HMODULE));
		if (count > 1024) {
			count = 1024;
		}
		for (DWORD i = 0; i < count; ++i) {
			wchar_t name[MAX_PATH];
			if (K32GetModuleBaseNameW(self, handles[i], name, MAX_PATH) > 0) {
				modules.push_back(godot::String(name).to_lower());
			}
			wchar_t path[MAX_PATH];
			const DWORD size = i > 0 ? GetModuleFileNameW(handles[i], path, MAX_PATH) : 0;
			if (size > 0 && size < MAX_PATH && !folder.is_empty() &&
					godot::String(path).get_base_dir().to_lower() == folder) {
				beside.push_back(godot::String(path).get_file().to_lower());
			}
		}
	}
	result["modules"] = modules;
	result["beside"] = beside;

	godot::PackedStringArray processes;
	HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
	if (snapshot != INVALID_HANDLE_VALUE) {
		PROCESSENTRY32W entry{};
		entry.dwSize = static_cast<DWORD>(sizeof(entry));
		for (BOOL more = Process32FirstW(snapshot, &entry); more;
				more = Process32NextW(snapshot, &entry)) {
			processes.push_back(godot::String(entry.szExeFile).to_lower());
		}
		CloseHandle(snapshot);
	}
	result["processes"] = processes;
#endif
	return result;
}

} // namespace blackday
