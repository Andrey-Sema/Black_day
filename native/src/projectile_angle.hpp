#pragma once

#include <cmath>
#include <godot_cpp/variant/vector2.hpp>

#ifdef _WIN32
#include <gdextension_interface.h>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/string_name.hpp>
#endif

namespace blackday::projectile_angle {

#ifdef _WIN32
inline GDExtensionPtrBuiltInMethod engine_from_angle = nullptr;

inline bool bind() {
	const godot::StringName method("from_angle");
	// Pinned Godot 4.7 API for the static Vector2.from_angle(float);
	// the ptrcall representation of a Variant float is double.
	engine_from_angle = godot::gdextension_interface::variant_get_ptr_builtin_method(
			GDEXTENSION_VARIANT_TYPE_VECTOR2, method._native_ptr(), 889263119);
	return engine_from_angle != nullptr;
}
#endif

inline godot::Vector2 direction(float angle) {
#ifdef _WIN32
	// The game registers battle owners only after this engine method binds.
	// Invoke the same engine binary as GDScript, not the Windows DLL's CRT.
	const double encoded = angle;
	const GDExtensionConstTypePtr args[] = { &encoded };
	godot::Vector2 result;
	engine_from_angle(nullptr, args, &result, 1);
	return result;
#else
	return godot::Vector2(std::cos(angle), std::sin(angle));
#endif
}

} // namespace blackday::projectile_angle
