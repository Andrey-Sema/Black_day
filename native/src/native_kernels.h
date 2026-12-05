// Black Day native kernels (docs/CPP_MODULES.md). Pure computation over packed arrays: no
// engine singletons, no time, no randomness, no global state. Each kernel mirrors a GDScript
// reference bit for bit (same float widths, same order of operations, FMA contraction off).
#pragma once

#include "range_worker.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/rect2.hpp>
#include <godot_cpp/variant/vector2.hpp>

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

	// Experimental open-field settlement: spatial pushes, their rolling application, and
	// movement counters as a single transfer. This ABI is separate from the base kernels.
	int64_t field_motion_version() const { return 1; }
	godot::Array field_motion(const godot::PackedVector2Array &positions,
			const godot::PackedFloat64Array &radii, const godot::PackedFloat64Array &heights,
			const godot::PackedInt64Array &ids, const godot::PackedByteArray &flags,
			const godot::PackedVector2Array &previous_positions,
			const godot::PackedFloat64Array &speeds, const godot::PackedInt64Array &counters,
			const godot::Rect2 &bounds, const godot::PackedFloat64Array &rules,
			double max_body_radius, int64_t epoch);
	godot::Array field_motion_history(int64_t epoch) const;

	// Bump this when a kernel changes what it computes (NativeBridge checks it).
	int64_t version() const { return 2; }
	void set_execution(int64_t mode);
	int64_t worker_count() const { return used_two_ ? 2 : 1; }

protected:
	static void _bind_methods();

private:
	struct FieldHistory {
		int64_t id = 0;
		godot::Vector2 carry;
		godot::Vector2 later;
		godot::Vector2 last;
	};
	// Both histories are in stable id order. The older generation permits an exact exit
	// if the GDScript side rejects a response after the native computation finished.
	std::vector<FieldHistory> field_history_;
	std::vector<FieldHistory> field_scratch_;
	int64_t field_epoch_ = 0;
	int64_t field_older_epoch_ = 0;
	godot::PackedVector2Array field_vectors_;
	godot::PackedInt64Array field_counters_;

	// Scratch buffers, kept between calls (no allocation once warmed up).
	std::vector<int32_t> cell_start_;
	std::vector<int32_t> cell_items_;
	std::vector<int32_t> cell_of_;
	std::vector<int32_t> touching_;
	std::vector<int32_t> worker_touching_;
	int64_t execution_ = 0;
	bool used_two_ = false;
	RangeWorker worker_;
};

} // namespace blackday
