#pragma once
#include <godot_cpp/variant/rect2.hpp>

#include <algorithm>
#include <cmath>
#include <vector>

namespace blackday {

// Slots refer to a stable actor/squad arena, never pointers into a vector.
// Body and anchor indices advance separately in command order. Bucket scans
// follow SpatialHash (row, column, insertion order). Never iterate hash tables.
class BattleGrid {
	using Vec = godot::Vector2;
	int columns = 0, rows = 0, left = 0, top = 0;
	double width = 0;
	std::vector<std::vector<size_t>> buckets;
	std::vector<size_t> scratch;

	int column(double x) const {
		return std::clamp(int(std::floor(x / width)) - left, 0, columns - 1);
	}
	int row(double y) const {
		return std::clamp(int(std::floor(y / width)) - top, 0, rows - 1);
	}
	size_t cell(Vec at) const { return size_t(row(at.y) * columns + column(at.x)); }

public:
	bool configure(godot::Rect2 area, double span) {
		if (span < 1 || span > 1024 || !std::isfinite(span)) return false;
		width = span;
		left = int(std::floor(area.position.x / width));
		top = int(std::floor(area.position.y / width));
		columns = int(std::floor(area.get_end().x / width)) - left + 1;
		rows = int(std::floor(area.get_end().y / width)) - top + 1;
		if (columns < 1 || rows < 1 || int64_t(columns) * rows > 65536) return false;
		buckets.resize(size_t(columns * rows));
		return true;
	}

	void insert(Vec at, size_t slot) {
		buckets[cell(at)].push_back(slot);
	}

	void move(Vec from, Vec to, size_t slot) {
		if (cell(from) == cell(to)) return;
		auto &bucket = buckets[cell(from)];
		const auto i = std::find(bucket.begin(), bucket.end(), slot);
		if (i != bucket.end()) bucket.erase(i);
		insert(to, slot);
	}

	// Read-only scans can visit buckets directly without copying their slots.
	// Visitors must not move bodies or otherwise mutate the grid.
	template<class Visitor>
	void visit_buckets(Vec center, double radius, Visitor visit) const {
		const int x1 = column(center.x + radius), y1 = row(center.y + radius);
		const int x0 = column(center.x - radius), y0 = row(center.y - radius);
		for (int y = y0; y <= y1; ++y) {
			for (int x = x0; x <= x1; ++x) {
				visit(buckets[size_t(y * columns + x)]);
			}
		}
	}

	const std::vector<size_t> &query(Vec center, double radius) {
		scratch.clear();
		visit_buckets(center, radius, [&](const auto &bucket) {
			scratch.insert(scratch.end(), bucket.begin(), bucket.end());
		});
		return scratch;
	}
};
} // namespace blackday
