#pragma once
#include "siege_geometry.hpp"

namespace siege_shadow {
namespace {
struct Input {
	const double *p, *end;
	int count(int width) {
		if (p == end || *p < 0 || *p > 65536 || std::floor(*p) != *p) return -1;
		int n = int(*p++);
		return (end - p >= width * n) ? n : -1;
	}
	bool segments(std::vector<Segment> &out) {
		int n = count(7);
		if (n < 0) return false;
		for (int i = 0; i < n; ++i, p += 7) {
			if (p[1] <= p[0]) return false;
			for (int j = 2; j < 5; ++j)
				if (p[j] != 0 && p[j] != 1) return false;
			if (p[6] < 0) return false;
			out.push_back({p[0], p[1], p[2] != 0, p[3] != 0, p[4] != 0, p[5], p[6]});
		}
		return true;
	}
	bool places(std::vector<double> &out) {
		int n = count(1);
		if (n < 0) return false;
		out.assign(p, p + n);
		p += n;
		return true;
	}
	bool rects(std::vector<Rect> &out) {
		int n = count(4);
		if (n < 0) return false;
		for (int i = 0; i < n; ++i, p += 4) {
			if (p[2] < 0 || p[3] < 0) return false;
			out.push_back(rect(p[0], p[1], p[2], p[3]));
		}
		return true;
	}
};
} // namespace

inline bool Map::load(const Array &data) {
	if (data.size() < 16 || data.size() > 2000000) return false;
	const double *p = data.ptr();
	for (int64_t i = 0; i < data.size(); ++i)
		if (!(abs(p[i]) < 1e6)) return false;
	if (p[0] != 1 || p[2] <= 0 || p[3] <= 0 || p[4] <= 0 || p[9] <= 0 || p[10] <= 0 ||
	    (p[11] != 0 && p[11] != 1) || p[14] < 1 || p[15] < 1)
		return false;
	x = p[1];
	half = p[2];
	height = p[3];
	opening = p[4];
	rear = p[5];
	north = p[6];
	south = p[7];
	span = p[8];
	clearance = p[9];
	detour_margin = p[10];
	west = p[11] != 0;
	bounds = rect(p[12], p[13], p[14], p[15]);
	Input in{p + 16, p + data.size()};
	if (!in.segments(front) || front.empty() || !in.segments(top) || !in.segments(back) ||
	    !in.segments(bottom) || !in.rects(bastions) || !in.rects(walls) || !in.rects(solids) ||
	    !in.rects(blocks) || !in.places(seats) || in.p != in.end)
		return false;
	band = rect(bounds.position.x, front.front().lo, bounds.size.x, front.back().hi - front.front().lo);
	if (!seats.empty() && seats.size() != 8 * (top.size() + back.size() + bottom.size())) return false;
	if (back.empty()) return !west && top.empty() && bottom.empty();
	if (span <= 0 || top.empty() || top.size() != bottom.size()) return false;
	for (const auto *row : {&top, &bottom})
		for (const auto &s : *row) {
			sides = sides || s.gate; // the garrison may ride out north and south
			swollen = swollen || s.deep != 0 || s.line != (row == &top ? north : south);
		}
	rebuild_ring();
	return true;
}

// Rebuild only on topology changes, in exactly the same order as bootstrap.
inline void Map::rebuild_ring() {
	ring.clear();
	for (const auto *row : {&top, &bottom}) {
		for (const auto &s : *row) {
			if (!s.standing) continue;
			auto add = [&](double lo, double hi) {
				ring.push_back(rect(lo, s.line - half - (row == &top ? 0 : s.deep), hi - lo, 2 * half + s.deep));
			};
			if (s.open && s.gate) {
				V doorway = s.band(opening);
				add(s.lo, doorway.x);
				add(doorway.y, s.hi);
			} else
				add(s.lo, s.hi);
		}
	}
	for (const auto &s : back) {
		if (!s.standing) continue;
		auto add = [&](double lo, double hi) {
			ring.push_back(rect(s.line - half, lo, 2 * half + s.deep, hi - lo));
		};
		if (s.open && s.gate) {
			V doorway = s.band(opening);
			add(s.lo, doorway.x);
			add(doorway.y, s.hi);
		} else
			add(s.lo, s.hi);
	}
	ring_groups.clear();
	for (size_t i = 0; i < ring.size(); ++i) {
		if (i % GROUP == 0) ring_groups.push_back(ring[i]);
		else ring_groups.back() = ring_groups.back().merge(ring[i]);
	}
}

} // namespace siege_shadow
