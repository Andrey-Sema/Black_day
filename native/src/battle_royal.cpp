#include "native_siege_session.h"
#include "battle_formation.hpp"
#include "battle_ring.hpp"

namespace blackday {
using siege_shadow::vec;

bool NativeSiegeSession::Core::royal_aid() {
	const auto &aid = defense.incident;
	// Reinforcements themselves are not among the survivors being rallied.
	for (size_t i = 0; i < w.squads.size(); ++i) {
		auto &s = w.squads[i];
		if (s.team || s.members.empty()) continue;
		if (w.actors[size_t(s.members.front().id-1)].def_id == defense.evacuation.type) continue;
		godot::Vector2 centre;
		bool living = false;
		for (const auto &key : s.members) {
			const auto &body = w.actors[size_t(key.id - 1)];
			living |= body.alive;
			centre += body.position;
		}
		if (!living) continue;
		orders[i].wave.grace_until = w.tick + aid.grace;
		s.spirit.resolve += aid.boost;
		if (s.routed) {
			s.spirit.broken = false;
			if (!rally(i,centre / real_t(s.members.size()))) return false;
		}
		for (const auto &key : s.members) w.actors[size_t(key.id - 1)].withdrawing = false;
	}

	for (int lane = -1; lane <= 1; ++lane) {
		const auto &unit = aid.relief[lane > 0 ? 1 : 0];
		const size_t type = size_t(unit.type);
		const auto &def = roster[type];
		const auto y = std::clamp(double(keep.y) + lane * 85.0,
				double(map.bounds.position.y) + 32, double(map.bounds.get_end().y) - 32);
		auto landing = vec(map.bounds.position.x + 42,y);
		if (map.west) {
			// DefenderGround.muster, unlike place(), must not issue ids for
			// a formation that will not fit. Its preceding peers do obstruct it.
			formation::Landing q;
			q.courtyard = siege_shadow::rect(map.rear + map.half, map.north + map.half,
					map.x - map.rear - 2 * map.half, map.south - map.north - 2 * map.half);
			q.radius = def.radius;
			q.preferred = q.old_anchor = vec(q.courtyard.position.x + 90,y);
			BattleSquad shape;
			shape.anchor = q.preferred;
			shape.facing = vec(1,0);
			const auto files = size_t((def.size + def.ranks - 1) / def.ranks);
			for (size_t n = 0; n < size_t(def.size); ++n) q.original_slots.push_back(slot(shape,def,files,n));
			auto clear = [&](godot::Vector2 at) {
				if (!defense.clear(at,def.radius)) return false;
				for (const auto j : bodies.query(at, def.radius + max_body_radius)) {
					const auto &body = w.actors[j];
					if (!body.alive || body.z > 0) continue;
					const auto gap = def.radius + body.radius;
					if (at.distance_squared_to(body.position) < gap * gap) return false;
				}
				return true;
			};
			if (!formation::landing(q,map,clear,landing)) continue;
		}
		if (w.actors.size() + size_t(def.size) > MAX_ACTORS ||
				!enlist(type,landing,def.size) || !talk.enlist(w,type)) return false;
		auto &s = w.squads.back();
		s.spirit.initial = def.size;
		s.spirit.baseline = unit.morale;
		auto &march = orders.back().wave;
		march.royal = true;
		march.marker = vec(line,y);
		march.pace = aid.pace;
	}
	return true;
}
} // namespace blackday
