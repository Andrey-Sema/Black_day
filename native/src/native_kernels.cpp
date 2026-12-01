#include "native_kernels.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

namespace blackday {

namespace {

constexpr uint8_t kAlive = 1;
constexpr uint8_t kLooks = 2;
constexpr uint8_t kSettled = 4;
constexpr uint8_t kSlips = 8; // civilians: neither push nor are pushed
// Broad-phase cells (px). Any size gives the same answer: the candidates are sorted by id.
constexpr double kCell = 64.0;

int64_t cell_coord(double value) {
	return static_cast<int64_t>(std::floor(value / kCell));
}

} // namespace

void NativeKernels::_bind_methods() {
	ClassDB::bind_method(D_METHOD("separation_pushes", "positions", "radii", "heights", "ids",
								 "flags", "max_body_radius", "overlap_tolerance", "max_pushes"),
			&NativeKernels::separation_pushes);
	ClassDB::bind_method(D_METHOD("version"), &NativeKernels::version);
}

PackedVector2Array NativeKernels::separation_pushes(const PackedVector2Array &positions,
		const PackedFloat64Array &radii, const PackedFloat64Array &heights,
		const PackedInt64Array &ids, const PackedByteArray &flags, double max_body_radius,
		double overlap_tolerance, int64_t max_pushes) {
	const int64_t count = positions.size();
	PackedVector2Array result;
	ERR_FAIL_COND_V_MSG(radii.size() != count || heights.size() != count ||
					ids.size() != count || flags.size() != count,
			result, "separation_pushes: arrays of different lengths");
	ERR_FAIL_COND_V(max_pushes < 0, result);
	result.resize(count);
	Vector2 *out = result.ptrw();
	for (int64_t i = 0; i < count; ++i) {
		out[i] = Vector2();
	}
	if (count == 0) {
		return result;
	}
	const Vector2 *pos = positions.ptr();
	const double *radius = radii.ptr();
	const double *height = heights.ptr();
	const int64_t *id = ids.ptr();
	const uint8_t *flag = flags.ptr();

	// Broad phase: bucket the living bodies by cell (counting sort over a bounding block).
	int64_t min_x = 0;
	int64_t min_y = 0;
	int64_t max_x = 0;
	int64_t max_y = 0;
	bool first = true;
	for (int64_t i = 0; i < count; ++i) {
		if ((flag[i] & kAlive) == 0) {
			continue;
		}
		const int64_t cx = cell_coord(pos[i].x);
		const int64_t cy = cell_coord(pos[i].y);
		if (first) {
			min_x = max_x = cx;
			min_y = max_y = cy;
			first = false;
		} else {
			min_x = std::min(min_x, cx);
			max_x = std::max(max_x, cx);
			min_y = std::min(min_y, cy);
			max_y = std::max(max_y, cy);
		}
	}
	if (first) {
		return result;
	}
	const int64_t columns = max_x - min_x + 1;
	const int64_t rows = max_y - min_y + 1;
	// Bodies are clamped to the field: the block stays small. Guard against nonsense input.
	ERR_FAIL_COND_V_MSG(columns * rows > (int64_t(1) << 24), result,
			"separation_pushes: bodies spread over too many cells");
	const size_t cells = static_cast<size_t>(columns * rows);
	cell_start_.assign(cells + 1, 0);
	cell_of_.assign(static_cast<size_t>(count), -1);
	for (int64_t i = 0; i < count; ++i) {
		if ((flag[i] & kAlive) == 0) {
			continue;
		}
		const int64_t cell = (cell_coord(pos[i].y) - min_y) * columns + (cell_coord(pos[i].x) - min_x);
		cell_of_[static_cast<size_t>(i)] = static_cast<int32_t>(cell);
		cell_start_[static_cast<size_t>(cell) + 1] += 1;
	}
	for (size_t c = 0; c < cells; ++c) {
		cell_start_[c + 1] += cell_start_[c];
	}
	cell_items_.assign(static_cast<size_t>(cell_start_[cells]), 0);
	std::vector<int32_t> fill(cell_start_.begin(), cell_start_.end() - 1);
	for (int64_t i = 0; i < count; ++i) {
		const int32_t cell = cell_of_[static_cast<size_t>(i)];
		if (cell >= 0) {
			cell_items_[static_cast<size_t>(fill[static_cast<size_t>(cell)]++)] =
					static_cast<int32_t>(i);
		}
	}

	for (int64_t i = 0; i < count; ++i) {
		if ((flag[i] & kAlive) == 0 || (flag[i] & kLooks) == 0 || (flag[i] & kSlips) != 0) {
			continue;
		}
		// The GDScript reference, step by step (Movement.find_pushes): Vector2 math in
		// single precision, scalars in double, the touching bodies in the order of their ids.
		const Vector2 p = pos[i];
		const double r = radius[i];
		const double widest = r + max_body_radius - overlap_tolerance;
		const double widest_sq = widest * widest;
		const int64_t x0 = std::max(cell_coord(static_cast<double>(p.x) - widest), min_x);
		const int64_t x1 = std::min(cell_coord(static_cast<double>(p.x) + widest), max_x);
		const int64_t y0 = std::max(cell_coord(static_cast<double>(p.y) - widest), min_y);
		const int64_t y1 = std::min(cell_coord(static_cast<double>(p.y) + widest), max_y);
		touching_.clear();
		for (int64_t cy = y0; cy <= y1; ++cy) {
			for (int64_t cx = x0; cx <= x1; ++cx) {
				const size_t cell = static_cast<size_t>((cy - min_y) * columns + (cx - min_x));
				for (int32_t k = cell_start_[cell]; k < cell_start_[cell + 1]; ++k) {
					const int32_t j = cell_items_[static_cast<size_t>(k)];
					if (j == i) {
						continue;
					}
					const Vector2 offset = p - pos[j];
					const double dist_sq = static_cast<double>(offset.length_squared());
					if (dist_sq >= widest_sq) {
						continue;
					}
					const double reach = r + radius[j] - overlap_tolerance;
					if (dist_sq >= reach * reach) {
						continue;
					}
					if (height[i] != height[j] || (flag[j] & kSlips) != 0) {
						continue;
					}
					touching_.push_back(j);
				}
			}
		}
		std::sort(touching_.begin(), touching_.end(),
				[id](int32_t a, int32_t b) { return id[a] < id[b]; });
		const size_t used = std::min(touching_.size(), static_cast<size_t>(max_pushes));
		Vector2 push = out[i];
		for (size_t t = 0; t < used; ++t) {
			const int32_t j = touching_[t];
			const Vector2 offset = p - pos[j];
			const double reach = r + radius[j] - overlap_tolerance;
			const double dist = std::sqrt(static_cast<double>(offset.length_squared()));
			Vector2 away;
			if (dist > 0.001) {
				away = offset / static_cast<real_t>(dist);
			} else {
				const int64_t gap = id[i] - id[j];
				away = Vector2(static_cast<real_t>(gap > 0 ? 1.0 : (gap < 0 ? -1.0 : 0.0)), 0.0f);
			}
			const double share = (flag[j] & kSettled) != 0 ? 1.0 : 0.5;
			push = push + (away * static_cast<real_t>(reach - dist)) * static_cast<real_t>(share);
		}
		out[i] = push;
	}
	return result;
}

} // namespace blackday
