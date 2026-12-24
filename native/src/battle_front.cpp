#include "battle_structures.hpp"
#include "battle_ring.hpp"
#include "native_siege_session.h"

namespace blackday {

// The accepted standalone front has no director/lane assignment. The GDScript
// lookup first tries -1, then clamps that sentinel to the first section.
bool NativeSiegeSession::Core::tunnel(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	if (s.team != 1 || o.tunnel_open || !(defense.horde || o.direct || o.focus > 0)) return BD_NO;
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	if (!(w.definitions[size_t(a.def_id)].tags & BattleEvents::BURROWER)) return BD_NO;
	const auto lane = defense.horde && o.wave.lane >= 0 ? size_t(o.wave.lane) : size_t(0);
	const auto hole = w.sections[lane].center + curtain::outward(map, curtain::run(map,lane))*real_t(map.half+a.radius+10);
	if (s.anchor.distance_squared_to(hole) > 31 * 31) {
		move_anchor(i,hole,22.0);
	} else {
		if (o.tunnel_ready == 0) {
			o.tunnel_ready = w.tick + front_abilities.tunnel_ticks;
			BattleEvents events(w);
			BattleStructures(events).tunnel_detected(int64_t(lane));
		}
		if (w.tick >= o.tunnel_ready) {
			o.tunnel_open = true;
			o.every_tick = false;
			return BD_NO;
		}
	}
	s.think_now = false;
	o.every_tick = true;
	s.thought_pass = s.thought_tick = w.tick;
	return true;
}

// Battlefront.update precedes morale. The captured upper bound excludes
// this pass's new squads; each successful activation consumes exactly one
// corpse before the next caster scans the queue. Never retain references
// into the actor, squad or order vectors across enlist().
bool NativeSiegeSession::Core::raise_corpses() {
	if (!front_abilities.summoning || w.tick % 20 != 0 || front_abilities.raised >= front_abilities.limit || w.corpses.empty()) return true;
	// A campaign ring reserves its last row for the wall-window emitter.
	const size_t type = roster.size() - (defense.hollow ? 2 : 1);
	const size_t eligible = w.squads.size();
	for (size_t i = 0; i < eligible && front_abilities.raised < front_abilities.limit; ++i) {
		if (w.squads[i].members.empty() || w.squads[i].support_ready > w.tick) continue;
		const auto &a = w.actors[size_t(w.squads[i].members.front().id - 1)];
		const auto tags = w.definitions[size_t(a.def_id)].tags;
		if (!(tags & BattleEvents::UNDEAD) || !(tags & BattleEvents::MAGE)) continue;
		const auto origin = w.squads[i].anchor;
		const auto facing = w.squads[i].facing;
		for (auto it = w.corpses.begin(); it != w.corpses.end(); ++it) {
			if (it->def_id == int64_t(type) || origin.distance_squared_to(it->position) > front_abilities.reach * front_abilities.reach ||
					map.blocked(origin,it->position,0)) continue;
			if (w.actors.size() + size_t(TRIAL_ROOM) >= MAX_ACTORS) return true; // a full field: the dead lie still
			const auto point = it->position;
			w.corpses.erase(it);
			if (!enlist(type,point,1)) return BD_NO;
			if (defense.hollow && !talk.enlist(w,type)) return BD_NO;
			orders.back().risen = true;
			// BattleSetup gives team one an advance. A summoned squad has no
			// purchase lane to imply it, but must still track blocked flanks.
			if (defense.hollow) orders.back().stance = 0;
			auto &created = w.squads.back();
			created.spirit.initial = 1;
			created.spirit.baseline = front_abilities.baseline;
			created.facing = facing.normalized(); // SimSquad._init
			w.squads[i].support_ready = w.tick + front_abilities.cooldown;
			++front_abilities.raised;
			BattleEvents events(w);
			BattleStructures(events).dead_rising(defense.hollow ? created.key.id : -1);
			break;
		}
	}
	return true;
}

} // namespace blackday
