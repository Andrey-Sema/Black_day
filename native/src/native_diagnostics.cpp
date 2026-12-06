#include "native_diagnostics.h"

#include <godot_cpp/core/class_db.hpp>
#include <cstdint>

#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
#endif

namespace blackday {

void NativeDiagnostics::_bind_methods() {
	godot::ClassDB::bind_method(godot::D_METHOD("process_memory"),
			&NativeDiagnostics::process_memory);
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

} // namespace blackday
