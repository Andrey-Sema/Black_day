#include "native_targets.h"
#include "target_distance.h"

#include <godot_cpp/core/class_db.hpp>

#include <cmath>
#include <limits>

using namespace godot;

namespace blackday {
namespace {
constexpr uint8_t kPresent = 1;
constexpr uint8_t kAlive = 2;
constexpr uint8_t kSaboteur = 4;
constexpr int64_t kMaxCoord = int64_t{1} << 30;
constexpr int64_t kMaxQueryCells = 4096;
constexpr size_t kMaxSlots = 1u << 20;
constexpr int64_t kMaxDenseCells = 65536;
constexpr size_t kNoDenseIndex = std::numeric_limits<size_t>::max();

int64_t decode_cell_coordinate(uint32_t digits) {
	return digits <= static_cast<uint32_t>(std::numeric_limits<int32_t>::max())
			? int64_t{digits}
			: int64_t{digits} - (int64_t{1} << 32);
}
}

void NativeTargets::_bind_methods() {
	ClassDB::bind_method(D_METHOD("version"), &NativeTargets::version);
	ClassDB::bind_method(D_METHOD("set_simd", "enable"), &NativeTargets::set_simd);
	ClassDB::bind_method(D_METHOD("move_body", "id", "position"), &NativeTargets::move_body);
	ClassDB::bind_method(D_METHOD("configure", "cell_size"), &NativeTargets::configure);
	ClassDB::bind_method(D_METHOD("configure_window", "left", "top", "columns", "rows"),
			&NativeTargets::configure_window);
	ClassDB::bind_method(D_METHOD("sync", "ids", "positions", "radii", "heights", "teams", "flags"),
			&NativeTargets::sync);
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

bool NativeTargets::configure_window(int64_t left, int64_t top, int64_t columns, int64_t rows) {
	if (cell_size_ == 0.0 || !slots_.empty() ||
			columns <= 0 || rows <= 0 || columns > kMaxDenseCells / rows ||
			left < -kMaxCoord || top < -kMaxCoord ||
			left > kMaxCoord - columns + 1 || top > kMaxCoord - rows + 1) {
		return false;
	}
	dense_.clear();
	dense_.resize(static_cast<size_t>(columns * rows));
	left_ = left;
	top_ = top;
	columns_ = columns;
	rows_ = rows;
	return true;
}

size_t NativeTargets::dense_index(int64_t x, int64_t y) const {
	const auto column = x - left_;
	const auto row = y - top_;
	if (column < 0 || column >= columns_ || row < 0 || row >= rows_) {
		return kNoDenseIndex;
	}
	return static_cast<size_t>(row * columns_ + column);
}

NativeTargets::Bucket &NativeTargets::insert_bucket(uint64_t cell, int64_t x, int64_t y) {
	if (!dense_.empty()) {
		const auto index = dense_index(x, y);
		if (index != kNoDenseIndex) {
			return dense_[index];
		}
	}
	return buckets_[cell];
}

const NativeTargets::Bucket *NativeTargets::find_bucket(int64_t x, int64_t y) const {
	if (!dense_.empty()) {
		const auto index = dense_index(x, y);
		if (index != kNoDenseIndex) {
			return &dense_[index];
		}
	}
	const auto found = buckets_.find(key(x, y));
	return found == buckets_.end() ? nullptr : &found->second;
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
	const auto cell = cells_[slot];
	size_t dense = kNoDenseIndex;
	if (!dense_.empty()) {
		dense = dense_index(decode_cell_coordinate(static_cast<uint32_t>(cell)),
				decode_cell_coordinate(static_cast<uint32_t>(cell >> 32)));
	}
	auto sparse = dense == kNoDenseIndex ? buckets_.find(cell) : buckets_.end();
	Bucket &items = dense != kNoDenseIndex ? dense_[dense] : sparse->second;
	const auto index = bucket_indices_[slot];
	items[index] = items.back();
	bucket_indices_[items[index]] = index;
	items.pop_back();
	if (items.empty() && dense == kNoDenseIndex) {
		buckets_.erase(sparse);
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
	ids_.push_back(0);
	teams_.push_back(0);
	flags_.push_back(0);
	cells_.push_back(0);
	bucket_indices_.push_back(0);
	return slot;
}

bool NativeTargets::move_body(int64_t id, const Vector2 &position) {
	const auto found = slots_.find(id);
	int64_t cx, cy;
	if (found == slots_.end() || !coordinate(position.x, cx) || !coordinate(position.y, cy)) {
		return false;
	}
	const Slot slot = found->second;
	const auto cell = key(cx, cy);
	if (cells_[slot] != cell) {
		unlink(slot);
		auto &bucket = insert_bucket(cell, cx, cy);
		bucket_indices_[slot] = bucket.size();
		bucket.push_back(slot);
		cells_[slot] = cell;
	}
	x_[slot] = position.x;
	y_[slot] = position.y;
	return true;
}

bool NativeTargets::sync(const PackedInt64Array &ids, const PackedVector2Array &positions,
		const PackedFloat64Array &radii, const PackedFloat64Array &heights, const PackedInt64Array &teams,
		const PackedByteArray &flags) {
	const auto count = ids.size();
	if (cell_size_ == 0.0 || positions.size() != count || radii.size() != count || heights.size() != count ||
			teams.size() != count || flags.size() != count ||
			static_cast<size_t>(count) > kMaxSlots - slots_.size()) {
		return false;
	}
	const auto *id = ids.ptr();
	const auto *pos = positions.ptr();
	const auto *r = radii.ptr();
	const auto *z = heights.ptr();
	const auto *team = teams.ptr();
	const auto *flag = flags.ptr();
	for (int64_t i = 0; i < count; ++i) {
		int64_t cx, cy;
		if (id[i] < 0 || ((flag[i] & kPresent) &&
				(!coordinate(pos[i].x, cx) || !coordinate(pos[i].y, cy) ||
						!std::isfinite(r[i]) || r[i] < 0.0 || !std::isfinite(z[i])))) {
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
		} else if (cells_[slot] != cell) {
			unlink(slot);
		}
		if (fresh || cells_[slot] != cell) {
			auto &bucket = insert_bucket(cell, cx, cy);
			bucket_indices_[slot] = bucket.size();
			bucket.push_back(slot);
			cells_[slot] = cell;
		}
		x_[slot] = pos[i].x;
		y_[slot] = pos[i].y;
		ids_[slot] = id[i];
		radii_[slot] = r[i];
		heights_[slot] = z[i];
		teams_[slot] = team[i];
		flags_[slot] = flag[i];
	}
	return true;
}

int64_t NativeTargets::nearest(const Vector2 &position, double radius, double reach, double max_radius,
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
			best = ids_[slot];
			best_gap = gap;
		}
	};
	for (int64_t cy = y0; cy <= y1; ++cy) {
		for (int64_t cx = x0; cx <= x1; ++cx) {
			const Bucket *bucket_at_cell = find_bucket(cx, cy);
			if (bucket_at_cell == nullptr) {
				continue;
			}
			const auto &bucket = *bucket_at_cell;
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

} // namespace blackday
