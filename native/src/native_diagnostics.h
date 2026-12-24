#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace blackday {

class NativeDiagnostics : public godot::RefCounted {
	GDCLASS(NativeDiagnostics, godot::RefCounted)

public:
	godot::Dictionary process_memory() const;
	godot::Dictionary environment() const;
	// Whether other programs are kept out of this process (process_shield.hpp).
	bool shielded() const;

protected:
	static void _bind_methods();
};

} // namespace blackday
