#include "battle_events.hpp"
#include "native_siege_session.h"
#include "battle_formation.hpp"
#include "battle_queue.hpp"
#include "battle_ring.hpp"

#include <limits>

namespace blackday {
using siege_shadow::vec;
using Vec = godot::Vector2;
using M = BattleMachine;

bool NativeSiegeSession::Core::configure_access(const F &data) {
	if (data.size() != 11) return false;
	for (int k = 0; k < 10; ++k) {
		if (!(data[k] > 0 && data[k] <= 10000)) return false;
		if ((k == 1 || k == 2 || k == 5 || k >= 7) && data[k] != std::floor(data[k])) return false;
	}
	if (data[5] > 128 || data[10] != 0) return false;
	ladder.reach = data[0];
	ladder.delay = int64_t(data[1]);
	ladder.exit = int64_t(data[2]);
	ladder.spacing = data[3];
	ladder.gap = data[4];
	ladder.limit = int(data[5]);
	ladder.wait = data[6];
	ladder.response = int64_t(data[7]);
	ladder.push_delay = int64_t(data[8]);
	ladder.cooldown = int64_t(data[9]);
	return true;
}

// StoryAssault.access_goal: any usable breach or open gate takes precedence.
// Initial expedition squads have no director-assigned assault lane.
const M *NativeSiegeSession::Core::entrance(size_t index, Vec point) const {
	const auto &s = w.squads[index];
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto wall = curtain::facing(map, s.anchor);
	if ((!defense.active && (!expedition.court.has_point(point) || expedition.court.has_point(s.anchor))) ||
			(w.definitions[size_t(a.def_id)].tags & (BattleEvents::CAVALRY | BattleEvents::FLYER))) return nullptr;
	const M *selected = nullptr;
	double best = std::numeric_limits<double>::infinity();
	for (const auto &part : curtain::row(map, wall)) {
		const auto opening = part.band(map.opening);
		if (!part.open || opening.y - opening.x <= 2 * a.radius) continue;
		// The player expedition prefers open ground. In defense, however,
		// SiegeBattle.entry_machine lets a nearer ladder win on path cost.
		if (!defense.active) return nullptr;
		const auto center = curtain::across(wall) ? vec(part.middle(),part.line) : vec(part.line,part.middle());
		best = std::min(best, double(s.anchor.distance_to(center)) + center.distance_to(point));
	}
	for (const auto &m : w.machines) {
		if (m.phase != M::ACCESS) continue;
		const auto &section = w.sections[size_t(m.target_section)];
		if (section.hp <= 0 || section.built_over()) continue;
		const auto run = curtain::run(map,size_t(m.target_section));
		// Without side columns every wall but the rear one is served from the front.
		if (map.sides ? run != wall : (run == curtain::WEST) != (wall == curtain::WEST)) continue;
		const double cost = double(s.anchor.distance_to(section.center)) + section.center.distance_to(point) +
				(m.target_section == orders[index].wave.lane ? 0.5 : 1.0) * ladder.spacing;
		if (cost < best) {
			best = cost;
			selected = &m;
		}
	}
	return selected;
}

bool NativeSiegeSession::Core::access_order(size_t index, Vec point) const {
	const auto &s = w.squads[index];
	if (s.team != 1 || s.routed) return false;
	if (s.wall_section >= 0) {
		const auto &part = w.sections[size_t(s.wall_section)];
		return (part.captured && w.tick + 1 >= s.wall_since + ladder.exit && expedition.court.has_point(point)) ||
				point.x > map.x + map.half;
	}
	return entrance(index, point) != nullptr;
}

// WallPlaces.pick: both teams count. Prefer fewer occupants, then closer y,
// then insertion order. Unlike a defender the climber holds no fixed seat.
void NativeSiegeSession::Core::board(size_t index, const BattleSection &section) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	const auto &first_body = w.actors[size_t(s.members.front().id - 1)];
	const auto &d = roster[size_t(first_body.def_id)];
	Lane lane;
	for (size_t j = 0; j < w.squads.size(); ++j) {
		const auto &other = w.squads[j];
		if (other.wall_section == section.key.id && !other.members.empty()) ++lane.occupants[size_t(orders[j].wall_place)];
	}
	const double length = double(section.band.y - section.band.x) / wall_places;
	const double width = std::max(0.0, map.half - first_body.radius);
	Vec anchor;
	double gap = std::numeric_limits<double>::infinity();
	int fewest = int(w.squads.size()) + 1;
	for (int place = 0; place < wall_places; ++place) {
		const auto site = vec(map.x, section.band.x + length * (place + 0.5));
		const double distance = std::abs(double(site.y) - s.anchor.y);
		const int taken = lane.occupants[size_t(place)];
		if (taken < fewest || (taken == fewest && distance < gap)) {
			o.wall_place = place;
			fewest = taken;
			gap = distance;
			anchor = site - vec(width, 0);
		}
	}
	o.wall_spacing = std::min(formation_spacing(index,d), first_body.radius * wall_ratio);
	o.wall_files = 1 + size_t(std::floor(std::max(0.0,length - 2 * first_body.radius) / std::max(1.0,o.wall_spacing)));
	o.marching = o.seeking = o.retreat = o.direct = o.every_tick = false;
	o.target = o.focus = -1;
	o.progress = {};
	anchors.move(s.anchor,anchor,index);
	s.anchor = s.previous = anchor;
	s.wall_section = section.key.id;
	s.wall_since = w.tick;
	s.facing = vec(-1,0);
	s.think_now = true;
	for (size_t n = 0; n < s.members.size(); ++n) {
		const auto row = size_t(s.members[n].id - 1);
		auto &a = w.actors[row];
		const auto point = formation::slot(anchor,s.facing,vec(0,-1),int64_t(std::min(o.files,o.wall_files)),o.wall_spacing,int64_t(n));
		const auto at = map.walk(section.center,point,a.radius);
		bodies.move(a.position,at,row);
		a.position = motion[row].previous = at;
		a.z = map.height;
		a.target_id = -1;
	}
	++w.occupancy_revision;
}

// Called on the deciding pass, in the same squad order as GarrisonWatch and
// SiegeOrders.prepare. The live machine and slot are rechecked each pass.
bool NativeSiegeSession::Core::step_access(size_t index) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	if (s.team == 0) {
		if (s.wall_section < 0 || o.patrol || o.direct || o.focus > 0 || o.task >= 0 ||
				s.engine_ready > w.tick || (w.tick+s.key.id) % ladder.response) return false;
		for (auto &m : w.machines) {
			const bool occupied = m.target_section == s.wall_section ||
					std::find(s.wall_modules.begin(),s.wall_modules.end(),m.target_section) != s.wall_modules.end();
			if (m.phase != M::ACCESS || !occupied ||
					w.tick < m.ready_at - m.period + ladder.push_delay) continue;
			m.hp = 0;
			m.phase = M::DESTROYED;
			s.engine_ready = w.tick + ladder.cooldown;
			break;
		}
		return false;
	}
	if (!defense.active && !o.direct && o.focus < 1) return false;
	if (s.wall_section >= 0) {
		auto &part = w.sections[size_t(s.wall_section)];
		const bool inside = defense.active || o.destination.x < map.x;
		if ((!inside || (part.captured && w.tick >= s.wall_since + ladder.exit)) &&
				!dismount(s,part,inside)) w.aborted = true;
		return w.aborted;
	}
	const Vec point = defense.active ? hold_point(s.anchor) : o.focus > 0 && first(o.focus) ? w.squads[size_t(o.focus-1)].anchor : o.destination;
	const auto *engine_at_wall = entrance(index,point);
	if (!engine_at_wall) {
		s.climb_machine = -1;
		return false;
	}
	const auto &section = w.sections[size_t(engine_at_wall->target_section)];
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto outward = curtain::outward(map, curtain::run(map,size_t(section.key.id)));
	const auto entry = section.center + outward * real_t(map.half + a.radius + 4);
	const bool nearby = std::abs(section.horizontal ? double(s.anchor.y) - section.center.y : double(s.anchor.x) - section.center.x) < 320;
	if (nearby && !map.back.empty()) {
		BattleSquad prospect;
		prospect.team = s.team;
		prospect.members = s.members;
		if (!reserve_modules(prospect,w.actors[size_t(s.members.front().id-1)],size_t(section.key.id))) {
			// SquadAI.think: a squad the wall has no room for decides at its usual pace again.
			s.climb_machine = -1;
			o.every_tick = false;
			return false;
		}
	}
	bool busy = false;
	if (nearby) for (const auto &other : w.squads) {
		if (other.team != s.team || other.key == s.key || other.members.empty() || other.routed ||
				other.wall_section >= 0 || other.climb_machine != engine_at_wall->key.id) continue;
		const auto &b = w.actors[size_t(other.members.front().id - 1)];
		if (formation::occupied(other.anchor,entry,outward,b.radius-a.radius,ladder.reach)) {
			busy = true;
			break;
		}
	}
	const bool same = s.climb_machine == engine_at_wall->key.id;
	int64_t when = 0;
	const auto action = formation::climb(s.anchor,entry,ladder.reach,nearby,busy,same,s.climb_at,w.tick,ladder.delay,when);
	s.climb_machine = -1;
	if (action == formation::SKIP) return false;
	if (action == formation::MOUNT) {
		if (map.back.empty()) board(index,section);
		else {
			Lane lane;
			if (!occupy(index,size_t(section.key.id),lane)) w.aborted = true;
			else if (expedition.imported || defense.active) {
				// WallGarrison.mount finishes the entry order immediately,
				// before the remainder of this squad's normal thought pass.
				o.marching = o.seeking = o.retreat = o.direct = o.every_tick = false;
				o.target = o.focus = -1;
				o.turn = {};
				s.facing = -outward;
			}
		}
		return false;
	}
	s.think_now = false;
	s.thought_pass = s.thought_tick = w.tick;
	o.every_tick = true;
	if (action == formation::APPROACH) {
		move_anchor(index,entry,12.0);
	} else if (action == formation::QUEUE) {
		const auto spot = formation::line_up(*this,index,entry,section.horizontal ? outward.y : outward.x,false,section.horizontal);
		if (s.anchor.distance_to(spot) > ladder.wait) move_anchor(index,spot,ladder.wait*0.5);
		else {
			o.mode = 2;
			s.facing = -outward;
		}
	} else {
		s.climb_machine = engine_at_wall->key.id;
		s.climb_at = when;
		o.mode = 2;
	}
	return true;
}

} // namespace blackday
