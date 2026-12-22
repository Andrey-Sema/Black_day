#include "native_sprites.h"

#include <algorithm>
#include <cmath>
#include <limits>

using namespace godot;

namespace blackday {
namespace {
// Local to the worker. Publish the arrays only after the last write.
template<class T> auto column(T &array, int64_t count) {
	array.resize(count);
	return array.ptrw();
}
}

Array NativeSprites::gather_rows(const PackedFloat64Array &actors,
		const PackedFloat64Array &groups, const PackedFloat32Array &deck) const {
	// battle_display.cpp actor rows, followed in world order. The view
	// supplies one record per squad, including its resolved atlas.
	constexpr int64_t row = 23, stride = 8;
	const int64_t n = actors.size() / row;
	if (!n || actors.size() % row || groups.size() % stride ||
			(deck.size() && deck.size() != n)) return {};
	const auto *a = actors.ptr();
	const auto *g = groups.ptr();
	const auto *offset = deck.ptr();
	for (int64_t i = 0; i < actors.size(); i += row) {
		if (!(a[i] > (i ? a[i-row] : 0) && a[i] <= INT32_MAX)) return {};
	}
	PackedInt32Array ids, batches, slots, teams, states, runs, cooldowns, intervals;
	PackedVector2Array starts, ends, velocities;
	PackedFloat64Array heights, speeds, alongs, facings;
	PackedFloat32Array sizes;
	PackedByteArray kinds;
	auto id = column(ids,n), batch = column(batches,n), slot = column(slots,n);
	auto team = column(teams,n), state = column(states,n), run = column(runs,n);
	auto cooldown = column(cooldowns,n), interval = column(intervals,n);
	auto start = column(starts,n), end = column(ends,n), velocity = column(velocities,n);
	auto height = column(heights,n), speed = column(speeds,n);
	auto along = column(alongs,n), facing = column(facings,n);
	auto size = column(sizes,n);
	auto kind = column(kinds,n);
	int64_t i = 0;
	for (int64_t j = 0; j < groups.size(); j += stride) {
		const auto *s = g+j;
		if (!(s[1] >= 1 && s[1] <= double(n-i) && s[1] == std::floor(s[1]) &&
				s[3] >= -1 && s[3] <= INT32_MAX && s[6] >= 0 && s[6] <= INT32_MAX &&
				s[7] >= 0 && s[7] <= 7)) return {};
		for (int32_t k = 0; k < int32_t(s[1]); ++k, ++i) {
			const auto *u = a + i*row;
			if (u[1] != s[0] || !(u[3] >= 0 && u[3] <= 1 && u[11] >= 0 && u[11] <= INT32_MAX &&
					u[13] >= INT32_MIN && u[13] <= INT32_MAX && u[18] >= 0 && u[18] <= INT32_MAX)) return {};
			id[i] = int32_t(u[0]);
			slot[i] = k;
			team[i] = int32_t(u[3]);
			const Vector2 delta(0,offset ? offset[i] : 0);
			start[i] = Vector2(real_t(u[21]),real_t(u[22])) + delta;
			end[i] = Vector2(real_t(u[6]),real_t(u[7])) + delta;
			height[i] = u[8];
			velocity[i] = Vector2(real_t(u[9]),real_t(u[10]));
			state[i] = int32_t(u[11]);
			cooldown[i] = int32_t(u[13]);
			run[i] = int32_t(u[18]);
			facing[i] = s[2];
			batch[i] = int32_t(s[3]);
			size[i] = float(s[4]);
			speed[i] = s[5];
			interval[i] = int32_t(s[6]);
			kind[i] = uint8_t(s[7]);
			along[i] = std::numeric_limits<double>::quiet_NaN();
			if (state[i] != attacking_state_ || u[12] < 0) continue;
			// Live actors retain ascending ids with gaps after casualties.
			int64_t lo = 0, hi = n;
			while (lo < hi) {
				const auto mid = lo + (hi-lo)/2;
				if (a[mid*row] < u[12]) lo = mid+1;
				else hi = mid;
			}
			if (lo < n && a[lo*row] == u[12]) along[i] = a[lo*row+6] - u[6];
		}
	}
	if (i != n) return {};
	return Array::make(ids,starts,ends,heights,velocities,speeds,alongs,facings,batches,
			slots,teams,sizes,states,runs,cooldowns,intervals,kinds);
}
} // namespace blackday
