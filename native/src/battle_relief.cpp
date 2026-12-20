#include "native_siege_session.h"
#include "battle_ring.hpp"
#include "battle_formation.hpp"
#include "battle_events.hpp"

#include <cmath>

namespace blackday {
using siege_shadow::vec;

// The opening has paid for these defenders before tick 0. Only definition
// indices and the original requests cross the boundary, never the results of
// a wall reservation or landing query. Packet finiteness is checked by import.
bool NativeSiegeSession::Core::read_relief(const F &data, int64_t &at) {
	if (at + 2 > data.size()) return false;
	const auto due = data[at++], count = data[at++];
	if (due != std::floor(due) || count != std::floor(count) || count < 0 || count > 3 ||
			at + 5 * int64_t(count) > data.size()) return false;
	if (due == 0) return count == 0;
	if (due < 400 || due > 1800 || map.back.empty() || map.west) return false;
	relief_deadline = int64_t(due);
	size_t total = w.actors.size();
	for (int i = 0; i < int(count); ++i) {
		const double type = data[at++], lane = data[at++];
		const auto at_point = vec(data[at], data[at + 1]);
		at += 2;
		const double baseline = data[at++];
		if (type < 0 || type != std::floor(type) || type >= double(roster.size()) ||
				lane < 0 || lane != std::floor(lane) || lane >= double(w.sections.size()) ||
				!w.sections[size_t(lane)].front || !map.bounds.has_point(at_point) ||
				baseline != std::floor(baseline) || baseline < 0 || baseline > 1000) return false;
		const auto &d = roster[size_t(type)];
		if (d.team != 0 || !(w.definitions[size_t(type)].tags & (BattleEvents::INFANTRY | BattleEvents::CAVALRY))) return false;
		total += size_t(d.size);
		if (total > MAX_ACTORS) return false;
		relief.push_back({size_t(type),size_t(lane),at_point,int64_t(baseline)});
	}
	return true;
}

bool NativeSiegeSession::Core::deploy_relief(const Relief &task) {
	const auto &def = roster[task.type];
	if (!enlist(task.type, task.preferred, def.size)) return false;
	if (!talk.enlist(w, task.type)) return false;
	const size_t i = w.squads.size() - 1;
	auto &sq = w.squads[i];
	sq.spirit.initial = def.size;
	sq.spirit.baseline = task.baseline;
	if (w.definitions[task.type].tags & BattleEvents::RANGED) {
		// WallPlaces.plan_modules probes requested,+1,-1,+2,-2 in the
		// same run. Each candidate checks the full span, not just the anchor.
		if (w.sections[task.lane].captured) return false;
		Lane lane;
		for (int64_t n = 0; n < 2 * int64_t(w.sections.size()); ++n) {
			const int64_t id = int64_t(task.lane) + (n + 1) / 2 * (n % 2 ? 1 : -1);
			if (id < 0 || size_t(id) >= w.sections.size() || !w.sections[size_t(id)].front) continue;
			if (occupy(i, size_t(id), lane)) return true;
		}
	}
	formation::Landing q;
	q.radius = def.radius;
	q.preferred = q.old_anchor = task.preferred;
	q.courtyard = siege_shadow::rect(map.rear + map.half, map.north + map.half,
			map.x - map.rear - 2 * map.half, map.south - map.north - 2 * map.half);
	for (size_t n = 0; n < sq.members.size(); ++n) q.original_slots.push_back(slot(sq,def,orders[i].files,n));
	auto clear = [&](godot::Vector2 at) {
		for (const auto j : bodies.query(at, def.radius + max_body_radius)) {
			const auto &body = w.actors[j];
			if (!body.alive || body.z > 0 || body.squad_id == sq.key.id) continue;
			const auto gap = def.radius + body.radius;
			if (at.distance_squared_to(body.position) < gap * gap) return false;
		}
		return true;
	};
	godot::Vector2 landing;
	// DefenderGround.place leaves the original spawn in place on a full court.
	if (!formation::landing(q,map,clear,landing)) return true;
	anchors.move(sq.anchor,landing,i);
	sq.previous = sq.anchor = landing;
	for (size_t n = 0; n < sq.members.size(); ++n) {
		const auto j = size_t(sq.members[n].id - 1);
		auto &actor = w.actors[j];
		const auto to = slot(sq,def,orders[i].files,n);
		bodies.move(actor.position,to,j);
		actor.position = motion[j].previous = to;
	}
	return true;
}
} // namespace blackday
