#pragma once
#include <godot_cpp/variant/rect2.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace blackday {

// Slots refer to a stable actor/squad arena, never pointers into a vector.
// Body and anchor indices advance separately in command order. Bucket scans
// follow SpatialHash (row, column, insertion order). Never iterate hash tables.
class BattleGrid {
	using Vec = godot::Vector2;
	int columns = 0, rows = 0, left = 0, top = 0;
	double width = 0;
	using Buckets = std::vector<std::vector<size_t>>;
	Buckets buckets, sides[2];
	std::vector<unsigned char> teams;
	// Team slots are stable. Keep their current cell so each movement only
	// converts the destination to grid coordinates.
	std::vector<size_t> locations;

	static void relocate(Buckets &index, size_t src, size_t dst, size_t slot) {
		auto &bucket = index[src];
		const auto i = std::find(bucket.begin(), bucket.end(), slot);
		if (i != bucket.end()) bucket.erase(i);
		index[dst].push_back(slot);
	}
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

	// Bodies and squads have immutable teams and consecutive slots.
	void insert_team(Vec at, size_t slot, int64_t team) {
		if (teams.empty()) {
			for (auto &side : sides) side.resize(buckets.size());
		}
		const auto index = cell(at);
		locations.push_back(index);
		buckets[index].push_back(slot);
		teams.push_back(static_cast<unsigned char>(team));
		sides[team][index].push_back(slot);
	}

	// Called once at squad compaction, outside traversal. Keep arena slots stable.
	void retire_team(size_t slot) {
		auto &bucket = sides[teams[slot]][locations[slot]];
		const auto it = std::find(bucket.begin(), bucket.end(), slot);
		if (it != bucket.end()) bucket.erase(it);
	}

	void move(Vec from, Vec to, size_t slot) {
		const size_t src = teams.empty() ? cell(from) : locations[slot], dst = cell(to);
		if (src == dst) return;
		relocate(buckets, src, dst, slot);
		if (!teams.empty()) {
			relocate(sides[teams[slot]], src, dst, slot);
			locations[slot] = dst;
		}
	}

	// Read-only scans can visit buckets directly without copying their slots.
	// Visitors must not move bodies or otherwise mutate the grid.
	template<class Visitor>
	void visit_buckets(Vec center, double radius, Visitor visit, int team = -1) const {
		const auto &index = team < 0 ? buckets : sides[team];
		if (index.empty()) return;
		const int x1 = column(center.x + radius), y1 = row(center.y + radius);
		const int x0 = column(center.x - radius), y0 = row(center.y - radius);
		for (int y = y0; y <= y1; ++y) {
			for (int x = x0; x <= x1; ++x) {
				visit(index[size_t(y * columns + x)]);
			}
		}
	}

	const std::vector<size_t> &query(Vec center, double radius, int team = -1) {
		scratch.clear();
		visit_buckets(center, radius, [&](const auto &bucket) {
			if (!bucket.empty()) scratch.insert(scratch.end(), bucket.begin(), bucket.end());
		}, team);
		return scratch;
	}
};
} // namespace blackday
