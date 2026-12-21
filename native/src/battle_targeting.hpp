#pragma once

#include "battle_events.hpp"

namespace blackday {

// An explicit attack names a squad. Keep a valid individual target, but do
// not pin a melee fighter to someone across a wall or on a different level.
// Movement toward the ordered squad remains the squad controller's job.
inline int64_t focus_target(const BattleState &w, const siege_shadow::Map &map,
		const BattleActor &a, const BattleSquad &enemy, const BattleActor *current, bool balanced) {
	const auto tags = w.definitions[size_t(a.def_id)].tags;
	const auto accessible = [&](const BattleActor &b) {
		if (!(tags & BattleEvents::RANGED))
			return a.z == b.z && !map.blocked(a.position, b.position, a.z);
		return !balanced || a.z > 0 || b.z > 0 || (tags & BattleEvents::FLYER) ||
				(w.definitions[size_t(b.def_id)].tags & BattleEvents::FLYER) ||
				!map.blocked(a.position, b.position, 0);
	};
	if (current && current->alive && current->squad_id == enemy.key.id && accessible(*current))
		return current->key.id;

	double best = siege_shadow::inf;
	int64_t selected = -1;
	for (const auto &key : enemy.members) {
		const auto &b = w.actors[size_t(key.id - 1)];
		if (!b.alive || &b == current) continue;
		const double distance = siege_shadow::dist(a.position, b.position) - a.radius - b.radius;
		if (distance >= best || !accessible(b)) continue;
		best = distance;
		selected = key.id;
	}
	return selected;
}

} // namespace blackday
