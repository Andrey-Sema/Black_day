// UnitAI.update for the soldiers of one squad on the open field (docs/CPP_MODULES.md, section 12).
//
// Within one squad the soldiers do not depend on each other: a soldier looks for and steps
// towards enemies only, and enemies do not move while his squad is updated. So the squad is
// stepped in one call, in member order, and gives exactly what the GDScript reference gives,
// as long as nothing happens that only GDScript can do. Such a soldier (a blow, a shooter, a
// wounded man falling back...) is left untouched: the call stops before him and returns his
// index, GDScript updates him with the reference and calls again from the next soldier.
//
// The arithmetic repeats GDScript's: Vector2 in single precision (godot-cpp's Vector2 is the
// engine's), scalars in double, scalar-times-vector rounds the scalar to float first, the same
// order of operations. Built with -ffp-contract=off (no FMA), see SConstruct.

#include "native_targets.h"

#include <godot_cpp/core/class_db.hpp>

#include <cmath>

using namespace godot;

namespace blackday {
namespace {

// Layout of the input (SoldierBatch in src/sim/soldier_batch.gd writes the same indices).
enum Header : int64_t {
	kTick = 0,
	kInContact,
	kHoldGround,
	kBraceMode,
	kOrderNone,
	kFlankSquad,
	kMarching,
	kFleeing,
	kStanding,
	kPace,
	kFiles,
	kRightX,
	kRightY,
	kSpacing,
	kAnchorX,
	kAnchorY,
	kFacingX,
	kFacingY,
	kMorale,
	kMaxRadius,
	kMaxBodyRadius,
	kMinX,
	kMinY,
	kEndX,
	kEndY,
	kCount,
	kSettleCandidate, // the squad may settle: report whether a soldier stirs (SquadCadence)
	kSquadRange,      // SimSquad.attack_range()
	kAtWill,          // fire_mode == AT_WILL
	kEnemyCount,      // members of the target squad, listed after the soldiers
	kEnemiesListed,   // the list is there (a squad of shooters): others hand shooters back
	kHeaderSize,
};

// Per soldier. Position comes from the mirror. kFresh = 1: the fields after it are new (the
// soldier was marked dirty) and replace the mirror's; 0: they are not written, the mirror's
// copy is current.
enum Member : int64_t {
	kId = 0,
	kState,
	kStill,
	kShovedX,
	kShovedY,
	kFresh,
	kCooldown,
	kEngaged,
	kTarget,
	kSlot,
	kPhase,
	kWithdrawing,
	kSlowFactor,
	kSlowUntil,
	kBlocked,
	kBlockedGap,
	kFlankUntil,
	kFlankSide,
	kPrevX, // prev_pos, for a squad that may settle
	kPrevY,
	kMemberSize,
};

// Result: [stop, stirred, changed rows, then one row per soldier that changed].
enum Result : int64_t {
	kResultStop = 0,
	kResultStirred,
	kResultRows,
	kResultHeader,
};

enum Output : int64_t {
	kOutIndex = 0,
	kOutMask,
	kOutState,
	kOutTarget,
	kOutCooldown,
	kOutEngaged,
	kOutBlocked,
	kOutBlockedGap,
	kOutFlankUntil,
	kOutFlankSide,
	kOutPosX,
	kOutPosY,
	kOutSize,
};

enum Changed : int64_t {
	kChangedPos = 1,
	kChangedState = 2,
	kChangedTarget = 4,
	kChangedCooldown = 8,
	kChangedEngaged = 16,
	kChangedBlocked = 32,
	kChangedFlank = 64,
};

constexpr int64_t kConstantCount = 23;
constexpr int64_t kMaxMembers = 1 << 16;
// Integers travel as doubles: exact up to 2^53. Anything else (NaN, infinity, out of range)
// is refused before the cast, which would be undefined behaviour.
constexpr double kMaxExact = 9007199254740992.0;

bool int_of(double value, int64_t &out) {
	if (!(value >= -kMaxExact && value <= kMaxExact)) {
		return false;
	}
	out = static_cast<int64_t>(value);
	return true;
}

int64_t as_int(double value) {
	int64_t out = 0;
	int_of(value, out);
	return out; // only for values int_of has already accepted
}

// GDScript's minf/maxf.
double min_f(double a, double b) {
	return a < b ? a : b;
}

double max_f(double a, double b) {
	return a > b ? a : b;
}

// Godot's Vector2 * float: the double is rounded to real_t first.
Vector2 scaled(const Vector2 &v, double s) {
	return v * static_cast<real_t>(s);
}

struct Squad {
	bool settle = false;
	double attack_range = 0.0;
	bool at_will = false;
	int64_t tick = 0;
	bool in_contact = false;
	bool hold_ground = false;
	bool brace_mode = false;
	bool order_none = false;
	bool flank = false;
	bool marching = false;
	bool fleeing = false;
	bool standing = false;
	double pace = 0.0;
	int64_t files = 1;
	Vector2 right;
	double spacing = 0.0;
	Vector2 anchor;
	Vector2 facing;
	bool morale = false;
	double max_radius = 0.0;
	double max_body_radius = 0.0;
	Vector2 field_min;
	Vector2 field_end;
};

struct Soldier {
	int64_t id = 0;
	int64_t state = 0;
	Vector2 pos;
	int64_t cooldown = 0;
	int64_t engaged = 0;
	int64_t target = -1;
	int64_t still = 0;
	Vector2 shoved;
	bool withdrawing = false;
	int64_t slot_index = 0;
	int64_t blocked = 0;
	double blocked_gap = 0.0;
	int64_t flank_until = 0;
	int64_t flank_side = 1;
	double slow_factor = 1.0;
	int64_t slow_until = 0;
	int64_t phase = 0;
	Vector2 prev;
	// From the mirror.
	double radius = 0.0;
	double speed = 0.0;
	double attack_range = 0.0;
	int64_t team = 0;
	bool ranged = false;
	bool can_brace = false;
};

} // namespace

bool NativeTargets::configure_soldiers(const PackedFloat64Array &constants) {
	if (constants.size() != kConstantCount) {
		return false;
	}
	for (int64_t i = 0; i < kConstantCount; ++i) {
		int64_t whole = 0;
		if (!std::isfinite(constants[i]) || !int_of(constants[i], whole)) {
			return false;
		}
	}
	const auto *c = constants.ptr();
	SoldierRules r;
	r.leash = c[0];
	r.retarget_period = as_int(c[1]);
	r.backup_reach = c[2];
	r.catch_up_speed = c[3];
	r.catch_up_gap = c[4];
	r.slot_rest = c[5];
	r.slot_yield = c[6];
	r.sticky_reach = c[7];
	r.settled_ticks = as_int(c[8]);
	r.tick_rate = as_int(c[9]);
	r.flank_blocked_ticks = as_int(c[10]);
	r.flank_ticks = as_int(c[11]);
	r.flank_cooldown_ticks = as_int(c[12]);
	r.flank_leash = c[13];
	r.flank_search = c[14];
	r.flank_sidestep = c[15];
	r.state_idle = as_int(c[16]);
	r.state_moving = as_int(c[17]);
	r.state_attacking = as_int(c[18]);
	r.state_bracing = as_int(c[19]);
	r.state_dead = as_int(c[20]);
	r.state_fled = as_int(c[21]);
	if (as_int(c[22]) != kMemberSize || r.retarget_period < 1 || r.tick_rate < 1) {
		return false;
	}
	r.ready = true;
	rules_ = r;
	return true;
}

// Steps members start..count-1 of one squad. The result is [stop, stirred, rows, then
// kOutSize numbers per soldier that changed]: stop is the first member GDScript must update
// (count when the squad is done), stirred whether a soldier in start..stop-1 keeps a squad
// that may settle from settling. stop is -1 when the input is not valid: GDScript then
// updates the rest of the squad itself.
PackedFloat64Array NativeTargets::soldiers(const PackedFloat64Array &input, int64_t start) {
	return step_members<false>(input, start, false, false, 0.0);
}

PackedFloat64Array NativeTargets::siege_soldiers(const PackedFloat64Array &input, int64_t start,
		bool balance, bool east_buildings, double slack) {
	if (!siege_ready_ || !(slack >= 0 && slack < 1e6)) {
		return PackedFloat64Array();
	}
	return step_members<true>(input, start, balance, east_buildings, slack);
}

template <bool Siege>
PackedFloat64Array NativeTargets::step_members(const PackedFloat64Array &input, int64_t start,
		bool balance, bool east_buildings, double slack) {
	// Five extra counters on siege replies: committed live members, target searches,
	// movement decisions and whether the refused member had reached each operation.
	constexpr int64_t result_header = Siege ? kResultHeader + 5 : int64_t(kResultHeader);
	int64_t accepted = 0, targets = 0, moves = 0;
	bool searched = false, moved = false;
	const auto &map = siege_map_;

	PackedFloat64Array &out = soldier_out_;
	if (out.resize(result_header) != OK) {
		return PackedFloat64Array();
	}
	double *o = out.ptrw();
	o[kResultStop] = -1.0;
	o[kResultStirred] = 0.0;
	o[kResultRows] = 0.0;
	const int64_t size = input.size();
	if (!rules_.ready || cell_size_ == 0.0 || size < kHeaderSize) {
		return out;
	}
	const double *in = input.ptr();
	int64_t count = 0;
	int64_t enemies = 0;
	int64_t whole = 0;
	if (!int_of(in[kCount], count) || !int_of(in[kEnemyCount], enemies) ||
			!int_of(in[kTick], whole) || !int_of(in[kFiles], whole) || count < 0 ||
			count > kMaxMembers || enemies < 0 || enemies > kMaxMembers ||
			size != kHeaderSize + count * kMemberSize + enemies || start < 0 || start > count) {
		return out;
	}
	const double *enemy_ids = in + kHeaderSize + count * kMemberSize;
	// Every integer is checked before anything changes: a refused input leaves the mirror as
	// it was, and GDScript updates the squad itself.
	for (int64_t e = 0; e < enemies; ++e) {
		if (!int_of(enemy_ids[e], whole)) {
			return out;
		}
	}
	for (int64_t i = start; i < count; ++i) {
		const double *m = in + kHeaderSize + i * kMemberSize;
		if (!int_of(m[kId], whole) || !int_of(m[kState], whole) || !int_of(m[kStill], whole)) {
			return out;
		}
		if (m[kFresh] != 0.0) {
			for (const int64_t field : { kCooldown, kEngaged, kTarget, kSlot, kPhase, kSlowUntil,
						 kBlocked, kFlankUntil, kFlankSide }) {
				if (!int_of(m[field], whole)) {
					return out;
				}
			}
		}
	}
	const SoldierRules &r = rules_;
	Squad q;
	q.settle = in[kSettleCandidate] != 0.0;
	q.attack_range = in[kSquadRange];
	q.at_will = in[kAtWill] != 0.0;
	const bool enemies_listed = in[kEnemiesListed] != 0.0;
	q.tick = as_int(in[kTick]);
	q.in_contact = in[kInContact] != 0.0;
	q.hold_ground = in[kHoldGround] != 0.0;
	q.brace_mode = in[kBraceMode] != 0.0;
	q.order_none = in[kOrderNone] != 0.0;
	q.flank = in[kFlankSquad] != 0.0;
	q.marching = in[kMarching] != 0.0;
	q.fleeing = in[kFleeing] != 0.0;
	q.standing = in[kStanding] != 0.0;
	q.pace = in[kPace];
	q.files = as_int(in[kFiles]);
	q.right = Vector2(static_cast<real_t>(in[kRightX]), static_cast<real_t>(in[kRightY]));
	q.spacing = in[kSpacing];
	q.anchor = Vector2(static_cast<real_t>(in[kAnchorX]), static_cast<real_t>(in[kAnchorY]));
	q.facing = Vector2(static_cast<real_t>(in[kFacingX]), static_cast<real_t>(in[kFacingY]));
	q.morale = in[kMorale] != 0.0;
	q.max_radius = in[kMaxRadius];
	q.max_body_radius = in[kMaxBodyRadius];
	q.field_min = Vector2(static_cast<real_t>(in[kMinX]), static_cast<real_t>(in[kMinY]));
	q.field_end = Vector2(static_cast<real_t>(in[kEndX]), static_cast<real_t>(in[kEndY]));
	if (q.files < 1) {
		return out;
	}

	// SimSquad.slot_position (off the wall).
	const auto slot_position = [&](int64_t index) {
		const int64_t rank = index / q.files;
		const int64_t file = index % q.files;
		const double lateral =
				(static_cast<double>(file) - static_cast<double>(q.files - 1) * 0.5) * q.spacing;
		return q.anchor + scaled(q.right, lateral) -
				scaled(q.facing, static_cast<double>(rank) * q.spacing);
	};

	// Ground soldiers only in the siege specialization. Water and fronts never enter it.
	const auto move_towards = [&](Soldier &s, const Vector2 &point, double stop_distance,
									  double speed_factor) {
		moved = true;
		const Vector2 goal = Siege ? map.detour(s.pos, map.goal(s.pos, point, s.radius), s.radius) : point;
		const Vector2 offset = goal - s.pos;
		const double distance = offset.length();
		const double stop = stop_distance;
		if (distance <= stop) {
			return true;
		}
		const double slow = s.slow_until > q.tick ? s.slow_factor : 1.0;
		const double step_len = s.speed * speed_factor * slow / static_cast<double>(r.tick_rate);
		const Vector2 direction = offset / static_cast<real_t>(distance);
		const double travel = min_f(step_len, distance - stop);
		const Vector2 wanted = (s.pos + scaled(direction, travel)).clamp(q.field_min, q.field_end);
		s.pos = Siege ? map.slide(s.pos, map.step(s.pos, wanted, s.radius), s.radius) : wanted;
		return travel < step_len;
	};

	// UnitAI._go_to_slot.
	const auto go_to_slot = [&](Soldier &s, const Vector2 &slot) {
		const double gap = s.pos.distance_to(slot);
		const double radius = s.radius;
		if (q.standing) {
			if (gap <= radius * r.slot_rest) {
				return true;
			}
			if (gap <= radius * r.slot_yield) {
				const bool settled = s.still >= r.settled_ticks;
				if (settled || s.shoved.dot(slot - s.pos) < 0.0) {
					return true;
				}
			}
		}
		const double catch_up =
				1.0 + (r.catch_up_speed - 1.0) * min_f(gap / (radius * r.catch_up_gap), 1.0);
		return move_towards(s, slot, 0.0, q.pace * catch_up);
	};

	// Flanking.side.
	const auto flank_side = [&](const Soldier &s, const Vector2 &target_pos) -> int64_t {
		const Vector2 across(-q.facing.y, q.facing.x);
		double lean = (s.pos - target_pos).dot(across);
		if (std::fabs(lean) < s.radius) {
			lean = (s.pos - q.anchor).dot(across);
		}
		if (std::fabs(lean) < 0.01) {
			return s.id % 2 == 0 ? 1 : -1;
		}
		return lean > 0.0 ? 1 : -1;
	};

	// Flanking.track (Flanking.allowed is q.flank: these soldiers are never shooters).
	const auto track = [&](Soldier &s, const Vector2 &target_pos) {
		if (s.flank_until > q.tick || !q.flank) {
			s.blocked = 0;
			return;
		}
		if (q.tick < s.flank_until + r.flank_cooldown_ticks) {
			return;
		}
		const double gap = s.pos.distance_to(target_pos);
		if (s.blocked == 0 || gap < s.blocked_gap - s.radius) {
			s.blocked = 0;
			s.blocked_gap = gap;
		}
		s.blocked += 1;
		if (s.blocked < r.flank_blocked_ticks) {
			return;
		}
		s.blocked = 0;
		s.flank_until = q.tick + r.flank_ticks;
		s.flank_side = flank_side(s, target_pos);
	};

	// Flanking.waypoint.
	const auto waypoint = [&](const Soldier &s, const Vector2 &target_pos, double target_radius,
								  const Vector2 &wanted) {
		const Vector2 across =
				scaled(Vector2(-q.facing.y, q.facing.x), static_cast<double>(s.flank_side));
		const double off_side = (s.pos - target_pos).dot(across);
		if (off_side >= s.radius * 2.5 + target_radius) {
			return wanted;
		}
		const Vector2 ahead = (target_pos - s.pos).normalized();
		return s.pos + scaled(scaled((scaled(across, r.flank_sidestep) + ahead).normalized(), s.radius), 2.0);
	};

	// CombatRules.gap_between with a mirrored body.
	const auto gap_to = [&](const Soldier &s, Slot other) {
		return s.pos.distance_to(Vector2(x_[other], y_[other])) - s.radius - radii_[other];
	};

	const auto melee_clear = [&](const Soldier &s, Slot slot) {
		return !Siege || (heights_[slot] == 0 && !map.blocked(s.pos, Vector2(x_[slot], y_[slot]), 0));
	};
	const auto shot_clear = [&](const Soldier &s, Slot slot) {
		if (!Siege || !balance || heights_[slot] > 0 || (flags_[slot] & kFlagFlyer)) return true;
		const Vector2 target(x_[slot], y_[slot]);
		if (map.blocked(s.pos, target, 0)) return false;
		for (const Rect2 &wall : map.walls) {
			const double t = siege_shadow::Map::entry(wall, s.pos, target);
			if (t >= 0 && t < 1) return false;
		}
		return true;
	};
	// Conservative bounds only. Effects on masonry, works and buildings remain with
	// GDScript, including cases where the attack simply waits out its cooldown.
	const auto may_strike = [&](const Soldier &s) {
		if (!Siege || s.team != 1) return false;
		const double reach = s.radius + s.attack_range;
		if (!s.ranged) {
			for (const Rect2 &solid : map.solids) {
				if (solid.grow(real_t(reach)).has_point(s.pos)) return true;
			}
		}
		if (east_buildings || s.pos.x <= map.x + map.half + reach + slack) return true;
		return !map.back.empty() && (s.pos.y < map.north || s.pos.y > map.south);
	};

	// UnitAI._nearest_in_squad over the target squad.
	// The pick is the smallest gap within reach, ties to the lower id: the order of the list
	// does not matter. False when a member is off the mirror (the reference sees him).
	const auto nearest_in_squad = [&](const Soldier &s, double reach, int64_t &best) {
		best = -1;
		double best_gap = reach;
		for (int64_t e = 0; e < enemies; ++e) {
			const int64_t id = as_int(enemy_ids[e]);
			Slot other = 0;
			if (!find_slot(id, other)) {
				return false;
			}
			if (!(flags_[other] & kFlagAlive)) {
				continue;
			}
			const double gap = gap_to(s, other);
			if (gap <= best_gap && (best < 0 || gap < best_gap || id < best) && shot_clear(s, other)) {
				best = id;
				best_gap = gap;
			}
		}
		return true;
	};

	const auto alive_state = [&](int64_t state) {
		return state != r.state_dead && state != r.state_fled;
	};

	bool stirred = false;
	int64_t rows = 0;
	const auto stop_at = [&](int64_t index) {
		if (out.resize(result_header + rows * kOutSize) != OK || out.size() < result_header) {
			out = PackedFloat64Array(); // GDScript refuses a short answer and takes the squad
			return out;
		}
		double *done = out.ptrw();
		done[kResultStop] = static_cast<double>(index);
		done[kResultStirred] = stirred ? 1.0 : 0.0;
		done[kResultRows] = static_cast<double>(rows);
		if (Siege) {
			done[3] = static_cast<double>(accepted);
			done[4] = static_cast<double>(targets);
			done[5] = static_cast<double>(moves);
			done[6] = index < count && searched ? 1.0 : 0.0;
			done[7] = index < count && moved ? 1.0 : 0.0;
		}
		return out;
	};

	for (int64_t i = start; i < count; ++i) {
		const double *m = in + kHeaderSize + i * kMemberSize;
		searched = false;
		moved = false;
		Soldier s;
		s.id = as_int(m[kId]);
		s.state = as_int(m[kState]);
		s.still = as_int(m[kStill]);
		s.shoved = Vector2(static_cast<real_t>(m[kShovedX]), static_cast<real_t>(m[kShovedY]));
		s.prev = Vector2(static_cast<real_t>(m[kPrevX]), static_cast<real_t>(m[kPrevY]));
		if (!alive_state(s.state)) {
			stirred = true; // UnitAI.update returns at once; a dead man is not at rest
			continue;
		}
		Slot own = 0;
		if (!find_slot(s.id, own)) {
			return stop_at(i);
		}
		if (Siege && (heights_[own] != 0 || s.still < 0 || (flags_[own] & kFlagFlyer))) {
			return stop_at(i);
		}
		SoldierRow &row = soldier_rows_[own];
		if (m[kFresh] != 0.0) {
			row.cooldown = as_int(m[kCooldown]);
			row.engaged = as_int(m[kEngaged]);
			row.target = as_int(m[kTarget]);
			row.slot_index = as_int(m[kSlot]);
			row.phase = as_int(m[kPhase]);
			row.withdrawing = m[kWithdrawing] != 0.0;
			row.slow_factor = m[kSlowFactor];
			row.slow_until = as_int(m[kSlowUntil]);
			row.blocked = as_int(m[kBlocked]);
			row.blocked_gap = m[kBlockedGap];
			row.flank_until = as_int(m[kFlankUntil]);
			row.flank_side = as_int(m[kFlankSide]);
			row.filled = true;
		}
		if (!row.filled || row.slot_index < 0) {
			return stop_at(i); // never sent (GDScript marks every new body): the reference
		}
		s.pos = Vector2(x_[own], y_[own]);
		s.cooldown = row.cooldown;
		s.engaged = row.engaged;
		s.target = row.target;
		s.withdrawing = row.withdrawing;
		s.slot_index = row.slot_index;
		s.blocked = row.blocked;
		s.blocked_gap = row.blocked_gap;
		s.flank_until = row.flank_until;
		s.flank_side = row.flank_side;
		s.slow_factor = row.slow_factor;
		s.slow_until = row.slow_until;
		s.phase = row.phase;
		const Soldier before = s;
		s.radius = radii_[own];
		s.speed = speeds_[own];
		s.attack_range = reaches_[own];
		s.team = teams_[own];
		s.ranged = (flags_[own] & kFlagRanged) != 0;
		s.can_brace = (flags_[own] & kFlagBrace) != 0;

		// Decide on a copy; a soldier GDScript must take is handed back unchanged.
		bool handled = true;
		if (s.cooldown > 0) {
			s.cooldown -= 1;
		}
		if (s.engaged > 0) {
			s.engaged -= 1;
		}
		if (q.morale && s.withdrawing) {
			handled = false; // falls back wounded: BattleMorale.move_fugitive
		} else if (s.ranged && !q.marching && !enemies_listed) {
			handled = false; // a shooter in a squad of another kind: no target list
		} else {
			const Vector2 slot = slot_position(s.slot_index);
			if (q.marching) {
				bool struck_back = false;
				if (s.engaged > 0 && !q.fleeing) {
					// UnitAI._strike_back
					searched = true;
					const double reach = s.ranged ? r.backup_reach : s.attack_range;
					const int64_t foe = pick<Siege>(s.pos, s.radius, reach + r.sticky_reach,
							q.max_body_radius, s.team, q.morale);
					if (foe == kFallback || (foe >= 0 && s.cooldown == 0)) {
						handled = false; // the reference decides, or the blow lands
					} else if (foe >= 0) {
						s.state = r.state_attacking;
						s.target = foe;
						struck_back = true;
					}
				}
				if (handled && !struck_back) {
					s.state = r.state_moving;
					go_to_slot(s, slot);
				}
			} else {
				// UnitAI._target (squad.order is not ATTACK: SoldierBatch checks it).
				const bool urgent = (q.in_contact || q.hold_ground) && !s.ranged;
				Slot current = 0;
				bool has_current = false;
				bool current_alive = false;
				if (s.target != -1) {
					if (!find_slot(s.target, current)) {
						handled = false; // not on the grid: what world.get_unit says is GDScript's
					} else {
						has_current = true;
						current_alive = (flags_[current] & kFlagAlive) != 0;
					}
				}
				int64_t best = -1;
				if (handled) {
					const bool lost = s.target != -1 && !current_alive;
					const bool idle_in_contact = urgent && !has_current;
					const bool scheduled = (q.tick + s.phase) % r.retarget_period == 0;
					searched = lost || idle_in_contact || scheduled;
					if (!lost && !idle_in_contact && !scheduled) {
						best = has_current ? s.target : -1;
					} else if (s.ranged) {
						if (!nearest_in_squad(s, q.attack_range, best)) {
							handled = false;
						} else {
							Slot picked = 0;
							if (best < 0 || (find_slot(best, picked) && gap_to(s, picked) > r.backup_reach)) {
								const int64_t close = pick<Siege>(s.pos, s.radius, r.backup_reach + s.radius,
										q.max_body_radius, s.team, q.morale);
								if (close == kFallback) {
									handled = false;
								} else if (close >= 0) {
									best = close;
								}
							}
							s.target = best;
						}
					} else {
						double reach = s.attack_range + s.radius + q.max_radius;
						if (!q.hold_ground) {
							reach += r.leash;
						}
						const bool going_round = s.flank_until > q.tick;
						if (q.flank && (scheduled || going_round)) {
							reach = max_f(reach, r.flank_search + (going_round ? r.flank_leash : 0.0));
						}
						best = pick<Siege>(s.pos, s.radius, reach, q.max_body_radius, s.team, q.morale);
						if (best == kFallback) {
							handled = false;
						} else {
							s.target = best;
						}
					}
				}
				Slot foe = 0;
				const bool has_foe = handled && best >= 0;
				if (has_foe && !find_slot(best, foe)) {
					handled = false; // a target without a mirror row
				}
				if (handled && s.ranged) {
					// UnitAI._shooter (Combat.melee_possible and shot_clear hold off the wall).
					bool done = false;
					if (has_foe) {
						const double gap = gap_to(s, foe);
						if (gap <= r.backup_reach && melee_clear(s, foe)) {
							s.state = r.state_attacking;
							if (s.cooldown == 0) {
								handled = false; // Combat.backup_attack
							}
							done = true;
						} else {
							const bool in_formation = s.pos.distance_to(slot) < q.spacing;
							if (gap <= q.attack_range && in_formation && shot_clear(s, foe)) {
								s.state = r.state_attacking;
								if (s.cooldown == 0 && q.at_will) {
									handled = false; // Combat.fire
								} else {
									go_to_slot(s, slot);
								}
								done = true;
							}
						}
					}
					if (handled && !done) {
						const bool arrived = go_to_slot(s, slot);
						if (arrived && may_strike(s)) handled = false;
						s.state = arrived ? r.state_idle : r.state_moving;
					}
				} else if (handled) {
					// UnitAI._melee (Combat.melee_possible is true off the wall).
					bool stepped = false;
					if (has_foe && melee_clear(s, foe)) {
						const Vector2 target_pos(x_[foe], y_[foe]);
						const double target_radius = radii_[foe];
						const double gap = s.pos.distance_to(target_pos) - s.radius - target_radius;
						double reach = s.attack_range;
						if (s.state == r.state_attacking) {
							reach += r.sticky_reach;
						}
						if (gap <= reach) {
							if (s.cooldown == 0) {
								handled = false; // the blow: Combat.melee_attack
							} else {
								s.state = r.state_attacking;
								s.blocked = 0;
							}
							stepped = true;
						} else {
							const bool waits_for_horse = s.can_brace && (flags_[foe] & kFlagCavalry) != 0;
							if (!q.brace_mode && !waits_for_horse && (!q.hold_ground || !q.order_none)) {
								const double stop = s.radius + target_radius + s.attack_range * 0.9;
								Vector2 wanted =
										target_pos - scaled((target_pos - s.pos).normalized(), stop);
								double leash = r.leash;
								if (s.flank_until > q.tick && q.flank) {
									wanted = waypoint(s, target_pos, target_radius, wanted);
									leash = r.flank_leash;
								}
								const Vector2 from_slot = wanted - slot;
								if (from_slot.length() > leash) {
									wanted = slot + scaled(from_slot.normalized(), leash);
								}
								track(s, target_pos);
								const bool reached = move_towards(s, wanted, 0.5, q.pace);
								s.state = reached ? r.state_idle : r.state_moving;
								stepped = true;
							}
						}
					}
					if (handled && !stepped && may_strike(s)) handled = false;
					if (handled && !stepped) {
						const bool arrived = go_to_slot(s, slot);
						if (q.brace_mode && arrived) {
							s.state = r.state_bracing;
						} else {
							s.state = arrived ? r.state_idle : r.state_moving;
						}
					}
				}
			}
		}
		int64_t cx, cy;
		if (handled && s.pos != before.pos && (!coordinate(s.pos.x, cx) || !coordinate(s.pos.y, cy))) {
			handled = false; // GDScript marks the row and the mirror retires
		}
		if (!handled) {
			return stop_at(i);
		}
		// SquadCadence.soldiers: a soldier who moved or is not at rest keeps the squad awake.
		if (q.settle && !stirred &&
				(s.pos != s.prev || (s.state != r.state_idle && s.state != r.state_bracing) ||
						s.withdrawing)) {
			stirred = true;
		}
		int64_t mask = 0;
		if (s.pos != before.pos) {
			mask |= kChangedPos;
		}
		if (s.state != before.state) {
			mask |= kChangedState;
		}
		if (s.target != before.target) {
			mask |= kChangedTarget;
		}
		if (s.cooldown != before.cooldown) {
			mask |= kChangedCooldown;
		}
		if (s.engaged != before.engaged) {
			mask |= kChangedEngaged;
		}
		if (s.blocked != before.blocked || s.blocked_gap != before.blocked_gap) {
			mask |= kChangedBlocked;
		}
		if (s.flank_until != before.flank_until || s.flank_side != before.flank_side) {
			mask |= kChangedFlank;
		}
		if (mask == 0) {
			++accepted;
			targets += searched;
			moves += moved;
			continue;
		}
		if (out.resize(result_header + (rows + 1) * kOutSize) != OK) {
			return stop_at(i); // out of memory: nothing of this soldier is committed
		}
		++accepted;
		targets += searched;
		moves += moved;
		// Commit: the mirror keeps what GDScript is about to write back.
		if (mask & kChangedPos) {
			place(own, s.pos);
		}
		row.cooldown = s.cooldown;
		row.engaged = s.engaged;
		row.target = s.target;
		row.blocked = s.blocked;
		row.blocked_gap = s.blocked_gap;
		row.flank_until = s.flank_until;
		row.flank_side = s.flank_side;
		double *w = out.ptrw() + result_header + rows * kOutSize;
		++rows;
		w[kOutIndex] = static_cast<double>(i);
		w[kOutMask] = static_cast<double>(mask);
		w[kOutState] = static_cast<double>(s.state);
		w[kOutTarget] = static_cast<double>(s.target);
		w[kOutCooldown] = static_cast<double>(s.cooldown);
		w[kOutEngaged] = static_cast<double>(s.engaged);
		w[kOutBlocked] = static_cast<double>(s.blocked);
		w[kOutBlockedGap] = s.blocked_gap;
		w[kOutFlankUntil] = static_cast<double>(s.flank_until);
		w[kOutFlankSide] = static_cast<double>(s.flank_side);
		w[kOutPosX] = static_cast<double>(s.pos.x);
		w[kOutPosY] = static_cast<double>(s.pos.y);
	}
	return stop_at(count);
}

} // namespace blackday
