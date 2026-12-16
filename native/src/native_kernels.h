// Black Day native kernels (docs/CPP_MODULES.md). Pure computation over packed arrays: no
// engine singletons, no time, no randomness, no global state. Each kernel mirrors a GDScript
// reference bit for bit (same float widths, same order of operations, FMA contraction off).
#pragma once

#include "range_worker.h"
#include "separation_kernel.hpp"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <cstdint>
#include <vector>

namespace blackday {

class NativeKernels : public godot::RefCounted {
	GDCLASS(NativeKernels, godot::RefCounted)

public:
	// Movement.find_pushes: the separation push of every body that looks for overlaps this
	// tick (flag bit 2), zero for the others.
	godot::PackedVector2Array separation_pushes(
			const godot::PackedVector2Array &positions,
			const godot::PackedFloat64Array &radii,
			const godot::PackedFloat64Array &heights,
			const godot::PackedInt64Array &ids,
			const godot::PackedByteArray &flags,
			double max_body_radius,
			double overlap_tolerance,
			int64_t max_pushes);

	// Bump this when a kernel changes what it computes (NativeBridge checks it).
	int64_t version() const { return 2; }
	// The full Git SHA this library was built from (scons blackday_commit=<sha>), or an empty
	// string for an unstamped build. tools/release/release_check.py reads the same marker
	// straight from the file and requires it to match the game's commit.
	godot::String build_commit() const;
	void set_execution(int64_t mode);
	int64_t worker_count() const { return used_two_ ? 2 : 1; }

protected:
	static void _bind_methods();

private:
	// Scratch buffers, kept between calls (no allocation once warmed up).
	separation::Scratch scratch_;
	std::vector<int32_t> worker_touching_;
	int64_t execution_ = 0;
	bool used_two_ = false;
	RangeWorker worker_;
};

} // namespace blackday
