// Shared algorithm for NativeKernels and the resident battle owner. Positions
// remain read-only until every push has been computed. Dispatch is synchronous.
#pragma once
#include <godot_cpp/variant/vector2.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <vector>

namespace blackday::separation {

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

inline bool valid_length(double value) {
	return std::abs(value) <= kMaxLength;
}

inline int64_t cell_coord(double value) {
	return static_cast<int64_t>(std::floor(value / kCell));
}


// The living, copied side by side in cell order: neighbours are read from one stretch of
// memory instead of the owner's large records.
struct Body {
	godot::Vector2 at;
	double radius, height;
	int64_t id;
	int32_t index;
	bool settled;
};

struct Scratch {
	std::vector<Body> packed_;
	std::vector<uint8_t> flags_;
	std::vector<int32_t> cell_start_, cell_of_, touching_;

	template <class Pos, class Radius, class Height, class Id, class Flag, class Dispatch>
	bool find(int64_t count, Pos pos, Radius radius, Height height, Id id, Flag flag,
			double max_body_radius, double overlap_tolerance, int64_t max_pushes,
			godot::Vector2 *out, Dispatch dispatch) {
		if (count < 0 || count > std::numeric_limits<int32_t>::max() || max_pushes < 0 ||
				!valid_length(max_body_radius) || max_body_radius < 0.0 || !valid_length(overlap_tolerance)) return false;
		for (int64_t i = 0; i < count; ++i) out[i] = godot::Vector2();
		if (count == 0 || max_pushes == 0) return true;
		// Broad phase: bucket living, solid bodies by cell (counting sort over a bounding block).
		int64_t min_x = 0;
		int64_t min_y = 0;
		int64_t max_x = 0;
		int64_t max_y = 0;
		double first_height = 0.0;
		bool multiple_heights = false;
		bool first = true;
		// Positions and status are immutable until dispatch completes.
		flags_.resize(static_cast<size_t>(count));
		for (int64_t i = 0; i < count; ++i) {
			flags_[size_t(i)] = flag(i);
			if ((flags_[size_t(i)] & (kAlive | kSlips)) != kAlive) {
				continue;
			}
			if (!valid_length(pos(i).x) || !valid_length(pos(i).y) ||
					!valid_length(radius(i)) || radius(i) < 0.0 || !std::isfinite(height(i))) return false;
			const int64_t cx = cell_coord(pos(i).x);
			const int64_t cy = cell_coord(pos(i).y);
			if (first) {
				min_x = max_x = cx;
				min_y = max_y = cy;
				first_height = height(i);
				first = false;
			} else {
				min_x = std::min(min_x, cx);
				max_x = std::max(max_x, cx);
				min_y = std::min(min_y, cy);
				max_y = std::max(max_y, cy);
				multiple_heights = multiple_heights || height(i) != first_height;
			}
		}
		if (first) {
			return true;
		}
		const int64_t columns = max_x - min_x + 1;
		const int64_t rows = max_y - min_y + 1;
		// Bodies are clamped to the field: the block stays small. Guard against nonsense input.
		if (columns > kMaxCells / rows) return false;
		const size_t cells = static_cast<size_t>(columns * rows);
		cell_start_.assign(cells + 1, 0);
		cell_of_.resize(static_cast<size_t>(count));
		for (int64_t i = 0; i < count; ++i) {
			if ((flags_[size_t(i)] & (kAlive | kSlips)) != kAlive) {
				cell_of_[static_cast<size_t>(i)] = -1;
				continue;
			}
			const int64_t cell = (cell_coord(pos(i).y) - min_y) * columns + (cell_coord(pos(i).x) - min_x);
			cell_of_[static_cast<size_t>(i)] = static_cast<int32_t>(cell);
			cell_start_[static_cast<size_t>(cell)] += 1;
		}
		for (size_t c = 1; c < cells; ++c) {
			cell_start_[c] += cell_start_[c - 1];
		}
		cell_start_[cells] = cell_start_[cells - 1];
		packed_.resize(static_cast<size_t>(cell_start_[cells]));
		// Each prefix sum is the cell's exclusive end. Fill backwards so it becomes the
		// start of the cell without a second cursor array or a change to insertion order.
		for (int64_t i = count; i-- > 0;) {
			const int32_t cell = cell_of_[static_cast<size_t>(i)];
			if (cell >= 0) {
				packed_[static_cast<size_t>(--cell_start_[static_cast<size_t>(cell)])] = {pos(i), double(radius(i)),
						double(height(i)), int64_t(id(i)), static_cast<int32_t>(i), (flags_[size_t(i)] & kSettled) != 0};
			}
		}

		const size_t limit = static_cast<size_t>(std::min(max_pushes, count));
		const auto by_id = [this](int32_t a, int32_t b) { return packed_[size_t(a)].id < packed_[size_t(b)].id; };
		const auto solve = [&](int64_t begin, int64_t end, std::vector<int32_t> &touching) {
			for (int64_t i = begin; i < end; ++i) {
				if ((flags_[size_t(i)] & (kAlive | kLooks | kSlips)) != (kAlive | kLooks)) {
					continue;
				}
				// The GDScript reference, step by step (Movement.find_pushes): godot::Vector2 math in
				// single precision, scalars in double, the touching bodies in the order of their ids.
				const godot::Vector2 p = pos(i);
				const double r = radius(i);
				const double z = height(i);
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
							const Body &other = packed_[static_cast<size_t>(k)];
							if (other.index == i || (multiple_heights && z != other.height)) {
								continue;
							}
							const godot::Vector2 offset(p.x - other.at.x, p.y - other.at.y);
							const double dist_sq = static_cast<double>(offset.x * offset.x + offset.y * offset.y);
							if (dist_sq >= widest_sq) {
								continue;
							}
							const double reach = r + other.radius - overlap_tolerance;
							if (dist_sq >= reach * reach) {
								continue;
							}
							if (touching.size() == limit) {
								// Higher ids can no longer affect the sum once the heap is full.
								if (!by_id(k, touching.front())) continue;
								std::pop_heap(touching.begin(), touching.end(), by_id);
								touching.back() = k;
							} else {
								touching.push_back(k);
							}
							std::push_heap(touching.begin(), touching.end(), by_id);
						}
					}
				}
				// The world assigns unique ids. Sum exactly the retained neighbors in id order.
				std::sort_heap(touching.begin(), touching.end(), by_id);
				godot::Vector2 push = out[i];
				for (const int32_t k : touching) {
					const Body &other = packed_[size_t(k)];
					const godot::Vector2 offset = p - other.at;
					const double reach = r + other.radius - overlap_tolerance;
					const double dist = std::sqrt(static_cast<double>(offset.length_squared()));
					godot::Vector2 away;
					if (dist > 0.001) {
						away = offset / static_cast<real_t>(dist);
					} else {
						// Compare the ids directly: subtracting opposite signed extremes can overflow.
						const int direction = static_cast<int>(id(i) > other.id) - static_cast<int>(id(i) < other.id);
						away = godot::Vector2(static_cast<real_t>(direction), 0.0f);
					}
					const double share = other.settled ? 1.0 : 0.5;
					push = push + (away * static_cast<real_t>(reach - dist)) * static_cast<real_t>(share);
				}
				out[i] = push;
			}
		};
		dispatch(solve, touching_, cell_start_, cells);
		return true;
	}
};
} // namespace blackday::separation
