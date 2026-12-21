#pragma once
#include "battle_events.hpp"

namespace blackday::tactics {
using Vec = godot::Vector2;
using E = BattleEvents;

// All tactics use information already available to the order or lane scan.
// Classic keeps the original rules. No additional rolls or decision passes.
inline double line_cost(int64_t level, const BattleSquad &s, uint64_t tags) {
	if (!level) return 70;
	const double count = double(std::min<size_t>(s.members.size(), 12));
	double cost = 16 + 8 * count;
	if ((tags & E::RANGED) && s.wall_section >= 0) cost += 4 * count;
	if (level == 2 && (tags & E::BRACE) && s.wall_section < 0) cost += 3 * count;
	return cost;
}

inline bool tower_threat(int64_t level, const BattleTower &tower) {
	return tower.hp > 0 && (!level || (!tower.masked && tower.base_damage > 0 && tower.reach > 0));
}

// Alternate fire suppression with exploitation of a weakened front.
// Never draw a unit already in melee away from contact.
inline double matchup(int64_t level, int64_t wave, int64_t tick, uint64_t own, uint64_t foe,
		const BattleSquad &s, const BattleSquad &b, double squared) {
	if (!level || b.routed || squared < 48*48) return 1;
	const bool hard = level == 2;
	const bool shooting = own & E::RANGED;
	if ((own & E::BRACE) && (foe & E::CAVALRY) && squared < 260*260 &&
			(b.anchor - b.previous).dot(s.anchor - b.anchor) > 0) return hard ? 0.22 : 0.35;
	if (shooting && !(foe & E::RANGED) && squared < 140*140) return 0.42;
	if (shooting && (foe & E::RANGED) && b.wall_section >= 0 && (wave & 1))
		return hard ? 0.44 : 0.62;
	if ((own & E::CAVALRY) && !(foe & E::BRACE) && (foe & E::RANGED) &&
			b.wall_section < 0 && b.contact_until < tick) return hard ? 0.36 : 0.56;
	if ((shooting || (own & E::FAST)) && b.spirit.role == BattleSpirit::MEDIC)
		return hard ? 0.35 : 0.55;
	if (!(wave & 1) && !b.spirit.immune && b.spirit.resolve < (hard ? 50 : 35))
		return 0.58;
	return 1;
}

// Beyond the inner perimeter, only distant squads behind the assault
// can be bypassed. A defender barring the route always stops the column.
inline bool bypass(Vec advance, Vec threat, double squared) {
	return squared >= 170*170 && advance.dot(threat) < 0;
}

inline bool change_front(int64_t level, int64_t waves, bool open, int losses) {
	return level == 2 && waves > 0 && !open && losses >= 4;
}

// A reserve can exploit a permanent opening. A gate opened as bait
// cannot trigger this commitment. Never borrow from the next wave.
inline bool rush_reserve(int64_t level, int64_t ticks_left, const BattleSection &lane) {
	return level == 2 && ticks_left > 0 && ticks_left <= 80 && lane.hp <= 0;
}

// Lead a crossing formation, with a short horizon so a reversal is recoverable.
inline Vec intercept(const BattleSquad &b, int64_t level) {
	const Vec lead = (b.anchor - b.previous) * real_t(level == 2 ? 12 : 7);
	return b.anchor + lead.limit_length(48);
}

inline Vec escape(Vec at, Vec away, godot::Rect2 bounds, double radius) {
	const auto room = bounds.grow(real_t(-radius));
	const Vec end = at + away * 100.0f;
	if (room.has_point(end)) return end;
	// A straight retreat would hit the edge. Slide toward the roomier side.
	const Vec side(-away.y, away.x);
	const Vec turn = side.dot(room.get_center() - at) < 0 ? -side : side;
	return (at + turn * 90.0f + away * 30.0f).clamp(room.position, room.get_end());
}

inline double shot_cost(int64_t level, double gap, const BattleActor &b) {
	// A close attacker always outranks a wounded soldier in the rear.
	if (!level || gap <= 22 || b.hp * 3 > b.max_hp) return gap;
	return std::max(23.0, gap - 32);
}
} // namespace blackday::tactics
