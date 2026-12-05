#include "native_kernels.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <algorithm>
#include <cmath>
#include <limits>

using namespace godot;

namespace blackday {

namespace {

constexpr uint8_t kAlive = 1;
constexpr uint8_t kLooks = 2;
constexpr uint8_t kSettled = 4;
constexpr uint8_t kSlips = 8; // civilians: neither push nor are pushed
// Broad-phase cells (px). Any size gives the same answer: the candidates are sorted by id.
constexpr double kCell = 64.0;
constexpr int64_t kMaxCells = int64_t{1} << 24;
// Far outside any battlefield. Keeps the coordinate, search bounds and Vector2 length
// calculations representable even when several input lengths are added together.
constexpr double kMaxLength = static_cast<double>(int64_t{1} << 40);

bool valid_length(double value) {
	return std::abs(value) <= kMaxLength;
}

int64_t cell_coord(double value) {
	return static_cast<int64_t>(std::floor(value / kCell));
}

} // namespace

void NativeKernels::_bind_methods() {
	ClassDB::bind_method(D_METHOD("separation_pushes", "positions", "radii", "heights", "ids",
								 "flags", "max_body_radius", "overlap_tolerance", "max_pushes"),
			&NativeKernels::separation_pushes);
	ClassDB::bind_method(D_METHOD("version"), &NativeKernels::version);
	ClassDB::bind_method(D_METHOD("field_motion_version"), &NativeKernels::field_motion_version);
	ClassDB::bind_method(D_METHOD("field_motion", "positions", "radii", "heights", "ids",
							 "flags", "previous_positions", "speeds", "counters", "bounds",
							 "rules", "max_body_radius", "epoch"),
			&NativeKernels::field_motion);
	ClassDB::bind_method(D_METHOD("field_motion_history", "epoch"),
			&NativeKernels::field_motion_history);
	ClassDB::bind_method(D_METHOD("set_execution", "mode"), &NativeKernels::set_execution);
	ClassDB::bind_method(D_METHOD("worker_count"), &NativeKernels::worker_count);
}

void NativeKernels::set_execution(int64_t mode) {
	execution_ = mode >= 0 && mode <= 2 ? mode : 0;
}

PackedVector2Array NativeKernels::separation_pushes(const PackedVector2Array &positions,
		const PackedFloat64Array &radii, const PackedFloat64Array &heights,
		const PackedInt64Array &ids, const PackedByteArray &flags, double max_body_radius,
		double overlap_tolerance, int64_t max_pushes) {
	used_two_ = false;
	const int64_t count = positions.size();
	PackedVector2Array result;
	ERR_FAIL_COND_V_MSG(radii.size() != count || heights.size() != count ||
					ids.size() != count || flags.size() != count,
			result, "separation_pushes: arrays of different lengths");
	ERR_FAIL_COND_V_MSG(count > std::numeric_limits<int32_t>::max(), result,
			"separation_pushes: too many bodies for the grid indices");
	ERR_FAIL_COND_V(max_pushes < 0, result);
	ERR_FAIL_COND_V_MSG(!valid_length(max_body_radius) || max_body_radius < 0.0 ||
					!valid_length(overlap_tolerance),
			result, "separation_pushes: invalid search lengths");
	ERR_FAIL_COND_V_MSG(result.resize(count) != 0, PackedVector2Array(),
			"separation_pushes: could not allocate the result");
	Vector2 *out = result.ptrw();
	for (int64_t i = 0; i < count; ++i) {
		out[i] = Vector2();
	}
	if (count == 0 || max_pushes == 0) {
		return result;
	}
	const Vector2 *pos = positions.ptr();
	const double *radius = radii.ptr();
	const double *height = heights.ptr();
	const int64_t *id = ids.ptr();
	const uint8_t *flag = flags.ptr();

	// Broad phase: bucket living, solid bodies by cell (counting sort over a bounding block).
	int64_t min_x = 0;
	int64_t min_y = 0;
	int64_t max_x = 0;
	int64_t max_y = 0;
	double first_height = 0.0;
	bool multiple_heights = false;
	bool first = true;
	for (int64_t i = 0; i < count; ++i) {
		if ((flag[i] & (kAlive | kSlips)) != kAlive) {
			continue;
		}
		ERR_FAIL_COND_V_MSG(!valid_length(pos[i].x) || !valid_length(pos[i].y) ||
						!valid_length(radius[i]) || radius[i] < 0.0 || !std::isfinite(height[i]),
				PackedVector2Array(), "separation_pushes: invalid body geometry");
		const int64_t cx = cell_coord(pos[i].x);
		const int64_t cy = cell_coord(pos[i].y);
		if (first) {
			min_x = max_x = cx;
			min_y = max_y = cy;
			first_height = height[i];
			first = false;
		} else {
			min_x = std::min(min_x, cx);
			max_x = std::max(max_x, cx);
			min_y = std::min(min_y, cy);
			max_y = std::max(max_y, cy);
			multiple_heights = multiple_heights || height[i] != first_height;
		}
	}
	if (first) {
		return result;
	}
	const int64_t columns = max_x - min_x + 1;
	const int64_t rows = max_y - min_y + 1;
	// Bodies are clamped to the field: the block stays small. Guard against nonsense input.
	ERR_FAIL_COND_V_MSG(columns > kMaxCells / rows, PackedVector2Array(),
			"separation_pushes: bodies spread over too many cells");
	const size_t cells = static_cast<size_t>(columns * rows);
	cell_start_.assign(cells + 1, 0);
	cell_of_.resize(static_cast<size_t>(count));
	for (int64_t i = 0; i < count; ++i) {
		if ((flag[i] & (kAlive | kSlips)) != kAlive) {
			cell_of_[static_cast<size_t>(i)] = -1;
			continue;
		}
		const int64_t cell = (cell_coord(pos[i].y) - min_y) * columns + (cell_coord(pos[i].x) - min_x);
		cell_of_[static_cast<size_t>(i)] = static_cast<int32_t>(cell);
		cell_start_[static_cast<size_t>(cell)] += 1;
	}
	for (size_t c = 1; c < cells; ++c) {
		cell_start_[c] += cell_start_[c - 1];
	}
	cell_start_[cells] = cell_start_[cells - 1];
	cell_items_.resize(static_cast<size_t>(cell_start_[cells]));
	// Each prefix sum is the cell's exclusive end. Fill backwards so it becomes the
	// start of the cell without a second cursor array or a change to insertion order.
	for (int64_t i = count; i-- > 0;) {
		const int32_t cell = cell_of_[static_cast<size_t>(i)];
		if (cell >= 0) {
			cell_items_[static_cast<size_t>(--cell_start_[static_cast<size_t>(cell)])] =
					static_cast<int32_t>(i);
		}
	}

	const size_t limit = static_cast<size_t>(std::min(max_pushes, count));
	const auto by_id = [id](int32_t a, int32_t b) { return id[a] < id[b]; };
	const auto solve = [&](int64_t begin, int64_t end, std::vector<int32_t> &touching) {
		for (int64_t i = begin; i < end; ++i) {
			if ((flag[i] & kAlive) == 0 || (flag[i] & kLooks) == 0 || (flag[i] & kSlips) != 0) {
				continue;
			}
			// The GDScript reference, step by step (Movement.find_pushes): Vector2 math in
			// single precision, scalars in double, the touching bodies in the order of their ids.
			const Vector2 p = pos[i];
			const double r = radius[i];
			const double z = height[i];
			const double widest = r + max_body_radius - overlap_tolerance;
			const double widest_sq = widest * widest;
			const int64_t x0 = std::max(cell_coord(static_cast<double>(p.x) - widest), min_x);
			const int64_t x1 = std::min(cell_coord(static_cast<double>(p.x) + widest), max_x);
			const int64_t y0 = std::max(cell_coord(static_cast<double>(p.y) - widest), min_y);
			const int64_t y1 = std::min(cell_coord(static_cast<double>(p.y) + widest), max_y);
			touching.clear();
			for (int64_t cy = y0; cy <= y1; ++cy) {
				for (int64_t cx = x0; cx <= x1; ++cx) {
					const size_t cell = static_cast<size_t>((cy - min_y) * columns + (cx - min_x));
					for (int32_t k = cell_start_[cell]; k < cell_start_[cell + 1]; ++k) {
						const int32_t j = cell_items_[static_cast<size_t>(k)];
						if (j == i || (multiple_heights && z != height[j])) {
							continue;
						}
						// Higher ids can no longer affect the sum once the heap is full.
						if (touching.size() == limit && !by_id(j, touching.front())) {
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
						if (touching.size() == limit) {
							std::pop_heap(touching.begin(), touching.end(), by_id);
							touching.back() = j;
						} else {
							touching.push_back(j);
						}
						std::push_heap(touching.begin(), touching.end(), by_id);
					}
				}
			}
			// The world assigns unique ids. Sum exactly the retained neighbors in id order.
			std::sort_heap(touching.begin(), touching.end(), by_id);
			Vector2 push = out[i];
			for (const int32_t j : touching) {
				const Vector2 offset = p - pos[j];
				const double reach = r + radius[j] - overlap_tolerance;
				const double dist = std::sqrt(static_cast<double>(offset.length_squared()));
				Vector2 away;
				if (dist > 0.001) {
					away = offset / static_cast<real_t>(dist);
				} else {
					// Compare the ids directly: subtracting opposite signed extremes can overflow.
					const int direction = static_cast<int>(id[i] > id[j]) - static_cast<int>(id[i] < id[j]);
					away = Vector2(static_cast<real_t>(direction), 0.0f);
				}
				const double share = (flag[j] & kSettled) != 0 ? 1.0 : 0.5;
				push = push + (away * static_cast<real_t>(reach - dist)) * static_cast<real_t>(share);
			}
			out[i] = push;
		}
	};
	// Low-population and dispersed fights do not justify waking a second worker.
	// This mode is opt-in until end-to-end device measurements justify it.
	bool parallel = execution_ == 1 && count >= 2;
	if (execution_ == 2 && count >= 512 && std::thread::hardware_concurrency() > 2) {
		int64_t rough_work = 0;
		for (size_t c = 0; c < cells && rough_work < 14000; ++c) {
			const int64_t n = cell_start_[c + 1] - cell_start_[c];
			rough_work += n * n;
		}
		parallel = rough_work >= 14000;
	}
	if (parallel) {
		const int64_t split = count / 2;
		auto second = [&] { solve(split, count, worker_touching_); };
		if (worker_.submit(second)) {
			used_two_ = true;
			solve(0, split, touching_);
			worker_.wait();
			return result;
		}
	}
	solve(0, count, touching_);
	return result;
}

} // namespace blackday
