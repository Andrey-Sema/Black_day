#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace blackday {

// The signature of the game's local files (src/data/seal.gd). The key lives here and not in a
// script: scripts are read out of an exported PCK in a minute, this library has to be reverse
// engineered (docs/ANTICHEAT.md).
class NativeSeal : public godot::RefCounted {
	GDCLASS(NativeSeal, godot::RefCounted)

public:
	// HMAC-SHA256 of the payload with the game's key, hex.
	godot::String signature(const godot::PackedByteArray &payload) const;
	// The same with a given key, for the tests' known vectors.
	static godot::String hmac(const godot::PackedByteArray &key, const godot::PackedByteArray &payload);

protected:
	static void _bind_methods();
};

} // namespace blackday
