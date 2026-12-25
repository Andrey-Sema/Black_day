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
	constexpr int64_t row = 23, stride = 9;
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
	PackedVector2Array starts, ends, velocities, headings;
	PackedFloat64Array heights, speeds, alongs, facings;
	PackedFloat32Array sizes;
	PackedByteArray kinds;
	auto id = column(ids,n), batch = column(batches,n), slot = column(slots,n);
	auto team = column(teams,n), state = column(states,n), run = column(runs,n);
	auto cooldown = column(cooldowns,n), interval = column(intervals,n);
	auto start = column(starts,n), end = column(ends,n), velocity = column(velocities,n), heading = column(headings,n);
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
			// SoldierViews.heading: the way he walks, else his squad's front; below, his foe.
			heading[i] = velocity[i].length() > speed[i] * walk_share_ ? velocity[i] :
					Vector2(real_t(s[2]),real_t(s[8]));
			if (state[i] != attacking_state_ || u[12] < 0) continue;
			// Live actors retain ascending ids with gaps after casualties.
			int64_t lo = 0, hi = n;
			while (lo < hi) {
				const auto mid = lo + (hi-lo)/2;
				if (a[mid*row] < u[12]) lo = mid+1;
				else hi = mid;
			}
			if (lo >= n || a[lo*row] != u[12]) continue;
			along[i] = a[lo*row+6] - u[6];
			const Vector2 gap = Vector2(real_t(a[lo*row+6]),real_t(a[lo*row+7])) -
					Vector2(real_t(u[6]),real_t(u[7]));
			if (gap.length() > target_deadzone_) heading[i] = gap;
		}
	}
	if (i != n) return {};
	return Array::make(ids,starts,ends,heights,velocities,speeds,alongs,facings,batches,
			slots,teams,sizes,states,runs,cooldowns,intervals,kinds,headings);
}

void NativeSprites::setup_views(double enter_slope, double leave_slope, int64_t turn_ticks,
		int64_t hit_row) {
	enter_slope_ = enter_slope;
	leave_slope_ = leave_slope;
	view_turn_ticks_ = turn_ticks;
	view_hit_row_ = hit_row;
}

bool NativeSprites::views_tick(const PackedInt32Array &ids, const PackedVector2Array &headings,
		bool fresh) {
	const int64_t n = ids.size();
	if (headings.size() != n) return false;
	const auto *id = ids.ptr();
	int32_t last = -1;
	for (int64_t i = 0; i < n; ++i) {
		if (id[i] < 0 || id[i] >= kMaxSeen) return false;
		last = std::max(last,id[i]);
	}
	// Two steps on: nobody was seen in the tick before.
	view_stamp_ += fresh ? 2 : 1;
	if (size_t(last+1) > looks_.size()) looks_.resize(size_t(last+1));
	headings_.assign(headings.ptr(),headings.ptr()+n);
	for (int64_t i = 0; i < n; ++i) {
		auto &s = looks_[size_t(id[i])];
		s.at = int32_t(i);
		s.listed = view_stamp_;
	}
	return true;
}

Array NativeSprites::view_batch(const PackedInt32Array &ids, const PackedColorArray &frames,
		const PackedFloat32Array &facings, const Vector2i &rows, const Vector2i &hits,
		int64_t attack2_row) {
	enum { SIDE, FRONT, BACK };
	const int64_t n = ids.size();
	if (frames.size() != n || facings.size() != n || frames_ < 1) return {};
	const auto *id = ids.ptr();
	for (int64_t i = 0; i < n; ++i) {
		if (id[i] < 0 || size_t(id[i]) >= looks_.size() ||
				looks_[size_t(id[i])].listed != view_stamp_) return {};
	}
	PackedColorArray looks = frames;
	PackedFloat32Array sides = facings;
	PackedByteArray views;
	auto *look = looks.ptrw();
	auto *side = sides.ptrw();
	auto *out = column(views,n);
	for (int64_t i = 0; i < n; ++i) {
		auto &s = looks_[size_t(id[i])];
		if (s.stamp != view_stamp_) {
			const bool known = s.stamp == view_stamp_-1;
			const int32_t drawn = known ? s.state & 3 : SIDE;
			const Vector2 to = headings_[size_t(s.at)];
			int32_t want = -1;
			if (to != Vector2()) {
				const int32_t vertical = to.y > 0 ? FRONT : BACK;
				const double slope = drawn == vertical ? leave_slope_ : enter_slope_;
				want = std::abs(double(to.y)) >= std::abs(double(to.x))*slope ? vertical : SIDE;
			}
			if (!known) s.state = std::max(want,int32_t(SIDE));
			else if (want == drawn) s.state = drawn;
			else if (want >= 0) {
				const int32_t count = ((s.state >> 2) & 3) == want ? (s.state >> 4)+1 : 1;
				s.state = count >= view_turn_ticks_ ? want : drawn | (want << 2) | (count << 4);
			}
			s.stamp = view_stamp_;
		}
		int32_t view = s.state & 3;
		const int64_t tile = std::llround(double(look[i].r)*255.0);
		int64_t pose = tile/frames_;
		if (pose == attack2_row) pose = pose_attack_;
		if (view != SIDE) {
			if (pose == pose_hit_ && hits[view-1] > 0) pose = view_hit_row_;
			else if (rows[view-1] < 0 || pose > pose_reload_) view = SIDE;
		}
		out[i] = uint8_t(view);
		if (view == SIDE) continue;
		look[i].r = float(double((rows[view-1]+pose)*frames_ + tile%frames_)/255.0);
		side[i] = 1.0f;
	}
	return Array::make(looks,sides,views);
}
} // namespace blackday
