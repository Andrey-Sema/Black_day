#include "native_siege_session.h"
#include "battle_structures.hpp"
#include "battle_ring.hpp"

#include <array>
#include <cmath>
#include <limits>

namespace blackday {

// Request a squad and a primary section, not a list of solved positions. No chosen
// places or computed results cross the boundary: only the requested reservations.
bool NativeSiegeSession::Core::mount(const F &data) {
	if (data.size() < 4 || (data.size() - 4) % 2 || size_t((data.size() - 4) / 2) > w.squads.size()) return BD_NO;
	constexpr int slots = 8;
	if (!(data[0] >= 1 && data[0] <= slots) || data[0] != std::floor(data[0]) || data[1] != slots ||
			!(data[2] >= 0 && data[2] <= 10000) || !(data[3] > 0 && data[3] < 100)) return BD_NO;
	wall_reach = balanced ? data[2] : 0;
	wall_ratio = data[3];
	wall_places = int(data[0]);
	if (data.size() == 4) return true;
	if (!map.solids.empty()) return BD_NO;
	std::vector<Lane> reservations(w.sections.size());
	for (int64_t offset = 4; offset < data.size(); offset += 2) {
		const double id = data[offset], section = data[offset + 1];
		if (!(id >= 1 && id <= double(w.squads.size())) || std::floor(id) != id ||
				!(section >= 0 && section < double(w.sections.size())) || std::floor(section) != section) return BD_NO;
		if (!occupy(size_t(id)-1, size_t(section), reservations[size_t(section)])) return BD_NO;
	}
	return true;
}

bool NativeSiegeSession::Core::occupy(size_t index, size_t section, Lane &lane, bool retake) {
	constexpr int slots = 8;
	const auto places = wall_places;
	auto &sq = w.squads[index];
	if (sq.members.empty() || (sq.team != 0 && !defense.active && !expedition.imported) || sq.wall_section >= 0) return BD_NO;
	const auto &s = w.sections[size_t(section)];
	// An empty captured length of a ring wall is taken back by whoever is sent to it.
	if (s.hp <= 0 || (s.captured && sq.team == 0 && map.back.empty()) || s.built_over()) return BD_NO;
	auto &actor = w.actors[size_t(sq.members.front().id - 1)];
	if (w.definitions[size_t(actor.def_id)].tags & BattleEvents::CAVALRY) return BD_NO;
	auto &o = orders[index];
	const auto &d = roster[size_t(actor.def_id)];
	o.wall_spacing = std::min(d.spacing, actor.radius * wall_ratio);
	std::vector<godot::Vector2> seats;
	seats.reserve(sq.members.size());
	if (!map.back.empty()) {
		if (!reserve_modules(sq, actor, size_t(section), true, false, nullptr, retake || s.captured)) return BD_NO;
		o.wall_files = 4;
		auto ordered = sq.wall_modules;
		std::sort(ordered.begin(), ordered.end());
		for (size_t n = 0; n < ordered.size(); ++n) {
			const auto count = sq.members.size() / ordered.size() +
					(n < sq.members.size() % ordered.size() ? 1 : 0);
			const auto &piece = w.sections[size_t(ordered[n])];
			for (size_t k = 0; k < count; ++k) {
				seats.push_back(curtain::slot(map, piece, count == 2 && k == 1 ? 3 : int(k)));
			}
		}
	} else {

		const double height = double(s.band.y) - s.band.x;
		if (height <= 0) return BD_NO;
		const double width = height / places;
		// WallPlaces._pick_legacy: fewest reservations, then nearest, then earlier.
		int place = 0;
		double best = std::numeric_limits<double>::infinity();
		for (int p = 0; p < places; ++p) {
			const auto center = real_t(s.band.x + width * (p + 0.5));
			const auto distance = std::abs(double(center) - sq.anchor.y);
			if (lane.occupants[p] < lane.occupants[place] ||
					(lane.occupants[p] == lane.occupants[place] && distance < best)) {
				place = p;
				best = distance;
			}
		}
		o.wall_files = 1 + size_t(std::floor(std::max(0.0, width - 2 * actor.radius) /
				std::max(1.0, o.wall_spacing)));
		for (bool prefer : {true, false}) {
			for (int k = 0; k < slots && seats.size() < sq.members.size(); ++k) {
				if (lane.taken[k]) continue;
				const auto candidate = siege_shadow::vec(map.x + map.half * (0.5 - k / 4),
						s.band.x + height / 4 * (0.5 + k % 4));
				const bool preferred = int(std::floor((double(candidate.y) - s.band.x) / width)) == place;
				if (preferred != prefer) continue;
				seats.push_back(candidate);
				lane.taken[k] = true;
			}
		}
		o.wall_place = place;
		++lane.occupants[place];
		sq.facing = godot::Vector2(1, 0);
	}
	if (seats.size() != sq.members.size()) return BD_NO;
	godot::Vector2 middle;
	for (size_t n = 0; n < seats.size(); ++n) {
		const auto body = size_t(sq.members[n].id - 1);
		auto &unit = w.actors[body];
		if (!unit.alive) return BD_NO;
		bodies.move(unit.position, seats[n], body);
		unit.z = curtain::deck(map, s.key.id);
		unit.target_id = -1;
		unit.position = motion[body].previous = seats[n];
		middle += seats[n];
	}
	middle /= real_t(seats.size());
	anchors.move(sq.anchor, middle, index);
	sq.wall_section = s.key.id;
	sq.wall_since = w.tick;
	sq.anchor = sq.previous = middle;
	sq.think_now = true;
	++w.occupancy_revision;
	return true;
}

// The place a search has just found, by the rule it searched with (retake: the wall asked for
// was in enemy hands). Should it be gone all the same, the squad stays below; the player's
// battle does not end over it.
bool NativeSiegeSession::Core::take_post(size_t index, size_t section, bool retake) {
	Lane lane;
	if (occupy(index,section,lane,retake)) return true;
	if (w.squads[index].wall_section < 0) w.squads[index].wall_modules.clear();
	return defense.commanded;
}

// After a rout, walk to the inside face first. Rebuild the occupancy of the
// requested section from surviving soldiers, not its opening roster.
bool NativeSiegeSession::Core::return_to_post(size_t index) {
	auto &sq = w.squads[index];
	auto &o = orders[index];
	auto &m = sq.spirit;
	if (o.direct || o.marching || o.focus > 0) {
		m.returning = false;
		return true;
	}
	sq.think_now = false;
	sq.thought_pass = sq.thought_tick = w.tick;
	o.mode = 2;
	o.every_tick = false;
	const size_t id = size_t(m.post);
	if (id >= w.sections.size() || w.sections[id].hp <= 0 || sq.wall_section == m.post) {
		m.returning = false;
		return true;
	}
	const auto &section = w.sections[id];
	auto &actor = w.actors[size_t(sq.members.front().id-1)];
	constexpr double work_reach = 45;
	if (!map.back.empty()) {
		if (shared_shooter(sq,actor)) {
			const auto seats = shared_seats(index,m.post,false);
			if (!seats.empty()) {
				const auto point = curtain::inner_foot(map, w.sections[size_t(primary_module(seats,m.post))], actor.radius + 4.0);
				if (sq.anchor.distance_to(point) > work_reach) {
					move_anchor(index,point,work_reach*0.6);
					return true;
				}
			}
			m.returning = false;
			return seats.empty() || deploy_shared_wall(index,seats,m.post);
		}
		// WallPlaces.plan: the nearest free run along the post's own side,
		// rechecked on every step; the rear's inner face is the curtain line.
		const auto run = curtain::run(map,id);
		for (int64_t turn = 0; turn < int64_t(w.sections.size())*2; ++turn) {
			const auto candidate = int64_t(id)+(turn+1)/2*(turn%2 ? 1 : -1);
			if (candidate < 0 || size_t(candidate) >= w.sections.size() ||
					curtain::run(map,size_t(candidate)) != run || !reserve_modules(sq,actor,size_t(candidate),false,true,nullptr,section.captured)) continue;
			const auto point = curtain::inner_foot(map, w.sections[size_t(candidate)], actor.radius + 4.0);
			if (sq.anchor.distance_to(point) > work_reach) {
				move_anchor(index,point,work_reach*0.6);
				return true;
			}
			m.returning = false;
			return take_post(index,size_t(candidate),section.captured);
		}
		// "No free wall positions": the task ends and the squad holds.
		m.returning = false;
		return true;
	}
	if (section.captured || section.built_over()) return BD_NO;
	const auto point = section.center - curtain::outward(map,curtain::run(map,id)) * real_t(map.half + actor.radius + 4.0);
	if (sq.anchor.distance_to(point) > work_reach) {
		move_anchor(index,point,work_reach*0.6);
		return true;
	}
	Lane lane;
	if (map.back.empty()) {
		const double height = double(section.band.y)-section.band.x;
		for (size_t j = 0; j < w.squads.size(); ++j) {
			const auto &other = w.squads[j];
			if (other.members.empty() || other.wall_section != m.post) continue;
			++lane.occupants[orders[j].wall_place];
			for (const auto &key : other.members) {
				const auto at = w.actors[size_t(key.id-1)].position;
				for (int k = 0; k < 8; ++k) {
					if (at == siege_shadow::vec(map.x + map.half * (0.5-k/4),section.band.x + height/4*(0.5+k%4)))
						lane.taken[k] = true;
				}
			}
		}
	}
	m.returning = false;
	return occupy(index,id,lane);
}

bool NativeSiegeSession::Core::dismount(BattleSquad &sq, BattleSection &section, bool inside) {
	if ((sq.team == 1 && !expedition.enabled && !defense.active) || sq.members.empty() || sq.key.id < 1 ||
			size_t(sq.key.id) > w.squads.size() || sq.wall_section != section.key.id) return BD_NO;
	const auto index = size_t(sq.key.id - 1);
	const auto body = size_t(sq.members.front().id - 1);
	auto &actor = w.actors[body];
	const auto anchor = sq.anchor;
	const auto files = orders[index].files;
	const auto spacing = formation_spacing(index,roster[size_t(actor.def_id)]);
	const double padding = actor.radius + 18.0 + double((sq.members.size() - 1) / files) * spacing;
	std::vector<godot::Vector2> original;
	for (const auto &key : sq.members) original.push_back(w.actors[size_t(key.id - 1)].position);
	size_t relocated = 0;
	formation::Landing q;
	q.radius = actor.radius;
	q.courtyard = map.bounds;
	q.courtyard.size.x = real_t(map.x - map.half - map.bounds.position.x);
	q.preferred = section.center + siege_shadow::vec((sq.team == 0 || inside ? -1 : 1) * (map.half + padding), 0);
	if (!map.back.empty()) {
		q.courtyard = map.yard();
		q.inside = true;
		q.preferred = curtain::inner_foot(map, section, padding);
		// Climbers whose wall falls land where they came from, not within the castle.
		if (sq.team == 1 && !inside && !section.field) {
			const auto side = curtain::run(map, size_t(section.key.id));
			q.preferred = section.center + curtain::outward(map, side) * godot::real_t(map.half + padding);
		}
		if (section.field) {
			// Down from a field wall is the open ground that wall stands on, not the castle.
			const auto low = map.bounds.position, high = map.bounds.get_end();
			const auto foot = q.preferred;
			q.inside = !map.outside(foot) && foot.x < map.x;
			if (foot.x > map.x) q.courtyard = siege_shadow::rect(map.x + map.half, low.y, high.x - map.x - map.half, high.y - low.y);
			else if (foot.x < map.rear) q.courtyard = siege_shadow::rect(low.x, low.y, map.rear - map.half - low.x, high.y - low.y);
			else if (foot.y < map.north && !q.inside) q.courtyard = siege_shadow::rect(low.x, low.y, high.x - low.x, map.north - map.half - low.y);
			else if (foot.y > map.south && !q.inside) q.courtyard = siege_shadow::rect(low.x, map.south + map.half, high.x - low.x, high.y - map.south - map.half);
		}
	}
	auto clear = [&](godot::Vector2 point) {
		if (!defense.clear(point,actor.radius)) return false;
		// Breaches are rare. Avoid overwriting a borrowed grid-query result when
		// the collapse is itself triggered inside a target/impact iteration.
		for (const auto &other : w.actors) {
			if (!other.alive || other.squad_id == sq.key.id || other.z > 0) continue;
			const double gap = actor.radius + other.radius;
			if (other.position.distance_squared_to(point) < gap * gap) return false;
		}
		return true;
	};
	auto relocate = [&](BattleActor &moved) {
		if (relocated >= original.size() || moved.key != sq.members[relocated]) return false;
		const auto row = size_t(moved.key.id - 1);
		bodies.move(original[relocated], moved.position, row);
		if (relocated++ == 0) anchors.move(anchor, sq.anchor, index);
		motion[row].previous = moved.position;
		return true;
	};
	BattleEvents events(w);
	return BattleStructures(events).dismount(sq, section, map, q, int64_t(files),
			godot::Vector2(-sq.facing.y, sq.facing.x), spacing, clear, relocate, inside);
}

} // namespace blackday
