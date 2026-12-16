#include "native_sprites.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

namespace blackday {

namespace {

// Floats per sprite in a MultiMesh buffer: 2D transform (8) and custom data (4).
constexpr int64_t kStride = 12;

// Vector2.lerp as the engine computes it (weight in single precision).
Vector2 lerp(const Vector2 &from, const Vector2 &to, double weight) {
	const float w = static_cast<float>(weight);
	return Vector2(from.x + (to.x - from.x) * w, from.y + (to.y - from.y) * w);
}

int32_t sign_of(double value) {
	return value > 0.0 ? 1 : -1;
}

// Bits of the per-soldier kinds handed to select().
constexpr uint8_t kCavalry = 1;
constexpr uint8_t kRanged = 2;
constexpr uint8_t kElite = 4; // tier 5: the shader's elite trim

// SoldierArt.one_shot.
int64_t one_shot(int64_t tick, int64_t until, int64_t duration, int64_t frames) {
	const int64_t elapsed = duration - (until - tick);
	return std::clamp((elapsed * frames) / duration, int64_t(0), frames - 1);
}

} // namespace

void NativeSprites::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup_motion", "walk_speed_sq", "hold_ticks", "turn_ticks",
								 "walk_share", "sideways", "squad_deadzone", "target_deadzone"),
			&NativeSprites::setup_motion);
	ClassDB::bind_method(D_METHOD("regroup", "ids", "positions", "heights", "velocities", "speeds",
								 "alongs", "squad_facings", "batches", "cull", "batch_count",
								 "limit", "advance", "fresh"),
			&NativeSprites::regroup);
	ClassDB::bind_method(D_METHOD("holds"), &NativeSprites::holds);
	ClassDB::bind_method(D_METHOD("sides"), &NativeSprites::sides);
	ClassDB::bind_method(D_METHOD("select", "order", "ids", "starts", "ends", "heights", "slots",
								 "teams", "sizes", "velocities", "speeds", "states", "run_ticks",
								 "cooldowns", "intervals", "kinds", "flashes", "strikes", "tick"),
			&NativeSprites::select);
	ClassDB::bind_method(D_METHOD("regroup_select", "units", "ids", "starts", "ends", "heights",
								 "velocities", "speeds", "alongs", "squad_facings", "batches",
								 "slots", "teams", "sizes", "states", "run_ticks", "cooldowns",
								 "intervals", "kinds", "flashes", "strikes", "cull", "batch_count",
								 "limit", "advance", "fresh", "tick"),
			&NativeSprites::regroup_select);
	ClassDB::bind_method(D_METHOD("stage_select", "units", "ids", "starts", "ends", "heights",
								 "velocities", "speeds", "alongs", "squad_facings", "batches",
								 "slots", "teams", "sizes", "states", "run_ticks", "cooldowns",
								 "intervals", "kinds", "flashes", "strikes", "cull", "batch_count",
								 "limit", "fresh", "tick"),
			&NativeSprites::stage_select);
	ClassDB::bind_method(D_METHOD("adopt_staged"), &NativeSprites::adopt_staged);
	ClassDB::bind_method(D_METHOD("setup_frames", "idle", "walk", "ready", "attack", "reload",
								 "hit", "gallop_row", "hit_ticks", "attack_ticks", "run_threshold",
								 "bracing_state", "attacking_state"),
			&NativeSprites::setup_frames);
	ClassDB::bind_method(D_METHOD("setup", "projection", "height", "jump", "climb_ticks",
								 "stagger_ticks", "max_stagger_slots", "lift", "smooth_lag",
								 "walk_pose", "frames"),
			&NativeSprites::setup);
	ClassDB::bind_method(D_METHOD("setup_smoothing", "rate", "speed_gain", "speed_floor"),
			&NativeSprites::setup_smoothing);
	ClassDB::bind_method(D_METHOD("reset"), &NativeSprites::reset);
	ClassDB::bind_method(D_METHOD("begin_frame"), &NativeSprites::begin_frame);
	ClassDB::bind_method(D_METHOD("glide_batch", "buffer", "count", "center", "ids", "frames",
								 "facings", "starts", "ends", "heights", "slots", "teams",
								 "sizes", "alpha", "now", "delta", "follow", "settle", "tick",
								 "drawn"),
			&NativeSprites::glide_batch);
	ClassDB::bind_method(D_METHOD("placed_count"), &NativeSprites::placed_count);
	ClassDB::bind_method(D_METHOD("end_frame"), &NativeSprites::end_frame);
	ClassDB::bind_method(D_METHOD("climbing", "id"), &NativeSprites::climbing);
	ClassDB::bind_method(D_METHOD("version"), &NativeSprites::version);
}

void NativeSprites::setup(const Transform2D &projection, double height, double jump,
		double climb_ticks, double stagger_ticks, int64_t max_stagger_slots, double lift,
		double smooth_lag, int64_t walk_pose, int64_t frames) {
	ERR_FAIL_COND(climb_ticks <= 0.0 || max_stagger_slots <= 0 || frames <= 0);
	projection_ = projection;
	height_ = height;
	jump_ = jump;
	climb_ticks_ = climb_ticks;
	stagger_ticks_ = stagger_ticks;
	max_stagger_slots_ = max_stagger_slots;
	lift_ = lift;
	smooth_lag_ = smooth_lag;
	walk_pose_ = walk_pose;
	frames_ = frames;
}

void NativeSprites::setup_smoothing(double rate, double speed_gain, double speed_floor) {
	smooth_rate_ = rate;
	speed_gain_ = speed_gain;
	speed_floor_ = speed_floor;
}

void NativeSprites::setup_motion(double walk_speed_sq, int64_t hold_ticks, int64_t turn_ticks,
		double walk_share, double sideways, double squad_deadzone, double target_deadzone) {
	walk_speed_sq_ = walk_speed_sq;
	hold_ticks_ = hold_ticks;
	turn_ticks_ = turn_ticks;
	walk_share_ = walk_share;
	sideways_ = sideways;
	squad_deadzone_ = squad_deadzone;
	target_deadzone_ = target_deadzone;
}

void NativeSprites::setup_frames(int64_t idle, int64_t walk, int64_t ready, int64_t attack,
		int64_t reload, int64_t hit, int64_t gallop_row, int64_t hit_ticks, int64_t attack_ticks,
		double run_threshold, int64_t bracing_state, int64_t attacking_state) {
	ERR_FAIL_COND(hit_ticks <= 0 || attack_ticks <= 0);
	pose_idle_ = idle;
	pose_walk_ = walk;
	pose_ready_ = ready;
	pose_attack_ = attack;
	pose_reload_ = reload;
	pose_hit_ = hit;
	gallop_row_ = gallop_row;
	hit_ticks_ = hit_ticks;
	attack_ticks_ = attack_ticks;
	run_threshold_ = run_threshold;
	bracing_state_ = bracing_state;
	attacking_state_ = attacking_state;
}

void NativeSprites::reset() {
	staged_from_ = -1;
	advances_ += 1;
	gait_.clear();
	gait_before_.clear();
	facing_.clear();
	facing_before_.clear();
	last_.clear();
	climbs_.clear();
	drawn_before_.clear();
	drawn_now_.clear();
	aims_before_.clear();
	aims_now_.clear();
	speeds_before_.clear();
	speeds_now_.clear();
	placed_ = 0;
}

void NativeSprites::begin_frame() {
	std::swap(drawn_before_, drawn_now_);
	drawn_now_.clear();
	std::swap(aims_before_, aims_now_);
	aims_now_.clear();
	std::swap(speeds_before_, speeds_now_);
	speeds_now_.clear();
}

// SoldierArt._smooth.
Vector2 NativeSprites::smooth(const Vector2 &shown_at, const Vector2 &target, double follow) const {
	const Vector2 gap = target - shown_at;
	const Vector2 at = shown_at + gap * static_cast<float>(follow);
	Vector2 lag = at - target;
	const float length = lag.length();
	if (length > 0.0f && static_cast<float>(smooth_lag_) < length) {
		lag /= length;
		lag *= static_cast<float>(smooth_lag_);
	}
	return target + lag;
}

// SoldierArt._follow.
Vector2 NativeSprites::follow_step(const Vector2 &shown_at, const Vector2 &target, const Vector2 &speed,
		double delta, double resting) const {
	const Vector2 gap = target - shown_at;
	const double pace = static_cast<double>(speed.length()) - speed_floor_;
	if (pace <= 0.0) {
		return smooth(shown_at, target, resting);
	}
	const Vector2 heading = speed.normalized();
	const Vector2 ahead = heading * static_cast<float>(std::max(static_cast<double>(gap.dot(heading)), 0.0));
	const double fast = 1.0 - std::exp(-delta * (smooth_rate_ + speed_gain_ * pace));
	const Vector2 at = shown_at + ahead * static_cast<float>(fast) + (gap - ahead) * static_cast<float>(resting);
	Vector2 lag = at - target;
	const float length = lag.length();
	if (length > 0.0f && static_cast<float>(smooth_lag_) < length) {
		lag /= length;
		lag *= static_cast<float>(smooth_lag_);
	}
	return target + lag;
}

// WallCrossing.position_of.
Vector2 NativeSprites::position_of(int64_t id, const Vector2 &target, double now) {
	const auto found = climbs_.find(id);
	if (found == climbs_.end()) {
		return target;
	}
	const Climb climb = found->second;
	const double t = (now - climb.start) / climb_ticks_;
	if (t >= 1.0) {
		climbs_.erase(found);
		return target;
	}
	if (t <= 0.0) {
		return climb.from;
	}
	const double eased = t * t * (3.0 - 2.0 * t);
	Vector2 peak = (climb.from + target) * 0.5f;
	peak.y = static_cast<float>(static_cast<double>(std::min(climb.from.y, target.y)) - lift_);
	return lerp(lerp(climb.from, peak, eased), lerp(peak, target, eased), eased);
}

// WallCrossing.place.
Vector2 NativeSprites::place(int64_t id, int64_t slot, const Vector2 &target, double now) {
	const auto found = last_.find(id);
	const Vector2 last = found != last_.end() ? found->second : target;
	last_[id] = target;
	if (static_cast<double>(last.distance_to(target)) > jump_) {
		const Vector2 from = position_of(id, last, now);
		const double delay = static_cast<double>(slot % max_stagger_slots_) * stagger_ticks_;
		climbs_[id] = Climb{ from, now + delay };
	}
	return position_of(id, target, now);
}

PackedFloat32Array NativeSprites::glide_batch(const PackedFloat32Array &buffer, int64_t count,
		const Vector2 &center, const PackedInt32Array &ids, const PackedColorArray &frames,
		const PackedFloat32Array &facings, const PackedVector2Array &starts,
		const PackedVector2Array &ends, const PackedFloat32Array &heights,
		const PackedInt32Array &slots, const PackedInt32Array &teams,
		const PackedFloat32Array &sizes, double alpha, double now, double delta, double follow,
		double settle, int64_t tick, Dictionary drawn) {
	const int64_t n = ids.size();
	ERR_FAIL_COND_V_MSG(frames.size() != n || facings.size() != n || starts.size() != n ||
					ends.size() != n || heights.size() != n || slots.size() != n ||
					teams.size() != n || sizes.size() != n,
			PackedFloat32Array(), "glide_batch: arrays of different lengths");
	const int64_t capacity = buffer.size() / kStride;
	ERR_FAIL_COND_V_MSG(buffer.size() % kStride != 0 || count < 0 || count > capacity,
			PackedFloat32Array(), "glide_batch: invalid stride or instance count");
	PackedFloat32Array out = buffer; // shared until written: one copy of the buffer per frame
	placed_ = count;
	float *data = out.ptrw();
	const int32_t *id = ids.ptr();
	const Color *frame_of = frames.ptr();
	const float *facing_of = facings.ptr();
	const Vector2 *start = starts.ptr();
	const Vector2 *end = ends.ptr();
	const float *height = heights.ptr();
	const int32_t *slot = slots.ptr();
	const int32_t *team = teams.ptr();
	const float *size_of = sizes.ptr();
	const int64_t walk_frame = (tick / 2) % frames_;
	for (int64_t i = 0; i < n; ++i) {
		const int64_t uid = id[i];
		Color frame = frame_of[i];
		const bool climbing_now = climbs_.count(uid) != 0;
		if (climbing_now) {
			frame.r = static_cast<float>(static_cast<double>(walk_pose_ * frames_ + walk_frame) / 255.0);
			frame.g = team[i] != 0 ? 1.0f : 0.0f;
		}
		// BattleSpace.project(starts.lerp(ends, alpha), height).
		const Vector2 point = lerp(start[i], end[i], alpha);
		Vector2 target = projection_.xform(point);
		target.y -= static_cast<float>(static_cast<double>(height[i]) * height_);
		const Vector2 aim = place(uid, slot[i], target, now);
		Vector2 foot = aim;
		if (!climbing_now && delta > 0.0) {
			const auto before = drawn_before_.find(uid);
			if (before != drawn_before_.end()) {
				Vector2 speed;
				const auto aimed = aims_before_.find(uid);
				if (aimed != aims_before_.end()) {
					const Vector2 moving = (aim - aimed->second) / static_cast<float>(delta);
					const auto steady = speeds_before_.find(uid);
					const Vector2 last = steady != speeds_before_.end() ? steady->second : Vector2();
					speed = last.lerp(moving, static_cast<float>(settle));
				}
				speeds_now_[uid] = speed;
				foot = follow_step(before->second, aim, speed, delta, follow);
			}
		}
		aims_now_[uid] = aim;
		drawn_now_[uid] = foot;
		drawn[uid] = foot;
		// SoldierArt._place.
		if (placed_ >= capacity) {
			continue;
		}
		const double facing = facing_of[i];
		const double size = size_of[i];
		float *at = data + placed_ * kStride;
		at[0] = static_cast<float>(facing * size);
		at[1] = 0.0f;
		at[2] = 0.0f;
		at[3] = static_cast<float>(static_cast<double>(foot.x) + static_cast<double>(center.x) * size * facing);
		at[4] = 0.0f;
		at[5] = static_cast<float>(size);
		at[6] = 0.0f;
		at[7] = static_cast<float>(static_cast<double>(foot.y) + static_cast<double>(center.y) * size);
		at[8] = frame.r;
		at[9] = frame.g;
		at[10] = frame.b;
		at[11] = frame.a;
		placed_ += 1;
	}
	return out;
}

void NativeSprites::end_frame() {
	for (auto it = last_.begin(); it != last_.end();) {
		if (drawn_now_.count(it->first) == 0) {
			climbs_.erase(it->first);
			it = last_.erase(it);
		} else {
			++it;
		}
	}
}

bool NativeSprites::pick(const PackedInt32Array &ids, const PackedVector2Array &positions,
		const PackedFloat64Array &heights, const PackedVector2Array &velocities,
		const PackedFloat64Array &speeds, const PackedFloat64Array &alongs,
		const PackedFloat64Array &squad_facings, const PackedInt32Array &batches,
		const Rect2 &cull, int64_t batch_count, int64_t limit, bool advance, bool fresh,
		const Grouping &into) const {
	const int64_t n = ids.size();
	ERR_FAIL_COND_V_MSG(positions.size() != n || heights.size() != n || velocities.size() != n ||
					speeds.size() != n || alongs.size() != n || squad_facings.size() != n ||
					batches.size() != n,
			false, "regroup: arrays of different lengths");
	// A handful of atlases: a nonsense count must not allocate millions of lists.
	ERR_FAIL_COND_V(batch_count < 0 || batch_count > 4096 || limit < 0, false);
	const int32_t *id = ids.ptr();
	const Vector2 *pos = positions.ptr();
	const double *height = heights.ptr();
	const Vector2 *velocity = velocities.ptr();
	const double *speed = speeds.ptr();
	const double *along = alongs.ptr();
	const double *squad_x = squad_facings.ptr();
	const int32_t *batch = batches.ptr();
	into.holds->resize(n);
	into.sides->resize(n);
	int32_t *hold_out = into.holds->ptrw();
	int32_t *side_out = into.sides->ptrw();
	const Map &gait_before = *into.gait_before;
	const Map &facing_before = *into.facing_before;
	Map &gait = *into.gait;
	Map &facing_now = *into.facing;
	for (int64_t k = 0; k < n; ++k) {
		const int64_t uid = id[k];
		if (advance) {
			// SoldierGait.next_hold.
			int32_t held = 0;
			if (!fresh) {
				const auto found = gait_before.find(uid);
				held = found != gait_before.end() ? found->second : 0;
			}
			const double moved_sq = static_cast<double>(velocity[k].length_squared());
			gait[uid] = moved_sq > walk_speed_sq_ ? static_cast<int32_t>(hold_ticks_ + 1)
												   : std::max(0, held - 1);
			// SoldierFacing.wanted.
			int32_t wanted = 0;
			bool decided = false;
			if (!std::isnan(along[k]) && std::fabs(along[k]) > target_deadzone_) {
				wanted = sign_of(along[k]);
				decided = true;
			}
			if (!decided) {
				const double vx = static_cast<double>(velocity[k].x);
				const double pace = static_cast<double>(velocity[k].length());
				if (pace > speed[k] * walk_share_) {
					wanted = std::fabs(vx) >= pace * sideways_ ? sign_of(vx) : 0;
					decided = true;
				}
			}
			if (!decided && !std::isnan(squad_x[k]) && std::fabs(squad_x[k]) > squad_deadzone_) {
				wanted = sign_of(squad_x[k]);
			}
			// SoldierFacing.start / next.
			const auto before = facing_before.find(uid);
			int32_t state = 0;
			if (fresh || before == facing_before.end()) {
				state = wanted < 0 ? -1 : 1;
			} else {
				state = before->second;
				const int32_t drawn = state < 0 ? -1 : 1;
				if (wanted != 0) {
					if (wanted == drawn) {
						state = drawn;
					} else {
						const int32_t streak = std::abs(state);
						state = streak >= turn_ticks_ ? wanted : drawn * (streak + 1);
					}
				}
			}
			facing_now[uid] = state;
		}
		const auto held = gait.find(uid);
		hold_out[k] = held != gait.end() ? held->second : 0;
		const auto facing = facing_now.find(uid);
		side_out[k] = facing != facing_now.end() && facing->second < 0 ? -1 : 1;
	}
	// Visible soldiers per atlas (BattleSpace.project of the position, inside the cull).
	std::vector<std::vector<int32_t>> &picked = *into.picked;
	picked.resize(static_cast<size_t>(batch_count));
	for (auto &list : picked) {
		list.clear();
	}
	for (int64_t k = 0; k < n; ++k) {
		const int64_t b = batch[k];
		if (b < 0 || b >= batch_count) {
			continue;
		}
		Vector2 shown = projection_.xform(pos[k]);
		shown.y -= static_cast<float>(height[k] * height_);
		if (cull.has_point(shown)) {
			picked[static_cast<size_t>(b)].push_back(static_cast<int32_t>(k));
		}
	}
	for (auto &list : picked) {
		std::sort(list.begin(), list.end(), [pos, id](int32_t a, int32_t b) {
			if (pos[a].y != pos[b].y) {
				return pos[a].y < pos[b].y;
			}
			return id[a] < id[b];
		});
		if (static_cast<int64_t>(list.size()) > limit) {
			list.resize(static_cast<size_t>(limit));
		}
	}
	return true;
}

Array NativeSprites::regroup(const PackedInt32Array &ids, const PackedVector2Array &positions,
		const PackedFloat64Array &heights, const PackedVector2Array &velocities,
		const PackedFloat64Array &speeds, const PackedFloat64Array &alongs,
		const PackedFloat64Array &squad_facings, const PackedInt32Array &batches,
		const Rect2 &cull, int64_t batch_count, int64_t limit, bool advance, bool fresh) {
	Array result;
	if (!pick(ids, positions, heights, velocities, speeds, alongs, squad_facings, batches, cull,
				batch_count, limit, advance, fresh, live(advance))) {
		return result;
	}
	for (const auto &list : picked_) {
		result.push_back(order_of(list.data(), static_cast<int64_t>(list.size())));
	}
	return result;
}

PackedInt32Array NativeSprites::order_of(const int32_t *at, int64_t count) {
	PackedInt32Array order;
	order.resize(count);
	int32_t *out = order.ptrw();
	for (int64_t i = 0; i < count; ++i) {
		out[i] = at[i];
	}
	return order;
}

void NativeSprites::write_columns(Array &result, int64_t out, const int32_t *at, int64_t count,
		const Inputs &in, const PackedInt32Array &holds, const PackedInt32Array &sides,
		const Dictionary &flashes, const Dictionary &strikes, int64_t tick) const {
	PackedInt32Array out_ids;
	PackedVector2Array out_starts;
	PackedVector2Array out_ends;
	PackedFloat32Array out_heights;
	PackedInt32Array out_slots;
	PackedInt32Array out_teams;
	PackedFloat32Array out_sizes;
	PackedFloat32Array out_facings;
	PackedColorArray out_frames;
	out_ids.resize(count);
	out_starts.resize(count);
	out_ends.resize(count);
	out_heights.resize(count);
	out_slots.resize(count);
	out_teams.resize(count);
	out_sizes.resize(count);
	out_facings.resize(count);
	out_frames.resize(count);
	int32_t *w_ids = out_ids.ptrw();
	Vector2 *w_starts = out_starts.ptrw();
	Vector2 *w_ends = out_ends.ptrw();
	float *w_heights = out_heights.ptrw();
	int32_t *w_slots = out_slots.ptrw();
	int32_t *w_teams = out_teams.ptrw();
	float *w_sizes = out_sizes.ptrw();
	float *w_facings = out_facings.ptrw();
	Color *w_frames = out_frames.ptrw();
	const int32_t *side = sides.ptr();
	const int32_t *hold = holds.ptr();
	const bool any_flash = !flashes.is_empty();
	const bool any_strike = !strikes.is_empty();
	for (int64_t i = 0; i < count; ++i) {
		const int64_t k = at[i];
		const int64_t uid = in.id[k];
		w_ids[i] = in.id[k];
		w_starts[i] = in.start[k];
		w_ends[i] = in.end[k];
		w_heights[i] = static_cast<float>(in.height[k]);
		w_slots[i] = in.slot[k];
		w_teams[i] = in.team[k];
		w_sizes[i] = in.size[k];
		w_facings[i] = static_cast<float>(side[k]);
		// SoldierArt._unit_frame.
		int64_t action = pose_idle_;
		int64_t index = ((tick + uid) / 4) % frames_;
		const Variant key = uid;
		const bool flash = any_flash && flashes.has(key);
		const double moved_sq = static_cast<double>(in.velocity[k].length_squared());
		if (flash) {
			action = pose_hit_;
			index = one_shot(tick, static_cast<int64_t>(flashes[key]), hit_ticks_, frames_);
		} else if (any_strike && strikes.has(key)) {
			action = pose_attack_;
			index = one_shot(tick, static_cast<int64_t>(strikes[key]), attack_ticks_, frames_);
		} else if (hold[k] > 0 || moved_sq > walk_speed_sq_) {
			action = pose_walk_;
			if ((in.kind[k] & kCavalry) != 0) {
				const double gallop = in.speed[k] * run_threshold_;
				if (in.run[k] >= 4 && moved_sq >= gallop * gallop) {
					action = gallop_row_;
					index = (tick * 2 / 3 + uid) % frames_;
				} else {
					index = (tick / 3 + uid) % frames_;
				}
			} else {
				index = ((tick + uid) / 2) % frames_;
			}
		} else if (in.state[k] == bracing_state_) {
			action = pose_ready_;
		} else if ((in.kind[k] & kRanged) != 0 && in.cooldown[k] > 0) {
			action = pose_reload_;
			const int64_t duration = std::max(static_cast<int64_t>(in.interval[k]), int64_t(1));
			index = one_shot(tick, tick + in.cooldown[k], duration, frames_);
		} else if (in.state[k] == attacking_state_) {
			action = pose_ready_;
		}
		w_frames[i] = Color(static_cast<float>(static_cast<double>(action * frames_ + index) / 255.0),
				in.team[k] != 0 ? 1.0f : 0.0f, flash ? 1.0f : 0.0f,
				(in.kind[k] & kElite) != 0 ? 1.0f : 0.0f);
	}
	result[out + 0] = out_ids;
	result[out + 1] = out_starts;
	result[out + 2] = out_ends;
	result[out + 3] = out_heights;
	result[out + 4] = out_slots;
	result[out + 5] = out_teams;
	result[out + 6] = out_sizes;
	result[out + 7] = out_facings;
	result[out + 8] = out_frames;
}

Array NativeSprites::select(const PackedInt32Array &order, const PackedInt32Array &ids,
		const PackedVector2Array &starts, const PackedVector2Array &ends,
		const PackedFloat64Array &heights, const PackedInt32Array &slots,
		const PackedInt32Array &teams, const PackedFloat32Array &sizes,
		const PackedVector2Array &velocities, const PackedFloat64Array &speeds,
		const PackedInt32Array &states, const PackedInt32Array &run_ticks,
		const PackedInt32Array &cooldowns, const PackedInt32Array &intervals,
		const PackedByteArray &kinds, const Dictionary &flashes, const Dictionary &strikes,
		int64_t tick) {
	Array result;
	const int64_t n = ids.size();
	ERR_FAIL_COND_V_MSG(starts.size() != n || ends.size() != n || heights.size() != n ||
					slots.size() != n || teams.size() != n || sizes.size() != n ||
					velocities.size() != n || speeds.size() != n || states.size() != n ||
					run_ticks.size() != n || cooldowns.size() != n || intervals.size() != n ||
					kinds.size() != n || sides_.size() != n || holds_.size() != n,
			result, "select: arrays of different lengths");
	const int64_t count = order.size();
	const int32_t *at = order.ptr();
	for (int64_t i = 0; i < count; ++i) {
		ERR_FAIL_INDEX_V(at[i], n, result);
	}
	const Inputs in{ ids.ptr(), starts.ptr(), ends.ptr(), heights.ptr(), slots.ptr(),
		teams.ptr(), sizes.ptr(), velocities.ptr(), speeds.ptr(), states.ptr(), run_ticks.ptr(),
		cooldowns.ptr(), intervals.ptr(), kinds.ptr() };
	result.resize(kSelectColumns);
	write_columns(result, 0, at, count, in, holds_, sides_, flashes, strikes, tick);
	return result;
}

Array NativeSprites::regroup_select(const Array &units, const PackedInt32Array &ids,
		const PackedVector2Array &starts, const PackedVector2Array &ends,
		const PackedFloat64Array &heights, const PackedVector2Array &velocities,
		const PackedFloat64Array &speeds, const PackedFloat64Array &alongs,
		const PackedFloat64Array &squad_facings, const PackedInt32Array &batches,
		const PackedInt32Array &slots, const PackedInt32Array &teams,
		const PackedFloat32Array &sizes, const PackedInt32Array &states,
		const PackedInt32Array &run_ticks, const PackedInt32Array &cooldowns,
		const PackedInt32Array &intervals, const PackedByteArray &kinds,
		const Dictionary &flashes, const Dictionary &strikes, const Rect2 &cull,
		int64_t batch_count, int64_t limit, bool advance, bool fresh, int64_t tick) {
	Array result;
	if (!same_lengths(units, ids, starts, slots, teams, sizes, states, run_ticks, cooldowns,
				intervals, kinds)) {
		return result;
	}
	staged_from_ = -1;
	if (!pick(ids, ends, heights, velocities, speeds, alongs, squad_facings, batches, cull,
				batch_count, limit, advance, fresh, live(advance))) {
		return result;
	}
	const Inputs in{ ids.ptr(), starts.ptr(), ends.ptr(), heights.ptr(), slots.ptr(),
		teams.ptr(), sizes.ptr(), velocities.ptr(), speeds.ptr(), states.ptr(), run_ticks.ptr(),
		cooldowns.ptr(), intervals.ptr(), kinds.ptr() };
	return packet(units, picked_, in, holds_, sides_, flashes, strikes, tick);
}

Array NativeSprites::stage_select(const Array &units, const PackedInt32Array &ids,
		const PackedVector2Array &starts, const PackedVector2Array &ends,
		const PackedFloat64Array &heights, const PackedVector2Array &velocities,
		const PackedFloat64Array &speeds, const PackedFloat64Array &alongs,
		const PackedFloat64Array &squad_facings, const PackedInt32Array &batches,
		const PackedInt32Array &slots, const PackedInt32Array &teams,
		const PackedFloat32Array &sizes, const PackedInt32Array &states,
		const PackedInt32Array &run_ticks, const PackedInt32Array &cooldowns,
		const PackedInt32Array &intervals, const PackedByteArray &kinds,
		const Dictionary &flashes, const Dictionary &strikes, const Rect2 &cull,
		int64_t batch_count, int64_t limit, bool fresh, int64_t tick) {
	Array result;
	staged_from_ = -1;
	if (!same_lengths(units, ids, starts, slots, teams, sizes, states, run_ticks, cooldowns,
				intervals, kinds)) {
		return result;
	}
	// A new tick on top of the live state: what regroup_select(advance = true) would leave,
	// kept aside until adopt_staged().
	staged_gait_.clear();
	staged_facing_.clear();
	Grouping into{ &gait_, &facing_, &staged_gait_, &staged_facing_, &staged_holds_,
		&staged_sides_, &staged_picked_ };
	if (!pick(ids, ends, heights, velocities, speeds, alongs, squad_facings, batches, cull,
				batch_count, limit, true, fresh, into)) {
		return result;
	}
	const Inputs in{ ids.ptr(), starts.ptr(), ends.ptr(), heights.ptr(), slots.ptr(),
		teams.ptr(), sizes.ptr(), velocities.ptr(), speeds.ptr(), states.ptr(), run_ticks.ptr(),
		cooldowns.ptr(), intervals.ptr(), kinds.ptr() };
	result = packet(units, staged_picked_, in, staged_holds_, staged_sides_, flashes, strikes,
			tick);
	staged_from_ = advances_;
	return result;
}

bool NativeSprites::adopt_staged() {
	// Only on the live state the packet was staged from (no regroup advanced it since).
	if (staged_from_ < 0 || staged_from_ != advances_) {
		staged_from_ = -1;
		return false;
	}
	staged_from_ = -1;
	std::swap(gait_before_, gait_);
	std::swap(gait_, staged_gait_);
	std::swap(facing_before_, facing_);
	std::swap(facing_, staged_facing_);
	std::swap(holds_, staged_holds_);
	std::swap(sides_, staged_sides_);
	std::swap(picked_, staged_picked_);
	advances_ += 1;
	return true;
}

NativeSprites::Grouping NativeSprites::live(bool advance) {
	if (advance) {
		std::swap(gait_before_, gait_);
		std::swap(facing_before_, facing_);
		gait_.clear();
		facing_.clear();
		advances_ += 1;
	}
	return Grouping{ &gait_before_, &facing_before_, &gait_, &facing_, &holds_, &sides_,
		&picked_ };
}

bool NativeSprites::same_lengths(const Array &units, const PackedInt32Array &ids,
		const PackedVector2Array &starts, const PackedInt32Array &slots,
		const PackedInt32Array &teams, const PackedFloat32Array &sizes,
		const PackedInt32Array &states, const PackedInt32Array &run_ticks,
		const PackedInt32Array &cooldowns, const PackedInt32Array &intervals,
		const PackedByteArray &kinds) const {
	const int64_t n = ids.size();
	// pick() checks the columns it reads; these are the ones only the columns read.
	ERR_FAIL_COND_V_MSG(units.size() != n || starts.size() != n || slots.size() != n ||
					teams.size() != n || sizes.size() != n || states.size() != n ||
					run_ticks.size() != n || cooldowns.size() != n || intervals.size() != n ||
					kinds.size() != n,
			false, "regroup_select: arrays of different lengths");
	return true;
}

Array NativeSprites::packet(const Array &units, const std::vector<std::vector<int32_t>> &picked,
		const Inputs &in, const PackedInt32Array &holds, const PackedInt32Array &sides,
		const Dictionary &flashes, const Dictionary &strikes, int64_t tick) const {
	Array result;
	// The batches' unit lists have the type of the world's (Array[SimUnit]).
	const int64_t unit_type = units.get_typed_builtin();
	const StringName unit_class = units.get_typed_class_name();
	const Variant unit_script = units.get_typed_script();
	result.resize(static_cast<int64_t>(picked.size()) * kRegroupColumns);
	int64_t at = 0;
	for (const auto &list : picked) {
		const int32_t *order = list.data();
		const int64_t count = static_cast<int64_t>(list.size());
		Array listed(Array(), unit_type, unit_class, unit_script);
		listed.resize(count);
		for (int64_t i = 0; i < count; ++i) {
			listed[i] = units[order[i]];
		}
		result[at] = listed;
		write_columns(result, at + 1, order, count, in, holds, sides, flashes, strikes, tick);
		at += kRegroupColumns;
	}
	return result;
}

} // namespace blackday
