#include "native_siege_session.h"
#include "battle_ring.hpp"
#include "battle_breach_exit.hpp"
#include "battle_tactics.hpp"
#include "battle_formation.hpp"
#include "steady_angle.hpp"

namespace blackday {
using siege_shadow::vec;
using siege_shadow::dist;
using siege_shadow::clip;

// Keep this contract check outside the commit point. Never turn an unsupported
// autonomous route (e.g. embarkation or sortie combat) into a plain Move.
bool NativeSiegeSession::Core::clear_lane(int64_t id) {
	const auto *a = first(id);
	if (!a || a->team != 1 || map.west || airborne(*a)) return BD_NO;
	const auto &s = w.squads[size_t(id - 1)];
	const auto &g = map.front[size_t(gate)];
	if (s.anchor.y != g.middle() || s.anchor.x <= map.x || s.wall_section >= 0 ||
			!g.admits(map.opening, s.anchor.y, a->radius) ||
			std::abs(double(keep.y) - g.middle()) > radius) return BD_NO;
	for (const auto &m : w.machines) {
		if (m.action == BattleMachine::ACCESS_WORK && m.phase < BattleMachine::SPENT) return BD_NO;
	}
	for (const auto &group : w.squads) {
		if (group.members.empty()) continue;
		if (orders[size_t(group.key.id - 1)].focus > 0 || orders[size_t(group.key.id - 1)].seeking || orders[size_t(group.key.id - 1)].marching) return BD_NO;
		if (group.key.id == id) {
			for (const auto &key : s.members) {
				if (w.actors[size_t(key.id - 1)].engaged_ticks) return BD_NO;
			}
		} else if (std::abs(double(group.anchor.y) - s.anchor.y) <= 220.0) {
			return BD_NO;
		}
	}
	return true;
}

// A single squad may move or be redirected anywhere in an unobstructed
// field corridor. Reject formations that require fitting to the field edge,
// allied walkaround, re-routing across a curtain or melee retaliation.
bool NativeSiegeSession::Core::direct_route(int64_t id, godot::Vector2 point, int64_t op) {
	const auto *a = first(id);
	if (!a || a->campaign_officer || map.west || !map.bounds.has_point(point)) return BD_NO;
	const auto &s = w.squads[size_t(id - 1)];
	const auto &d = roster[size_t(a->def_id)];
	const size_t files = orders[size_t(id - 1)].files;
	const double half_width = a->radius + double(files - 1) * 0.5 * d.spacing;
	const double depth = a->radius + double((s.members.size() - 1) / files) * d.spacing;
	const double clearance = std::sqrt(half_width * half_width + depth * depth) + 2;
	if (s.anchor.distance_squared_to(point) <= 1.0 ||
			!map.bounds.grow(real_t(-clearance)).has_point(point) ||
			!map.bounds.grow(real_t(-clearance)).has_point(s.anchor)) return BD_NO;
	if (expedition.enabled && op != RETREAT && access_order(size_t(id-1), point)) return true;
	if (s.wall_section >= 0) return BD_NO;
	if (front_abilities.tunnel_ticks && (w.definitions[size_t(a->def_id)].tags & BattleEvents::BURROWER)) {
		if (op != MOVE || water.active() || s.anchor.x <= map.x + map.half + clearance ||
				point.x >= map.x - map.half - clearance) return BD_NO;
		const auto entry = w.sections.front().center + siege_shadow::vec(map.half + a->radius + 10, 0);
		if (!map.bounds.grow(real_t(-clearance)).has_point(entry)) return BD_NO;
		for (const auto &key : s.members) if (w.actors[size_t(key.id - 1)].engaged_ticks) return BD_NO;
		auto crosses = [&](godot::Vector2 start, godot::Vector2 finish, godot::Vector2 other) {
			const auto axis = finish - start;
			const auto t = clip((other - start).dot(axis) / std::max(1.0, double(axis.length_squared())), 0, 1);
			return other.distance_to(start + axis * real_t(t)) <= 220.0 + clearance;
		};
		for (size_t j = 0; j < w.squads.size(); ++j) {
			const auto &b = w.squads[j];
			if (b.key == s.key || b.members.empty()) continue;
			if (orders[j].marching || orders[j].seeking || orders[j].focus > 0 ||
					crosses(s.anchor,entry,b.anchor) || crosses(entry,point,b.anchor)) return BD_NO;
		}
		return true;
	}
	if (op != RETREAT && rider_order(size_t(id-1),point)) return true;
	const double wall = map.half + clearance;
	if (s.anchor.x < map.x - wall && point.x < map.x - wall) {
		if (a->team != 0 || op == ATTACK_MOVE) return BD_NO;
	} else if (s.anchor.x <= map.x + wall || point.x <= map.x + wall) {
		// Active assault: unlike a free walk the squad may fight then resume.
		// Keep the first through route on the east gate's centreline.
		const auto &g = map.front[size_t(gate)];
		if (op != ATTACK_MOVE || a->team != 1 || water.active() ||
				s.anchor.x <= map.x + wall || s.anchor.y != g.middle() ||
				point.x != keep.x || point.y != s.anchor.y) return BD_NO;
	}
	if (op == ATTACK_MOVE && (!w.machines.empty() || airborne(*a))) return BD_NO;
	if (op == MOVE) for (const auto &key : s.members) if (w.actors[size_t(key.id - 1)].engaged_ticks) return BD_NO;
	const auto axis = point - s.anchor;
	for (const auto &other : w.squads) {
		if (other.members.empty() || other.key.id == id) continue;
		if (op != MOVE && other.team != a->team && other.wall_section < 0 &&
				(other.anchor.x > map.x + wall || (op == ATTACK_MOVE && point.x == keep.x))) continue;
		if (orders[size_t(other.key.id - 1)].seeking || orders[size_t(other.key.id - 1)].focus > 0 || orders[size_t(other.key.id - 1)].marching) return BD_NO;
		const auto t = clip((other.anchor - s.anchor).dot(axis) / double(axis.length_squared()), 0, 1);
		if (other.anchor.distance_to(s.anchor + axis * real_t(t)) <= 220.0 + clearance) return BD_NO;
	}
	return true;
}

// SiegeThreats.storm_keep is a decision-time override, not completion of
// AttackMove. Keep the current order while approaching the inner perimeter.
bool NativeSiegeSession::Core::storm_keep(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	o.every_tick = false;
	if (s.team != 1 || s.anchor.x >= map.x) return BD_NO;
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto tags = w.definitions[size_t(a.def_id)].tags;
	const bool assault = defense.active && defense.tactics_level && o.wave.lane >= 0 &&
			!(tags & (BattleEvents::RANGED | BattleEvents::MAGE)) && s.spirit.role == BattleSpirit::ORDINARY;
	for (size_t other : anchors.query(s.anchor, 220, 0)) {
		const auto &b = w.squads[other];
		if (b.team == s.team || b.routed || b.wall_section >= 0 || b.members.empty()) continue;
		const auto delta = b.anchor - s.anchor;
		const auto squared = delta.length_squared();
		if (squared >= 220 * 220) continue;
		if (!assault || !tactics::bypass(keep - s.anchor, delta, squared))
			return BD_NO;
	}
	const double dy = clip(double(s.anchor.y) - keep.y, -radius, radius);
	const bool west = defense.active && o.wave.lane >= 0 &&
			curtain::run(map,size_t(o.wave.lane)) == curtain::WEST;
	const auto reach = radius + a.radius + 4.0;
	const auto wall = defense.active ? curtain::lane_run(map,o.wave.lane) : curtain::EAST;
	const bool aside = curtain::across(wall);
	const auto point = keep + (aside ? curtain::outward(map,wall) * real_t(reach) :
			west ? vec(-reach,dy).normalized() * real_t(reach) : vec(reach,dy));
	const auto tolerance = west || aside ? 10.0 : 40.0;
	s.think_now = false;
	s.thought_pass = s.thought_tick = w.tick;
	o.every_tick = true;
	if (dist(s.anchor, point) <= tolerance) {
		o.mode = 2;
		s.facing = aside ? -curtain::outward(map,wall) : vec(west ? 1 : -1,0);
	} else {
		// SiegeThreats.storm_keep takes over travel but preserves a
		// defending mission's existing stance while the formation wheels.
		if (!defense.active) o.mode = 0;
		move_anchor(i, point, tolerance * 0.5);
	}
	return true;
}

// Match SquadCadence.update, including the continuation of a partial turn
// after the move has finished and the final snap to the order's facing.
void NativeSiegeSession::Core::turn(size_t i, godot::Vector2 previous) {
	auto &s = w.squads[i];
	auto &wanted = orders[i].turn;
	if (s.facing != previous) wanted = s.facing;
	if (wanted == godot::Vector2()) return;
	const double angle = steady::angle_to(previous, wanted);
	constexpr double limit = 3.14159265358979323846 / 20.0;
	s.facing = std::abs(angle) <= limit ? wanted :
			steady::rotated(previous, float(angle < 0 ? -limit : limit)).normalized();
	if (s.facing.is_equal_approx(wanted)) {
		s.facing = wanted;
		wanted = {};
	}
}

void NativeSiegeSession::Core::march(size_t i, bool decide) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const int64_t elapsed = s.thought_pass < 0 ? 1 : w.tick - s.thought_pass;
	if (decide) {
		s.think_now = false;
		s.thought_pass = s.thought_tick = w.tick;
		o.every_tick = !o.direct && s.anchor.x < map.x;
	}
	if (o.direct) {
		// Preserve the attack-move while the captain waits on the inside
		// face. A plain Move keeps its normal travel/stall semantics.
		if (defense.commanded && s.team==0 && o.seeking && (decide || o.mode==2) &&
				o.destination.x >= map.x && s.anchor.x < map.x &&
				s.anchor.x >= map.x-map.half-a.radius-2 &&
				std::none_of(map.front.begin(),map.front.end(),[&](const auto &post) {
					const auto band = post.band(map.opening);
					return post.open && band.y-band.x > 2*a.radius;
				})) {
			o.mode = 2;
			o.progress.ticks = 0;
			return;
		}
		if (awaits_gate(i)) {
			o.mode = 2;
			o.progress.ticks = 0;
			return;
		}
		o.mode = o.retreat ? 4 : 0;
		if (move_anchor(i, o.destination, 0.0)) {
			s.think_now = true;
			if (decide) {
				o.mode = 2;
				o.marching = o.direct = o.seeking = o.retreat = false;
				o.hold_point = true;
				s.facing = o.facing;
			}
		} else if (decide) {
			bool engaged = false;
			for (const auto &key : s.members) engaged |= w.actors[size_t(key.id - 1)].engaged_ticks > 0;
			// Out of the castle squads queue at the gate: an order given up there leaves a cork
			// in the gateway, so the garrison keeps trying for a good while.
			constexpr int64_t PATIENCE = 135, QUEUE = 1200; // 80 before the slow march of 0.41.0
			const bool queues = defense.commanded && map.sides && s.team == 0;
			if (o.progress.stalled(s.anchor, s.previous, o.destination, elapsed, engaged, queues ? QUEUE : PATIENCE)) {
				o.next.clear();
				o.hold_point = true;
				s.think_now = true;
				o.mode = 2;
				o.marching = o.direct = o.seeking = o.retreat = false;
			}
		}
		return;
	}
	const double x = o.every_tick ? double(keep.x) + radius + a.radius + 4.0 : double(keep.x);
	const auto point = vec(x, s.anchor.y);
	if (o.every_tick && dist(s.anchor, point) <= 40.0) {
		o.mode = 2;
		return;
	}
	o.mode = 0;
	move_anchor(i, point, o.every_tick ? 20.0 : 0.0);
}

bool NativeSiegeSession::Core::move_anchor(size_t i, godot::Vector2 point, double stop, double pace, bool face) {
	auto &s = w.squads[i];
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto &d = roster[size_t(a.def_id)];
	// Occupied ring modules pin each body and the anchor even during
	// an active fight; the formation can still turn towards its opponent.
	if (s.wall_section >= 0 && !s.wall_modules.empty()) return s.anchor.is_equal_approx(point);
	// Burrowing bypasses the rampart, not a river bank or the ford.
	const bool checks_water = !airborne(a) && s.wall_section < 0;
	const bool bypass_wall = airborne(a) || orders[i].tunnel_open;
	if (checks_water && orders[i].direct && water.active()) point = water.dry(point, a.radius);
	// Only an order takes the garrison round the castle; on its own a squad stays where it is.
	const auto &order = orders[i];
	const bool east = s.anchor.x >= map.x || point.x >= map.x;
	const bool sally = map.sides && s.team == 0 && !bypass_wall && s.wall_section < 0 &&
			(order.direct || (!east && (order.focus > 0 || order.defender_engine > 0)));
	auto via = bypass_wall ? point : map.goal(s.anchor, sally ? sally_way(s.anchor,point,a.radius) : point, a.radius);
	if (defense.active && !bypass_wall && s.team == 1) {
		const bool west = s.anchor.x < map.rear && point.x >= map.rear;
		const auto wall = curtain::facing(map,s.anchor);
		const bool aside = curtain::across(wall) && curtain::facing(map,point) == curtain::EAST && point.x < map.x;
		if (west || aside || (s.anchor.x >= map.x && point.x < map.x)) {
			if (const auto *m = entrance(i,point)) {
				via = w.sections[size_t(m->target_section)].center + (aside ? curtain::outward(map,wall)*real_t(map.half+a.radius+4) :
						vec((west ? -1 : 1)*(map.half+a.radius+4),0));
			}
		}
	}
	// A completed ladder can redirect a distant column before any of its
	// squads reserve a climbing slot. Breaches still compete on path length.
	if (expedition.enabled && !bypass_wall && s.team == 1 && s.anchor.x >= map.x && point.x < map.x &&
			!(w.definitions[size_t(a.def_id)].tags & BattleEvents::CAVALRY)) {
		double best = siege_shadow::inf;
		for (const auto &part : map.front) {
			const auto band = part.band(map.opening);
			if (!part.open || double(band.y)-band.x <= a.radius * 2) continue;
			const auto center = vec(part.line,part.middle());
			best = std::min(best,dist(s.anchor,center)+dist(center,point));
		}
		for (const auto &m : w.machines) {
			if (m.phase != BattleMachine::ACCESS) continue;
			const auto &part = w.sections[size_t(m.target_section)];
			if (part.hp <= 0 || !part.front) continue;
			const auto cost = dist(s.anchor,part.center)+dist(part.center,point)+ladder.spacing;
			if (cost < best) {
				best = cost;
				via = part.center + vec(map.half + a.radius + 4,0);
			}
		}
	}
	if (!bypass_wall) {
		const auto straight = via;
		const auto inside = [&](auto at) { return at.x >= map.rear && at.x < map.x && !map.outside(at); };
		const bool finish_field_corner = defense.commanded && map.sides && !map.field.empty() && s.team == 0 &&
				order.direct && s.wall_section < 0 && inside(s.anchor) && inside(point);
		via = s.team == 1 && (expedition.imported || defense.active) ? map.route(s.anchor,via,a.radius,danger,true) :
				map.detour(s.anchor, via, a.radius, finish_field_corner);
		// The straight way through a breach can meet a work far out in the field whose corners
		// nobody reaches from the yard. "No way round" is no reason to stand: go up to it first.
		if (sally && via.is_equal_approx(s.anchor)) via = straight;
	}
	if (orders[i].direct && !bypass_wall && ((defense.active && s.team == 0) ||
			(expedition.imported && s.team == 1 && point == orders[i].destination))) {
		if (siege_shadow::side(s.anchor.x,map.x) != siege_shadow::side(point.x,map.x)) orders[i].detour = 0;
		else via = around(i,point,via);
	}
	if (sally && defense.commanded && order.direct && s.members.size() == 1 && !s.routed &&
			!a.withdrawing && !a.engaged_ticks && !water.active())
		via = around_breach_turret(map,s.anchor,via,a.radius);
	if (checks_water && water.active()) via = water.goal(s.anchor, via.clamp(w.combat.field_min, w.combat.field_max), a.radius);
	orders[i].progress.waypoint = via;
	const bool routed = !via.is_equal_approx(point);
	if (routed) stop = 0;
	const auto delta = via - s.anchor;
	const double distance = delta.length();
	if (distance <= stop) return !routed;
	const auto files = orders[i].files;
	double total = 0;
	size_t active = 0;
	bool engaged = false;
	for (size_t n = 0; n < s.members.size(); ++n) {
		const auto &body = w.actors[size_t(s.members[n].id - 1)];
		// SimSquad caches the lateral axis until the post-decision turn, even
		// when _fight has already changed the requested forward direction.
		const auto cached = formation::slot(s.anchor, s.facing, orders[i].slot_right,
				int64_t(files), formation_spacing(i,d), int64_t(n));
		if (!body.withdrawing) {
			++active;
			total += body.position.distance_to(cached);
		}
		engaged |= body.engaged_ticks > 0;
	}
	const double scatter = total / double(std::max<size_t>(active, 1));
	const bool transit = scatter >= 15.0 && ((checks_water && water.blocked(s.anchor, point, a.radius)) ||
			(!bypass_wall && formation::narrow_gate(map, s.anchor, via,
			a.radius, double(files) * formation_spacing(i,d), [&](bool side, double line_at, bool across) {
				for (const auto &key : s.members) {
					// SquadRouting._through_gate ignores a withdrawing
					// straggler when deciding if a file still spans the gate.
					const auto &member = w.actors[size_t(key.id - 1)];
					if (!member.withdrawing && ((across ? member.position.y : member.position.x) < line_at) != side) return true;
				}
				return false;
			})));
	const bool wild = w.combat.morale && (airborne(a) || (w.definitions[size_t(a.def_id)].tags & BattleEvents::WILD));
	if (wild || scatter < 70.0 || transit) s.straggler_wait = 0;
	else if (s.straggler_wait < 60) {
		++s.straggler_wait;
		return false;
	}
	double factor = pace;
	if (wild) factor *= morale.wild_pace;
	else if (!transit) factor *= 1.0 - 0.5 * clip((scatter - 15.0) / 15.0, 0.0, 1.0);
	if (engaged) factor *= 0.4;
	if (!airborne(a)) factor *= water.speed(s.anchor);
	const double travel = std::min(d.speed * (formation_speed(i,d) * orders[i].wave.pace) * factor / 20.0, distance - stop);
	const auto request = (s.anchor + delta / real_t(distance) * real_t(travel)).clamp(
			map.bounds.position, map.bounds.get_end());
	const auto moved = bypass_wall ? request : map.slide(s.anchor, map.step(s.anchor, request, a.radius), a.radius);
	s.anchor = checks_water ? water.step(s.anchor,moved,a.radius) : moved;
	if (face && distance > 1.0) s.facing = delta / real_t(distance);
	anchors.move(s.previous, s.anchor, i);
	return !routed && travel >= distance - stop && s.anchor.is_equal_approx(request);
}

} // namespace blackday
