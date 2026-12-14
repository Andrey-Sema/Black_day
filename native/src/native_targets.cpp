#include "native_targets.h"
#include "siege_map_io.hpp"
#include "target_distance.h"

#include <godot_cpp/core/class_db.hpp>

#include <cmath>
#include <limits>

using namespace godot;

namespace blackday {
namespace {
constexpr uint8_t kPresent = NativeTargets::kFlagPresent;
constexpr uint8_t kAlive = NativeTargets::kFlagAlive;
constexpr uint8_t kSaboteur = NativeTargets::kFlagSaboteur;
constexpr int64_t kMaxCoord = int64_t{1} << 30;
constexpr int64_t kMaxQueryCells = 4096;
constexpr size_t kMaxSlots = 1u << 20;
}

bool NativeTargets::install_siege(const PackedFloat64Array &state) {
	siege_map_ = siege_shadow::Map{};
	siege_ready_ = siege_map_.load(state);
	return siege_ready_;
}

void NativeTargets::_bind_methods() {
	ClassDB::bind_method(D_METHOD("siege_version"), &NativeTargets::siege_version);
	ClassDB::bind_method(D_METHOD("install_siege", "state"), &NativeTargets::install_siege);
	ClassDB::bind_method(D_METHOD("siege_soldiers", "input", "start", "balance", "east_buildings",
			"slack"), &NativeTargets::siege_soldiers);
	ClassDB::bind_method(D_METHOD("version"), &NativeTargets::version);
	ClassDB::bind_method(D_METHOD("set_simd", "enable"), &NativeTargets::set_simd);
	ClassDB::bind_method(D_METHOD("move_body", "id", "position"), &NativeTargets::move_body);
	ClassDB::bind_method(D_METHOD("configure", "cell_size"), &NativeTargets::configure);
	ClassDB::bind_method(D_METHOD("move_bodies", "ids", "positions"), &NativeTargets::move_bodies);
	ClassDB::bind_method(D_METHOD("sync", "ids", "positions", "radii", "heights", "teams", "flags",
								 "speeds", "reaches"),
			&NativeTargets::sync);
	ClassDB::bind_method(D_METHOD("configure_soldiers", "constants"), &NativeTargets::configure_soldiers);
	ClassDB::bind_method(D_METHOD("soldiers", "input", "start"), &NativeTargets::soldiers);
	ClassDB::bind_method(D_METHOD("body", "id"), &NativeTargets::body);
	ClassDB::bind_method(D_METHOD("nearest", "position", "radius", "reach", "max_radius", "team",
								 "prioritize_saboteur"),
			&NativeTargets::nearest);
}

void NativeTargets::set_simd(bool enable) {
	simd_ = enable && target_simd_available();
}

bool NativeTargets::configure(double cell_size) {
	if (!slots_.empty() || !std::isfinite(cell_size) || cell_size <= 0.0) {
		return false;
	}
	cell_size_ = cell_size;
	return true;
}

uint64_t NativeTargets::key(int64_t x, int64_t y) {
	return (uint64_t{static_cast<uint32_t>(y)} << 32) | static_cast<uint32_t>(x);
}

bool NativeTargets::coordinate(float position, int64_t &out) const {
	const double cell = std::floor(static_cast<double>(position) / cell_size_);
	if (!(std::abs(cell) <= static_cast<double>(kMaxCoord))) {
		return false;
	}
	out = static_cast<int64_t>(cell);
	return true;
}

void NativeTargets::unlink(Slot slot) {
	auto bucket = buckets_.find(cells_[slot]);
	auto &items = bucket->second;
	const auto index = bucket_indices_[slot];
	items[index] = items.back();
	bucket_indices_[items[index]] = index;
	items.pop_back();
	if (items.empty()) {
		buckets_.erase(bucket);
	}
}

NativeTargets::Slot NativeTargets::add_slot() {
	if (!free_.empty()) {
		const Slot slot = free_.back();
		free_.pop_back();
		return slot;
	}
	const auto slot = static_cast<Slot>(ids_.size());
	x_.push_back(0.0f);
	y_.push_back(0.0f);
	radii_.push_back(0.0);
	heights_.push_back(0.0);
	speeds_.push_back(0.0);
	reaches_.push_back(0.0);
	soldier_rows_.emplace_back();
	ids_.push_back(0);
	teams_.push_back(0);
	flags_.push_back(0);
	cells_.push_back(0);
	bucket_indices_.push_back(0);
	return slot;
}

bool NativeTargets::find_slot(int64_t id, Slot &out) const {
	const auto found = slots_.find(id);
	if (found == slots_.end()) {
		return false;
	}
	out = found->second;
	return true;
}

// The caller has checked that both coordinates map to a cell.
void NativeTargets::place(Slot slot, const Vector2 &position) {
	int64_t cx = 0, cy = 0;
	coordinate(position.x, cx);
	coordinate(position.y, cy);
	const auto cell = key(cx, cy);
	if (cells_[slot] != cell) {
		unlink(slot);
		auto &bucket = buckets_[cell];
		bucket_indices_[slot] = bucket.size();
		bucket.push_back(slot);
		cells_[slot] = cell;
	}
	x_[slot] = position.x;
	y_[slot] = position.y;
}

bool NativeTargets::move_body(int64_t id, const Vector2 &position) {
	Slot slot = 0;
	int64_t cx, cy;
	if (!find_slot(id, slot) || !coordinate(position.x, cx) || !coordinate(position.y, cy)) {
		return false;
	}
	place(slot, position);
	return true;
}

// Positions moved since the last query, in one call. Bodies no longer mirrored are skipped
// (removed after they moved). Returns how many positions could not be placed (0 when all were).
int64_t NativeTargets::move_bodies(const PackedInt64Array &ids, const PackedVector2Array &positions) {
	const auto count = ids.size();
	if (positions.size() != count) {
		return count;
	}
	const auto *id = ids.ptr();
	const auto *pos = positions.ptr();
	int64_t failed = 0;
	for (int64_t i = 0; i < count; ++i) {
		Slot slot = 0;
		if (!find_slot(id[i], slot)) {
			continue;
		}
		int64_t cx, cy;
		if (!coordinate(pos[i].x, cx) || !coordinate(pos[i].y, cy)) {
			++failed;
			continue;
		}
		place(slot, pos[i]);
	}
	return failed;
}

bool NativeTargets::sync(const PackedInt64Array &ids, const PackedVector2Array &positions,
		const PackedFloat64Array &radii, const PackedFloat64Array &heights, const PackedInt64Array &teams,
		const PackedByteArray &flags, const PackedFloat64Array &speeds, const PackedFloat64Array &reaches) {
	const auto count = ids.size();
	if (cell_size_ == 0.0 || positions.size() != count || radii.size() != count || heights.size() != count ||
			teams.size() != count || flags.size() != count || speeds.size() != count ||
			reaches.size() != count ||
			static_cast<size_t>(count) > kMaxSlots - slots_.size()) {
		return false;
	}
	const auto *id = ids.ptr();
	const auto *pos = positions.ptr();
	const auto *r = radii.ptr();
	const auto *z = heights.ptr();
	const auto *team = teams.ptr();
	const auto *flag = flags.ptr();
	const auto *speed = speeds.ptr();
	const auto *reach = reaches.ptr();
	for (int64_t i = 0; i < count; ++i) {
		int64_t cx, cy;
		if (id[i] < 0 || ((flag[i] & kPresent) &&
				(!coordinate(pos[i].x, cx) || !coordinate(pos[i].y, cy) ||
						!std::isfinite(r[i]) || r[i] < 0.0 || !std::isfinite(z[i]) ||
						!std::isfinite(speed[i]) || !std::isfinite(reach[i])))) {
			return false;
		}
	}
	for (int64_t i = 0; i < count; ++i) {
		auto found = slots_.find(id[i]);
		if (!(flag[i] & kPresent)) {
			if (found != slots_.end()) {
				unlink(found->second);
				free_.push_back(found->second);
				slots_.erase(found);
			}
			continue;
		}
		int64_t cx = 0, cy = 0;
		coordinate(pos[i].x, cx);
		coordinate(pos[i].y, cy);
		const auto cell = key(cx, cy);
		const bool fresh = found == slots_.end();
		const Slot slot = fresh ? add_slot() : found->second;
		if (fresh) {
			slots_.emplace(id[i], slot);
			soldier_rows_[slot] = SoldierRow(); // a reused slot forgets its last soldier
		} else if (cells_[slot] != cell) {
			unlink(slot);
		}
		if (fresh || cells_[slot] != cell) {
			auto &bucket = buckets_[cell];
			bucket_indices_[slot] = bucket.size();
			bucket.push_back(slot);
			cells_[slot] = cell;
		}
		x_[slot] = pos[i].x;
		y_[slot] = pos[i].y;
		ids_[slot] = id[i];
		radii_[slot] = r[i];
		heights_[slot] = z[i];
		speeds_[slot] = speed[i];
		reaches_[slot] = reach[i];
		teams_[slot] = team[i];
		flags_[slot] = flag[i];
	}
	return true;
}

PackedFloat64Array NativeTargets::body(int64_t id) const {
	PackedFloat64Array out;
	Slot slot = 0;
	if (!find_slot(id, slot)) {
		return out;
	}
	const SoldierRow &row = soldier_rows_[slot];
	const double values[] = { x_[slot], y_[slot], row.filled ? 1.0 : 0.0,
		static_cast<double>(row.cooldown), static_cast<double>(row.engaged),
		static_cast<double>(row.target), static_cast<double>(row.slot_index),
		static_cast<double>(row.phase), row.withdrawing ? 1.0 : 0.0, row.slow_factor,
		static_cast<double>(row.slow_until), static_cast<double>(row.blocked), row.blocked_gap,
		static_cast<double>(row.flank_until), static_cast<double>(row.flank_side) };
	for (const double value : values) {
		out.push_back(value);
	}
	return out;
}

int64_t NativeTargets::nearest(const Vector2 &position, double radius, double reach, double max_radius,
		int64_t team, bool prioritize_saboteur) const {
	return pick<false>(position, radius, reach, max_radius, team, prioritize_saboteur);
}

template <bool Siege>
int64_t NativeTargets::pick(const Vector2 &position, double radius, double reach, double max_radius,
		int64_t team, bool prioritize_saboteur) const {
	const double centres = reach + radius + max_radius;
	if (cell_size_ == 0.0 || !std::isfinite(centres) || centres < 0.0) {
		return kFallback;
	}
	const Vector2 extent(static_cast<real_t>(centres), static_cast<real_t>(centres));
	const Vector2 low = position - extent;
	const Vector2 high = position + extent;
	int64_t x0, x1, y0, y1;
	if (!coordinate(low.x, x0) || !coordinate(high.x, x1) || !coordinate(low.y, y0) ||
			!coordinate(high.y, y1) || x1 < x0 || y1 < y0 ||
			x1 - x0 + 1 > kMaxQueryCells / (y1 - y0 + 1)) {
		return kFallback;
	}
	const double cut_sq = (centres + 1.0) * (centres + 1.0);
	double best_gap = std::numeric_limits<double>::infinity();
	int64_t best = -1;
	const auto accept = [&](Slot slot, double distance) {
		if (team == teams_[slot] || !(flags_[slot] & kAlive) || distance > cut_sq) {
			return;
		}
		double gap = std::sqrt(distance) - radius - radii_[slot];
		if (gap > reach) {
			return;
		}
		if (prioritize_saboteur && (flags_[slot] & kSaboteur)) {
			gap -= 45.0;
		}
		if (gap < best_gap || (gap == best_gap && (best < 0 || ids_[slot] < best))) {
			// Only ground actors enter this path. Reject before tightening the bound:
			// a blocked best must not hide the next reachable candidate.
			if (Siege && (heights_[slot] != 0.0 || siege_map_.blocked(position, Vector2(x_[slot], y_[slot]), 0))) {
				return;
			}
			best = ids_[slot];
			best_gap = gap;
		}
	};
	for (int64_t cy = y0; cy <= y1; ++cy) {
		for (int64_t cx = x0; cx <= x1; ++cx) {
			const auto b = buckets_.find(key(cx, cy));
			if (b == buckets_.end()) {
				continue;
			}
			const auto &bucket = b->second;
			size_t i = 0;
			if (simd_ && bucket.size() >= 16) {
				for (; i + 4 <= bucket.size(); i += 4) {
					float xs[4], ys[4], distances[4];
					for (size_t lane = 0; lane < 4; ++lane) {
						const auto slot = bucket[i + lane];
						xs[lane] = x_[slot];
						ys[lane] = y_[slot];
					}
					target_distances4(position.x, position.y, xs, ys, distances);
					for (size_t lane = 0; lane < 4; ++lane) {
						accept(bucket[i + lane], distances[lane]);
					}
				}
			}
			for (; i < bucket.size(); ++i) {
				const auto slot = bucket[i];
				if (team != teams_[slot] && (flags_[slot] & kAlive)) {
					accept(slot, position.distance_squared_to(Vector2(x_[slot], y_[slot])));
				}
			}
		}
	}
	return best;
}

template int64_t NativeTargets::pick<true>(const Vector2 &, double, double, double, int64_t, bool) const;
template int64_t NativeTargets::pick<false>(const Vector2 &, double, double, double, int64_t, bool) const;
} // namespace blackday
