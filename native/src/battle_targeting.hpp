#pragma once

#include "battle_events.hpp"

namespace blackday {

// An explicit attack names a squad. Keep a valid individual target, but do
// not pin a melee fighter to someone across a wall or on a different level.
// Movement toward the ordered squad remains the squad controller's job.
inline int64_t focus_target(const BattleState &w, const siege_shadow::Map &map,
		const BattleActor &a, const BattleSquad &enemy, const BattleActor *current, bool balanced, bool tactical) {
	const auto tags = w.definitions[size_t(a.def_id)].tags;
	const auto accessible = [&](const BattleActor &b) {
		if (!(tags & BattleEvents::RANGED))
			return !tactical || (a.z == b.z && !map.blocked(a.position, b.position, a.z));
		return !balanced || a.z > 0 || b.z > 0 ||
				(tactical && ((tags | w.definitions[size_t(b.def_id)].tags) & BattleEvents::FLYER)) ||
				!map.shot_blocked(a.position, b.position);
	};
	const bool assigned = current && current->alive && current->squad_id == enemy.key.id;
	if (assigned && accessible(*current))
		return current->key.id;

	double best = siege_shadow::inf;
	int64_t selected = -1;
	// With no open path the order still needs its pursuit target for
	// movement and replay. This never grants permission to strike.
	const bool melee = tactical && !(tags & BattleEvents::RANGED);
	int64_t pursuit = melee && assigned ? current->key.id : -1;
	double closest = siege_shadow::inf;
	for (const auto &key : enemy.members) {
		const auto &b = w.actors[size_t(key.id - 1)];
		if (!b.alive || &b == current) continue;
		const double distance = siege_shadow::dist(a.position, b.position) - a.radius - b.radius;
		if (melee && !assigned && distance < closest) {
			closest = distance;
			pursuit = key.id;
		}
		if (distance >= best || !accessible(b)) continue;
		best = distance;
		selected = key.id;
	}
	return selected > 0 ? selected : pursuit;
}

} // namespace blackday
