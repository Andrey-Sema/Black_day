#include "battle_tactics.hpp"
#include "native_siege_session.h"
#include "battle_fire.hpp"
#include "battle_ring.hpp"
#include "battle_breach_exit.hpp"

namespace blackday {
namespace {
using siege_shadow::vec;
using siege_shadow::dist;
using Vec = godot::Vector2;

bool due(int64_t tick, int64_t id, int64_t period) {
	return (tick + id) % period == 0;
}

double gap(const BattleActor &a, const BattleActor &b) {
	return dist(a.position, b.position) - a.radius - b.radius;
}

// Keep a formation slot on the same side field as its anchor when a
// neighbouring wall swells outward across it. In White Mill a rank beside
// the gate can otherwise put its leftmost slots deep inside the masonry.
// Only project slots that are already beyond the anchor's local wall;
// the normal tail of a squad still crossing the gate is unchanged.
Vec follower_side_slot(const siege_shadow::Map &map, Vec anchor, Vec slot, double radius) {
	if (map.top.empty() || map.bottom.empty() || slot.x < map.rear || slot.x >= map.x) return slot;
	const int field = map.beside(anchor);
	if (!field) return slot;
	const bool upper = field < 0;
	const double pad = map.half + radius + 4;
	const auto &own_piece = map.side_at(anchor.x,upper);
	if ((slot.y - own_piece.line)*field < pad) return slot;
	double required = slot.y;
	for (double at_x : {double(slot.x)-radius,double(slot.x),double(slot.x)+radius}) {
		const double edge = map.side_at(at_x,upper).line + field*pad;
		required = upper ? std::min(required,edge) : std::max(required,edge);
	}
	const auto projected = vec(slot.x,required);
	return map.beside(projected) == field && map.bounds.grow(real_t(-radius-2)).has_point(projected) &&
			map.available(projected,radius) ? projected : slot;
}

// A body following its squad through a side gate can be on the wrong
// side of a swollen neighbour. The generic corner chooser may change its
// answer on every step across a visibility boundary, sending the body
// back to precisely the same place two ticks later. Align it tangentially
// with the actual gate before approaching the aperture along its normal.
// All three legs must already clear the existing geometry; no body is
// moved through a wall or granted a new path by ignoring a collision.
std::optional<Vec> follower_side_alignment(const siege_shadow::Map &map, Vec from, Vec slot, double radius) {
	if (map.top.empty() || map.bottom.empty()) return std::nullopt;
	const auto inside = [&](Vec at) { return at.x >= map.rear && at.x < map.x && !map.outside(at); };
	const bool entering = inside(slot), leaving = inside(from);
	const auto clear = [&](Vec start, Vec finish) {
		return map.available(finish,radius) && map.step(start,finish,radius).is_equal_approx(finish) &&
				map.detour(start,finish,radius).is_equal_approx(finish);
	};
	// Two full-width bodies can fit in a gate's actual aperture but
	// jam if both are repeatedly told to converge on its exact center.
	// A body already aligned within the legal radius-shrunk band keeps
	// its own lateral coordinate until it has cleared the throat.
	if (from.x >= map.rear && from.x < map.x) for (int side : {-1,1}) {
		const auto &door = map.side_at(from.x,side < 0);
		if (!door.open || !door.admits(map.opening,from.x,radius)) continue;
		const double inner_offset = -(map.half + door.deep + radius + 4);
		const double outer_offset = map.half + radius + 4;
		const double offset = (from.y-door.line)*side;
		const double target_offset = (slot.y-door.line)*side;
		if (offset < inner_offset-radius || offset > outer_offset+radius) continue;
		if (entering && (target_offset >= inner_offset || offset <= inner_offset+1)) continue;
		if (!entering && ((map.beside(slot) == side && target_offset <= outer_offset) ||
				offset >= outer_offset-1)) continue;
		const double finish = entering ? inner_offset : outer_offset;
		const auto lane = vec(from.x,door.line+side*finish);
		if (dist(from,lane) > 1 && clear(from,lane)) return lane;
	}
	if (entering == leaving) return std::nullopt;
	const int field = map.beside(entering ? from : slot);
	if (!field) return std::nullopt;
	// Most members already have a direct way to their slot; retain it.
	if (map.first_contact(from,slot,radius) >= 1 && clear(from,slot)) return std::nullopt;
	double best_cost = siege_shadow::inf;
	std::optional<Vec> best;
	for (const auto &door : field < 0 ? map.top : map.bottom) {
		if (!door.open || door.gap(map.opening) <= radius) continue;
		const auto inner = vec(door.middle(),door.line - field*(map.half + door.deep + radius + 4));
		const auto outer = vec(door.middle(),door.line + field*(map.half + radius + 4));
		const auto entry = entering ? outer : inner;
		const auto exit = entering ? inner : outer;
		if (!clear(entry,exit)) continue;
		// A body exactly on an expanded jamb's face may appear to have a
		// clear chord to the gate's inside waypoint, while the first step
		// digs into the jamb. Align on this side instead of retrying that chord.
		if (clear(from,entry)) {
			const auto approach = entry - from;
			if (approach.length_squared() <= 1 || map.first_contact(from,from+approach.normalized(),radius) >= 1)
				return std::nullopt;
		}
		auto aligned = vec(door.middle(),from.y);
		auto waypoint = aligned;
		double approach_cost = dist(from,aligned);
		if (approach_cost <= 1 || !clear(from,aligned) || !clear(aligned,entry)) {
			// A member can be pressed against the outer face of an
			// adjacent module. A tangent at its present height is then
			// obstructed. Back away on the SAME side to a line clear
			// of the actual intervening wall depths, then align.
			const int normal = entering ? field : -field;
			const double left = std::min(double(from.x),door.middle())-radius;
			const double right = std::max(double(from.x),door.middle())+radius;
			double safe_y = from.y;
			for (const auto &part : field < 0 ? map.top : map.bottom) {
				if (part.hi < left || part.lo > right) continue;
				const double edge = part.line + normal*(map.half + (entering ? 0 : part.deep) + radius + 8);
				safe_y = normal < 0 ? std::min(safe_y,edge) : std::max(safe_y,edge);
			}
			const auto retreat = vec(from.x,safe_y);
			aligned = vec(door.middle(),safe_y);
			if (dist(from,retreat) <= 1 || !clear(from,retreat) || !clear(retreat,aligned) ||
					!clear(aligned,entry)) continue;
			waypoint = retreat;
			approach_cost = dist(from,retreat) + dist(retreat,aligned);
		}
		const auto cost = approach_cost + dist(aligned,entry) + dist(exit,slot);
		if (cost < best_cost) {
			best_cost = cost;
			best = waypoint;
		}
	}
	return best;
}

} // namespace

BattleActor *NativeSiegeSession::Core::alive(int64_t id) {
	if (id <= 0 || size_t(id) > w.actors.size()) return nullptr;
	auto &a = w.actors[size_t(id - 1)];
	return a.alive ? &a : nullptr;
}

bool NativeSiegeSession::Core::follow(size_t i, Vec point) {
	auto &a = w.actors[i];
	auto &m = motion[i];
	const auto &s = w.squads[size_t(a.squad_id - 1)];
	const auto &d = roster[size_t(a.def_id)];
	const auto &o = orders[size_t(a.squad_id-1)];
	const bool side_follower = defense.commanded && map.sides && a.team == 0 && a.z <= 0 && !airborne(a) && !o.tunnel_open &&
			!water.active() && s.wall_section < 0 && !s.routed && !a.withdrawing && !s.spirit.returning &&
			o.mount < 0 && o.task <= 0 && o.defender_engine < 0 && o.tar_job < 0 && o.repair_job < 0;
	if (side_follower) point = follower_side_slot(map,s.anchor,point,a.radius);
	const double distance = dist(a.position, point);
	if (s.anchor == s.previous && (distance <= a.radius * 0.35 ||
			(distance <= a.radius * 1.2 && (a.still_ticks >= 2 || m.shoved.dot(point - a.position) < 0)))) return true;
	const double catchup = 1 + 0.25 * std::min(1.0, distance / (a.radius * 3));
	const auto pace = (formation_speed(size_t(a.squad_id-1),d)*o.wave.pace)*catchup;
	if (side_follower) {
		if (const auto aligned = follower_side_alignment(map,a.position,point,a.radius)) {
			walk_body(i,*aligned,0,pace);
			return false; // way station reached is not the final place in rank
		}
	}
	return walk_body(i, point, 0, pace);
}

bool NativeSiegeSession::Core::walk_body(size_t i, Vec point, double stop, double pace) {
	auto &a = w.actors[i];
	const auto &s = w.squads[size_t(a.squad_id - 1)];
	const auto &d = roster[size_t(a.def_id)];
	// Burrowing bypasses the rampart, not a river bank or the ford.
	const bool checks_water = !airborne(a) && a.z <= 0;
	const bool bypass_wall = airborne(a) || orders[size_t(a.squad_id-1)].tunnel_open;
	const bool high = s.wall_section >= 0;
	// SiegeBattle.unit_goal/unit_step: a ring rampart position is a
	// fixed seat, even while an adjacent elevated enemy is targeted.
	if (defense.commanded && high && !s.wall_modules.empty()) return true;
	auto goal = high ? map.walk(a.position,point,a.radius) : (bypass_wall ? point : map.detour(a.position, map.goal(a.position, point, a.radius), a.radius));
	const auto &o = orders[size_t(a.squad_id-1)];
	bool breach_detour = false;
	if (defense.commanded && map.sides && a.team == 0 && checks_water && !bypass_wall && !high &&
			!water.active() && s.members.size() == 1 && !s.routed && !a.withdrawing && !s.spirit.returning &&
			(o.direct || point.is_equal_approx(s.anchor)) && !a.engaged_ticks && o.mount < 0 && o.task <= 0 && o.defender_engine < 0 &&
			o.tar_job < 0 && o.repair_job < 0) {
		const auto exit = around_breach_turret(map,a.position,point,a.radius);
		// This leg already passed the full physical clearance checks; do not
		// reject its narrow passage a second time with the detour's extra pad.
		if (exit != point) {
			goal = exit;
			stop = 0;
			breach_detour = true;
		}
	}
	auto waypoint = goal;
	if (checks_water && water.active()) waypoint = water.goal(a.position, waypoint.clamp(w.combat.field_min, w.combat.field_max), a.radius);
	const Vec delta = waypoint - a.position;
	const double length = delta.length();
	if (high && s.team == 0) return true;
	if (waypoint != goal) stop = 0;
	if (length <= stop) return waypoint == goal && !breach_detour;
	double slow = a.slow_until > w.tick ? a.slow_factor : 1.0;
	if (!airborne(a)) slow *= water.speed(a.position);
	if (defense.horde && a.team == 1 && a.hp*100 <= a.max_hp*defense.frenzy_percent)
		slow *= defense.frenzy_speed;
	const double step = d.speed * pace * slow / 20.0;
	const double travel = std::min(length - stop, step);
	const Vec old = a.position;
	const auto at = (old + delta / real_t(length) * real_t(travel)).clamp(w.combat.field_min, w.combat.field_max);
	const auto moved = high ? map.walk(a.position, at, a.radius) : (bypass_wall ? at : map.slide(old, map.step(old, at, a.radius), a.radius));
	a.position = checks_water ? water.step(old,moved,a.radius) : moved;
	bodies.move(old, a.position, i);
	return waypoint == goal && travel < step && !breach_detour;
}

BattleActor *NativeSiegeSession::Core::first(int64_t id) {
	if (id < 1 || size_t(id) > w.squads.size()) return nullptr;
	const auto &members = w.squads[size_t(id - 1)].members;
	return members.empty() ? nullptr : alive(members.front().id);
}

void NativeSiegeSession::Core::compact() {
	for (size_t j = 0; j < w.squads.size(); ++j) {
		auto &s = w.squads[j];
		auto &members = s.members;
		const auto old = members.size();
		members.erase(std::remove_if(members.begin(), members.end(),
				[&](const auto &key) {
					const auto slot = size_t(key.id - 1);
					if (w.actors[slot].alive) return false;
					bodies.retire_team(slot);
					return true;
				}), members.end());
		if (members.empty()) { s.hunter = false; orders[j].task = orders[j].defender_engine = orders[j].tar_job = orders[j].repair_job = -1; orders[j].errand = {}; continue; }
		if (old == members.size()) continue;
		const auto &unit = w.actors[size_t(members.front().id - 1)];
		const auto ranks = size_t(roster[size_t(unit.def_id)].ranks);
		orders[j].files = orders[j].frontage ?
				std::min(orders[j].frontage,members.size()) : (members.size() + ranks - 1) / ranks;
	}
}

void NativeSiegeSession::Core::think_squad(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	if (s.members.empty()) return;
	const bool lost = o.target != -1 && (!first(o.target) ||
			(expedition.imported && o.seeking && o.keep_priority && w.squads[size_t(o.target - 1)].routed));
	if (lost && expedition.imported && o.seeking && o.keep_priority) o.target = -1;
	s.previous = s.anchor;
	squeeze(i);
	for (const auto &key : s.members) {
		const auto body = size_t(key.id - 1);
		motion[body].previous = w.actors[body].position;
	}
	if (keep_guard(s.key.id) && !s.routed) {
		s.spirit.returning = false;
		keep_duty(i);
		return;
	}
	if (s.spirit.returning && !o.direct && !o.marching && !o.seeking && !o.retreat && o.focus <= 0) {
		if (!return_to_post(i)) w.aborted = true;
		return;
	}
	s.spirit.returning = false;
	if (s.routed) {
		o.mode = 4;
		s.think_now = true;
		s.thought_pass = w.tick;
		return;
	}
	if (follow_player_company(i)) return;
	if (defense.commanded && !s.wall_walk_path.empty() && !o.marching && !o.seeking) {
		o.mode = 2;
		wall_walk_step(i);
		// SquadCadence.skip_thinking: advance decision time without
		// overwriting the tick of the most recent full decision.
		s.think_now = true;
		s.thought_pass = w.tick;
		return;
	}
	if (relieve_keep(i)) return;
	if (o.wave.royal) {
		// This forced march overrides ordinary decisions without manufacturing
		// a player MOVE. Its soldiers can strike back but do not seek enemies.
		s.think_now = true;
		s.thought_pass = w.tick;
		o.mode = 0;
		move_anchor(i,o.wave.marker,0,1,false);
		if (s.anchor.x >= o.wave.marker.x) {
			o.wave.royal = false;
			o.wave.pace = 1;
			o.marching = o.direct = o.seeking = o.retreat = o.every_tick = false;
			o.focus = o.target = -1;
			o.progress = {};
		}
		return;
	}
	const bool routed_target = !lost && o.target > 0 && w.squads[size_t(o.target - 1)].routed;
	const auto *opponent = o.target > 0 ? first(o.target) : nullptr;
	const bool pike_watch = opponent && (w.definitions[size_t(opponent->def_id)].tags & BattleEvents::CAVALRY) &&
			(w.definitions[size_t(w.actors[size_t(s.members.front().id-1)].def_id)].tags & BattleEvents::BRACE);
	const bool finished_work = o.tar_job == -2 || o.defender_engine == -2 || o.mount == -2 || o.repair_job == -2;
	if (finished_work) {
		if (o.tar_job == -2) o.tar_job = -1;
		if (o.repair_job == -2) o.repair_job = -1;
		if (o.defender_engine == -2) o.defender_engine = -1;
		if (o.mount == -2) o.mount = -1;
		o.every_tick = false;
	}
	const bool decide = finished_work || pike_watch || s.think_now || lost || routed_target || wake || o.every_tick || due(w.tick, s.key.id, think);
	if (defense.active && s.team == 1) {
		move_column(i,decide);
		return;
	}
	if (decide && o.errand.op) errand_step(i);
	if (defense.commanded && o.repair_job >= 0) {
		repair_stone(i);
		return;
	}
	if (defense.commanded && o.tar_job >= 0) {
		light_tar(i);
		return;
	}
	if (defense.commanded && o.defender_engine > 0) {
		if (o.engine_mode) engine_work(i);
		else defense_engine(i);
		return;
	}
	if (o.mount>=0) {
		to_wall(i);
		return;
	}
	if (defense.commanded && s.team == 0 && s.wall_section >= 0 && o.direct) {
		// Keep the order alive if the defender's landing is full. This
		// action runs in the squad decision phase, not at input acceptance.
		if (!decide) return;
		if (!dismount(s,w.sections[size_t(s.wall_section)])) { w.aborted = true; return; }
		if (s.wall_section >= 0) {
			o.mode = 2;
			o.every_tick = s.think_now = false;
			s.thought_pass = s.thought_tick = w.tick;
			return;
		}
	}
	if (decide && front_abilities.tunnel_ticks && tunnel(i)) return;
	if (decide && (expedition.enabled || defense.active) && step_access(i)) return;
	if (decide && approach_wall(i)) return;
	if (o.task > 0) {
		intercept_engine(i);
		return;
	}
	if (!expedition.enabled && !defense.active && o.seeking && decide && storm_keep(i)) return;
	const bool promoted = decide && !o.active() && !o.next.empty();
	if (promoted) {
		start_order(i,o.next.front());
		o.next.erase(o.next.begin());
	}
	if (o.focus > 0) {
		fight(i, decide);
		if (promoted) s.think_now = true;
		return;
	}
	if (o.marching) {
		march(i, decide);
		if (promoted) s.think_now = true;
		return;
	}
	if (decide) {
		const auto offset = (w.tick + s.key.id) % 10;
		const bool retarget = think == 1 ? offset == 0 : w.tick - offset > s.thought_tick;
		if (retarget || lost) o.target = target_squad(i, lost);
	}
	if (o.patrol || o.risen) {
		o.every_tick = false;
		if (o.target > 0) fight(i, decide);
		else if (decide) {
			s.think_now = false;
			s.thought_pass = s.thought_tick = w.tick;
			o.mode = s.spirit.rallies ? 2 : 0;
			if (o.risen) o.mode = 2;
			if (o.mode == 0) move_anchor(i, s.anchor, 0);
		} else if (o.mode == 0) s.think_now = true;
		return;
	}
	if (o.seeking) {
		if (o.target > 0) fight(i, decide);
		else march(i, decide);
		if (promoted) s.think_now = true;
		return;
	}
	if (o.stance != 2) {
		autonomous(i,decide);
		return;
	}
	if (!decide) return;
	o.mode = 2;
	if (o.target > 0) set_pikes(i,w.squads[size_t(o.target-1)],true);
	s.think_now = s.team == 1 && s.wall_section >= 0 && s.wall_since == w.tick;
	s.thought_pass = s.thought_tick = w.tick;
	idle_engine_fire(i);
}

int64_t NativeSiegeSession::Core::target_squad(size_t i, bool lost) {
	const auto &s = w.squads[i];
	const auto &o = orders[i];
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const bool ranged = w.definitions[a.def_id].tags & BattleEvents::RANGED;
	const auto &d = roster[size_t(a.def_id)];
	// SimSquad.rampart_bonus: only shooters see further from the wall walk.
	const double width = s.wall_section < 0 ? double(o.files) * formation_spacing(i,d) :
			double(std::min(o.files, o.wall_files)) * o.wall_spacing;
	const double reach = (ranged || !o.stance || o.seeking || o.patrol || o.wave.lane >= 0) ? (d.sight + width + (s.wall_section >= 0 && ranged ? wall_reach : 0)) * defense.visibility : 160.0;
	if (w.combat.morale) return weighted_target(i, reach, ranged, lost);
	double best = reach * reach;
	int64_t chosen = -1;
	for (auto j : anchors.query(s.anchor, reach / 0.85 + 1, 1-int(s.team))) {
		const auto &other = w.squads[j];
		if (s.team == other.team || other.members.empty()) continue;
		double distance = s.anchor.distance_squared_to(other.anchor);
		if (other.key.id == o.target && !lost) distance *= 0.7225;
		if (distance > best || (distance == best && (chosen < 0 || chosen < other.key.id))) continue;
		if (!ranged && (s.wall_section >= 0) != (other.wall_section >= 0)) continue;
		if (ranged && balanced && !airborne(a) && !airborne(w.actors[size_t(other.members.front().id - 1)]) && s.wall_section < 0 && other.wall_section < 0 &&
				map.shot_blocked(s.anchor, other.anchor)) continue;
		best = distance;
		chosen = other.key.id;
	}
	return chosen;
}

int64_t NativeSiegeSession::Core::nearest_shot(const BattleActor &a, int64_t target, double &distance) {
	const auto &enemy = w.squads[size_t(target - 1)];
	distance = w.definitions[a.def_id].reach + (a.z > 0 ? wall_reach : 0);
	const auto level = defense.active && a.team == 1 ? defense.tactics_level : 0;
	const auto limit = distance;
	double best = limit;
	target = -1;
	for (const auto &key : enemy.members) {
		const auto &b = w.actors[size_t(key.id - 1)];
		if (!b.alive) continue;
		const double value = gap(a, b);
		if (value > limit) continue;
		const auto cost = tactics::shot_cost(level, value, b);
		if (cost > best || (cost == best && target > 0 && target < key.id) ||
				(balanced && !airborne(a) && !airborne(b) && a.z == 0 && b.z == 0 && map.shot_blocked(a.position, b.position))) continue;
		best = cost;
		distance = value;
		target = key.id;
	}
	return target;
}

int64_t NativeSiegeSession::Core::choose(const BattleActor &a, int64_t target) {
	const auto &d = w.definitions[a.def_id];
	const bool ranged = d.tags & BattleEvents::RANGED;
	if (ranged && target > 0) {
		double distance;
		target = nearest_shot(a, target, distance);
		if (target >= 0 && distance <= 22.0) return target;
	}
	double reach = (ranged ? 22.0 : d.reach + max_radius) + a.radius;
	const auto group = size_t(a.squad_id-1);
	if (!ranged && (orders[group].stance != 2 || orders[group].wave.lane >= 0 || orders[group].patrol || orders[group].risen)) {
		reach += 50;
		const auto mode = orders[group].mode;
		const bool flanking = motion[size_t(a.key.id-1)].flank_until > w.tick;
		if (w.squads[group].wall_section < 0 && (mode == 1 || mode == 2) && (flanking || due(w.tick,a.key.id,10)))
			reach = std::max(reach,flanking ? 320.0 : 150.0);
	}
	return nearest(a, reach, ranged ? target : -1);
}

int64_t NativeSiegeSession::Core::nearest(const BattleActor &a, double reach, int64_t result) {
	double best = siege_shadow::inf;
	// Conservative centre-distance bound. Allow the largest target and the
	// full priority bonus, then keep the original exact score and tie break.
	const double padding = a.radius + std::max(max_body_radius, max_radius) + 1;
	const double bonus = w.combat.morale ? 45.0 : 0.0;
	double cutoff_sq = (reach + padding) * (reach + padding);
	bodies.visit_buckets(a.position, reach + a.radius + max_radius + 1, [&](const auto &bucket) {
		for (auto j : bucket) {
			const auto &b = w.actors[j];
			if (!b.alive || a.z != b.z) continue;
			const double squared = a.position.distance_squared_to(b.position);
			if (squared > cutoff_sq) continue;
			double distance = std::sqrt(squared) - a.radius - b.radius;
			if (distance > reach) continue;
			if (w.combat.morale && (w.definitions[size_t(b.def_id)].tags & BattleEvents::SABOTEUR)) distance -= 45.0;
			if (distance > best || (distance == best && b.key.id >= result) ||
					map.blocked(a.position, b.position, a.z)) continue;
			best = distance;
			const double cutoff = std::min(reach, best + bonus) + padding;
			cutoff_sq = cutoff * cutoff;
			result = b.key.id;
		}
	}, 1 - int(a.team));
	return result;
}

// WallAssault.goes_in: his place in the rank is already behind the wall and it stands open on
// his side. He walks in: a man hacking at the stone beside a gate plugs it for everyone behind.
bool NativeSiegeSession::Core::goes_in(const BattleActor &a, Vec slot) const {
	if (curtain::outside(map, slot) || slot.x >= map.x) return false;
	const auto &row = curtain::row(map, curtain::facing(map, a.position));
	return std::any_of(row.begin(), row.end(), [&](const auto &part) {
		const auto band = part.band(map.opening);
		return part.open && double(band.y) - band.x > 2 * a.radius;
	});
}

bool NativeSiegeSession::Core::assault(size_t i, bool attacking, Vec slot) {
	auto &a = w.actors[i];
	if (a.team != 1 || a.z != 0 || airborne(a)) return true;
	const auto &d = w.definitions[a.def_id];
	const bool ranged = d.tags & BattleEvents::RANGED;
	// A stalled melee attacker first hits a visible original turret. Use
	// the square footprint and authored order, not a nearest-centre circle.
	if (!map.solids.empty() && !ranged && !map.turrets.clear(a.position.x,a.position.x,a.radius+d.reach)) {
		const auto &s = w.squads[size_t(a.squad_id-1)];
		if (attacking || a.still_ticks >= 10 || s.anchor.distance_squared_to(s.previous) < 0.25) {
			if (const auto hit = strike_field_wall(a.position,a.radius+d.reach,a.cooldown_ticks ? 0 : field_blow(d)); hit >= 0) {
				motion[i].attacking = true;
				if (hit) a.cooldown_ticks = d.attack_interval;
				return !w.aborted;
			}
			for (auto &t : w.towers) {
				if (!t.on_field || t.hp <= 0 || t.masked) continue;
				if (!t.ground().grow(real_t(a.radius+d.reach)).has_point(a.position)) continue;
				motion[i].attacking = true;
				if (a.cooldown_ticks) return true;
				a.cooldown_ticks = d.attack_interval;
				const double factor = defense.active ? defense.melee_factor : expedition.melee_factor;
				const auto damage = std::max<int64_t>(1,int64_t(std::round(double(d.damage) * factor)));
				t.hp = std::max<int64_t>(0,t.hp-damage);
				if (t.hp) return true;
				BattleEvents events(w);
				BattleStructures(events).tower_fell(t);
				return turret_obstacles(false);
			}
		}
	}
	if (d.tags & BattleEvents::CAVALRY) return strike_wall(i);
	const bool outside = curtain::outside(map, a.position);
	if (!outside && a.position.x < map.x) {
		// WallAssault: a closer living outbuilding takes precedence over
		// the keep. The powder store must be strictly nearer to win a tie.
		if (!defense.yard.empty()) {
			const double reach = d.reach + a.radius + defense.half_size.x;
			double best = reach*reach;
			NativeDefense::Outbuilding *target = nullptr;
			for (auto &b : defense.yard) {
				const double distance = a.position.distance_squared_to(b.point);
				if (b.hp <= 0 || distance >= best) continue;
				best = distance;
				target = &b;
			}
			if (target && !(w.powder_hp > 0 && a.position.distance_squared_to(w.powder_position) < best)) {
				motion[i].attacking = true;
				if (!a.cooldown_ticks) {
					a.cooldown_ticks = d.attack_interval;
					target->hp = std::max<int64_t>(0,target->hp - d.damage);
					blow(a,target->point);
				}
				return true;
			}
		}
		const double store_reach = d.reach + a.radius + store_radius;
		if (w.powder_hp > 0 && (defense.town
				? a.position.distance_squared_to(w.powder_position) < store_reach*store_reach
				: dist(a.position,w.powder_position) < store_reach)) {
			motion[i].attacking = true;
			if (!a.cooldown_ticks) {
				a.cooldown_ticks = d.attack_interval;
				BattleEvents combat(w);
				BattleStructures structures(combat);
				auto damage = [&](BattleKey key, int64_t amount) { return wall_damage(key, amount); };
				if (!BattleFire(structures).powder(d.damage, damage)) return BD_NO;
				blow(a, w.powder_position);
			}
			return true;
		}
		if (keep_hp > 0 && !(w.combat.guarded && a.team != w.combat.player_team) && dist(a.position, keep) <= d.reach + a.radius + radius + 6.0) {
			motion[i].attacking = true;
			if (!a.cooldown_ticks) {
				a.cooldown_ticks = d.attack_interval;
				keep_hp = std::max<int64_t>(0, keep_hp - d.damage);
				blow(a, keep);
			}
		}
		return true;
	}
	const double reach = d.reach + a.radius + (ranged ? 0.0 : 6.0);
	Vec face = vec(map.x + map.half, a.position.y);
	BattleSection *wall = nullptr;
	if (outside) {
		wall = near_wall(a.position, reach, face);
	} else if (double(a.position.x) - (map.x + map.half) <= reach) {
		wall = &w.sections[size_t(&map.at(a.position.y) - map.front.data())];
	}
	if (!wall || !wall->hp || wall->captured || wall->open_gate || goes_in(a, slot)) return true;
	motion[i].attacking = true;
	if (a.cooldown_ticks) return true;
	a.cooldown_ticks = d.attack_interval;
	const bool whole = full_sapper(d);
	const int64_t damage = std::max<int64_t>(1, whole ? d.damage : int64_t(std::round(double(d.damage) * wall_rate)));
	if (!wall_damage(wall->key, damage, !whole)) return BD_NO;
	blow(a, face);
	return true;
}

bool NativeSiegeSession::Core::wall_damage(BattleKey key, int64_t damage, bool guarded) {
	auto breach = [&](BattleState &, BattleSection &s) {
		if (talk.active()) {
			size_t nearest_id = w.squads.size();
			double best_distance = 1e20;
			for (size_t j = 0; j < w.squads.size(); ++j) {
				const auto &other = w.squads[j];
				if (other.team || other.members.empty() || other.routed) continue;
				const auto distance = s.center.distance_to(other.anchor);
				if (distance < best_distance) { nearest_id = j; best_distance = distance; }
			}
			talk.note(nearest_id,NativeTalk::BREACH);
		}
		set_standing(s, false);
		return true;
	};
	auto land = [&](BattleState &, BattleSquad &squad, BattleSection &) {
		// Keep IDs stable for projectiles. Squads removed on earlier ticks are not
		// a garrison anymore; freshly killed members still count until compact().
		if (squad.members.empty()) return true;
		return squad.wall_section >= 0 && size_t(squad.wall_section) < w.sections.size() &&
				dismount(squad, w.sections[size_t(squad.wall_section)]);
	};
	BattleEvents events(w);
	return BattleStructures(events).damage_wall(key, damage, breach, land, guarded) != BattleEvents::INVALID;
}

void NativeSiegeSession::Core::blow(const BattleActor &a, Vec point) {
	const auto &d = w.definitions[a.def_id];
	const bool ranged = d.tags & BattleEvents::RANGED;
	auto &blow = w.events.emplace_back();
	blow.sequence = w.events.size() - 1;
	blow.tick = w.tick;
	blow.kind = ranged ? BattleEvents::FIRE : BattleEvents::SWING;
	blow.source = a.key;
	blow.source_team = a.team;
	blow.ranged = ranged;
	blow.projectile_kind = d.projectile;
	blow.origin = a.position;
	blow.source_z = a.z;
	blow.position = point;
}

bool NativeSiegeSession::Core::soldiers(size_t j) {
	auto &s = w.squads[j];
	const auto &o = orders[j];
	if (s.members.empty()) return true;
	bool settled = !s.spirit.returning && !o.marching && o.task < 0 && o.defender_engine < 0 && o.tar_job < 0 && o.repair_job < 0 && o.mount < 0 && o.mode == 2 && o.target == -1;
	if (s.settled && settled && !s.think_now && s.anchor == s.previous && !due(w.tick, s.key.id, doze)) return true;
	const auto elapsed = s.updated_pass < 0 ? 1 : w.tick - s.updated_pass;
	s.updated_pass = w.tick;
	for (size_t n = 0; n < s.members.size(); ++n) {
		const auto i = size_t(s.members[n].id - 1);
		const auto &a = w.actors[i];
		// UnitAI skips casualties, but at_rest(DEAD) remains false until
		// the end-of-tick compaction. A casualty cannot put its squad to sleep.
		if (!a.alive) { settled = false; continue; }
		// Elevated defenders retain their physical rampart slots after casualties.
		auto point = s.wall_section >= 0 ? a.position : slot(s, roster[size_t(a.def_id)], o.files, n);
		if (s.wall_section >= 0 && s.team == 1 && map.back.empty()) {
			point = formation::slot(s.anchor,s.facing,Vec(-s.facing.y,s.facing.x),
					int64_t(std::min(o.wall_files,o.files)),o.wall_spacing,int64_t(n));
		}
		if (!soldier(i, point, elapsed)) return BD_NO;
		const auto &m = motion[i];
		if (m.withdrawal || m.attacking || m.moving || m.previous != a.position) settled = false;
	}
	s.settled = settled;
	return !o.volley || s.routed || o.wave.royal || o.marching || o.mount >= 0 || o.task > 0 || o.defender_engine > 0 || o.tar_job >= 0 || o.repair_job >= 0 || o.mode == 4 || o.target < 1 || fire_volley(j);
}

bool NativeSiegeSession::Core::soldier(size_t i, Vec point, int64_t elapsed) {
	auto &a = w.actors[i];
	const auto j = size_t(a.squad_id - 1);
	auto &s = w.squads[j];
	const auto &o = orders[j];
	auto &m = motion[i];
	a.cooldown_ticks = std::max<int64_t>(0, a.cooldown_ticks - elapsed);
	a.engaged_ticks = std::max<int64_t>(0, a.engaged_ticks - elapsed);
	m.withdrawal = 0;
	m.bracing = false;
	if (s.routed || a.withdrawing) {
		fugitive(i);
		return true;
	}
	if (o.wave.royal || o.marching || o.mount >= 0 || o.task > 0 || o.defender_engine > 0 || o.tar_job >= 0 || o.repair_job >= 0 || o.mode == 4 || s.spirit.returning) {
		const auto &strike = w.definitions[a.def_id];
		const bool backup = strike.tags & BattleEvents::RANGED;
		const auto response = a.engaged_ticks > 0 && o.mode != 4 && s.spirit.role != BattleSpirit::CAPTAIN ? nearest(a, (backup ? 22.0 : strike.reach) + 6.0, -1) : -1;
		if (response > 0) {
			m.moving = false;
			m.attacking = true;
			a.target_id = response;
			if (!a.cooldown_ticks) {
				auto *b = alive(response);
				if (!b || BattleEvents(w).strike(a.key, b->key, backup, true) != BattleEvents::APPLIED) return BD_NO;
				a.cooldown_ticks = backup ? 20 : strike.attack_interval;
			}
			return true;
		}
		m.attacking = false;
		m.moving = true;
		follow(i, point);
		return true;
	}
	const auto &d = w.definitions[a.def_id];
	const bool ranged = d.tags & BattleEvents::RANGED;
	auto *target = alive(a.target_id);
	if (o.focus > 0) {
		a.target_id = focused(a, o.focus);
		target = alive(a.target_id);
	} else if (due(w.tick, a.key.id, 10) || (!target && (a.target_id != -1 ||
			(!ranged && ((o.stance == 2 && o.wave.lane < 0 && !o.patrol && !o.risen) || o.mode == 1 || o.mode == 3))))) {
		a.target_id = choose(a, o.target);
		target = alive(a.target_id);
	}
	const double distance = target ? gap(a, *target) : siege_shadow::inf;
	const bool melee = distance <= (ranged ? 22.0 : d.reach + (m.attacking ? 6.0 : 0.0)) &&
			a.z == target->z && !map.blocked(a.position, target->position, a.z);
	const bool shoot = !melee && ranged && dist(a.position, point) < formation_spacing(size_t(a.squad_id-1),roster[size_t(a.def_id)]) &&
			distance <= d.reach + (s.wall_section >= 0 ? wall_reach : 0) &&
			(!balanced || airborne(a) || airborne(*target) || a.z > 0 || target->z > 0 || !map.shot_blocked(a.position, target->position));
	const bool attacking = m.attacking;
	m.moving = false;
	m.attacking = melee || shoot;
	if (m.attacking) {
		if (melee) m.blocked_ticks = 0;
		if (!a.cooldown_ticks && (melee || (!o.hold_fire && !o.volley))) {
			BattleEvents events(w);
			// A wall bonus belongs to this shot, not the shared definition.
			const auto extra = s.drill.extra_reach;
			if (shoot && a.z > 0) s.drill.extra_reach += int64_t(std::round(wall_reach));
			const auto *nearby = melee && s.spirit.role == BattleSpirit::CAPTAIN ?
					&bodies.query(target->position, w.combat.hero_reach + target->radius + max_body_radius + 1) : nullptr;
			const auto result = melee ? events.strike(a.key, target->key, ranged, true, &map, nearby) :
					events.fire(a.key, target->key, true);
			s.drill.extra_reach = extra;
			// UnitAI spends the action on empty powder, but creates no projectile or RNG draw.
			if (result != BattleEvents::APPLIED && result != BattleEvents::MISFIRE && !(result == BattleEvents::IGNORED && shoot &&
					(d.tags & BattleEvents::GUNPOWDER) && a.team == w.combat.player_team &&
					w.supplies >= 0 && w.supplies < w.combat.powder_cost)) return BD_NO;
			if (result == BattleEvents::IGNORED && talk.active()) {
				const size_t speaker = size_t(a.squad_id - 1);
				auto &flags = talk.speakers[speaker].flags;
				if (!(flags & NativeTalk::SAID_NO_AMMO)) {
					flags |= NativeTalk::SAID_NO_AMMO;
					talk.note(speaker, NativeTalk::NO_AMMO);
				}
			}
			a.cooldown_ticks = melee && ranged ? 20 : d.attack_interval;
			if (defense.marshal.enraged && s.key.id == defense.marshal.squad)
				a.cooldown_ticks = std::max<int64_t>(1,std::llround(double(d.attack_interval)*defense.marshal.factor));
		}
		if (shoot) follow(i, point);
	} else if (ranged) {
		m.moving = !follow(i, point);
		if (!m.moving && !assault(i, attacking, point)) return BD_NO;
	} else if (target && (o.stance != 2 || o.focus > 0 || o.seeking || o.patrol || o.risen || o.wave.lane >= 0) && o.mode != 3 && a.z == target->z &&
			!((d.tags & BattleEvents::BRACE) && (w.definitions[size_t(target->def_id)].tags & BattleEvents::CAVALRY)) &&
			!map.blocked(a.position, target->position, a.z)) {
		m.moving = !approach(i, *target, point);
	} else {
		if (!assault(i, attacking, point)) return BD_NO;
		if (!m.attacking) {
			m.moving = !follow(i, point);
			m.bracing = !m.moving && o.mode == 3;
		}
	}
	return true;
}

bool NativeSiegeSession::Core::validate_orders(const I &commands) {
	// All input validation precedes any mutation. A rejected batch may be retried;
	// an invariant failure after the commit point poisons the session instead.
	if (commands.size() > MAX_ORDER || commands.size() % 2) return BD_NO;
	if (!commands.is_empty() && commands[0] == ORDER_LIST) return order_list(commands);
	if (!commands.is_empty() && commands[0] == TRIAL) return trial_allowed(commands);
	const auto support = expedition_support_count(commands, w.tick + 1);
	if (support) return support > 0 && expedition_support(commands, false);
	if (!commands.is_empty() && commands[0] == DEFENSE_PAIR) return defense_pair(commands);
	if (!commands.is_empty() && commands[0] == MOUNT_COMPANY) return mount_company(commands,false);
	if (!commands.is_empty() && (commands[0] == SQUAD_BATCH || commands[0] == SORTIE_PLAN))
		return squad_batch(commands,false);
	if (!commands.is_empty() && (commands[0] == SELECT_TARGET || commands[0] == SET_RANKS ||
				commands[0] == SET_STANCE || commands[0] == NEXT_TARGET))
		return selection(commands, false);
	if (!commands.is_empty() && (commands[0] == LINE_MOVE || commands[0] == LINE_ATTACK ||
				commands[0] == LINE_RETREAT || (commands[0] >= NEXT_LINE && commands[0] <= NEXT_RETREAT)))
		return line_move(commands, false);
	const bool imported_order = expedition.imported && !commands.is_empty();
	const bool opening = imported_order && ((w.tick == 0 && commands[0] != BUILD_CAMP) ||
			commands[0] == ATTACK_MOVE || commands[0] == ADVANCE_ENGINE);
	if (imported_order && !opening && commands[0] != BUILD_CAMP && commands[0] != BUY_ENGINE &&
			commands[0] != HIRE && commands[0] != HOLD_ENGINE &&
			commands[0] != FREE_FIRE && commands[0] != HOLD_FIRE && commands[0] != VOLLEY) return BD_NO;
	if (opening ? !opening_orders(commands) : (expedition.enabled && !allowed_expedition_order(commands))) return BD_NO;
	for (int64_t i = 0; !opening && !defense.active && i < commands.size(); i += 2) {
		if (expedition.enabled && commands[i] >= HIRE) break;
		const auto op = commands[i], id = commands[i + 1];
		if (op == ATTACK) {
			if (i || commands.size() != 4 || commands[3] != 0 || !attack_order(id, commands[2])) return BD_NO;
			break;
		}
		if (op == MOVE || op == RETREAT || op == ATTACK_MOVE) {
			if (i || commands.size() != 4 || !direct_route(id, vec(double(commands[2]), double(commands[3])), op)) return BD_NO;
			break;
		}
		if (op == MARCH_KEEP) {
			if (commands.size() != 2 || !clear_lane(id)) return BD_NO;
			continue;
		}
		if (op < OPEN || (op > HOLD_FIRE && op != VOLLEY)) return BD_NO;
		if (op == CLOSE || op == LOWER) {
			for (size_t j = 0; j < orders.size(); ++j) {
				if (!orders[j].marching || orders[j].direct) continue;
				for (const auto &key : w.squads[j].members) {
					const auto &body = w.actors[size_t(key.id - 1)];
					if (double(body.position.x) >= map.x + map.half + body.radius) return BD_NO;
				}
			}
		}
		if (op < FREE_FIRE) {
			if (!valid_gate(id)) return BD_NO;
		} else if (!first(id) || !(w.definitions[first(id)->def_id].tags & BattleEvents::RANGED)) return BD_NO;
	}

	return true;
}

// Orders are accepted on the state before any of them is carried out. One that an earlier order
// of the same pause made impossible is dropped in the player's castle; it never ends the battle.
bool NativeSiegeSession::Core::drop_order() {
	if (!defense.commanded) w.aborted = true;
	return !w.aborted;
}

bool NativeSiegeSession::Core::apply_orders(const I &commands) {
	if (!commands.is_empty() && commands[0] == TRIAL) {
		trial_orders(commands);
		return !w.aborted;
	}
	if (!commands.is_empty() && commands[0] == ORDER_LIST) {
		// An order the ones before it made impossible is dropped, never the battle.
		each_order(commands,[&](const I &order) {
			if (!(defense_order(order) && validate_orders(order))) {
				if (order[0] == QUOTED_RAID_HIRE) {
					const auto reason = raid_quote_plan(order);
					raid_hire_refused(reason == RAID_OK ? RAID_UNAVAILABLE : reason);
				}
				return true;
			}
			return apply_orders(order);
		});
		return !w.aborted;
	}
	const auto support = expedition_support_count(commands, w.tick);
	if (support) {
		if (support > 0 && expedition_support(commands, true)) return true;
		// Validation already succeeded before incrementing the tick.
		w.aborted = true;
		return BD_NO;
	}
	if (!commands.is_empty() && commands[0] == DEFENSE_PAIR) {
		const auto next = 2+commands[1];
		const auto apply_one = [&](const I &order) {
			if (!gate_op(order[0])) return apply_orders(order);
			const auto op = order[0];
			operate_gate(order[1],op==OPEN || op==CLOSE,op==OPEN || op==RAISE);
			if (talk.active()) {
				TalkTurn turn(talk,w,bodies);
				for (int64_t at=2;at<order.size();at+=2) turn.heard(size_t(order[at]-1),false);
			}
			return true;
		};
		return apply_one(commands.slice(2,next)) && apply_one(commands.slice(next));
	}
	if (!commands.is_empty() && commands[0] == MOUNT_COMPANY) {
		return mount_company(commands,true) || drop_order();
	}
	for (int64_t i = 0; i < commands.size(); i += 2) {
		if (commands[i] == SQUAD_BATCH || commands[i] == SORTIE_PLAN) {
			if (!squad_batch(commands,true)) return drop_order();
			break;
		}
		if (commands[i] == DRAW_FRONT) {
			if (!draw_front(commands,true)) return drop_order();
			break;
		}
		if (commands[i] == SELECT_TARGET || commands[i] == SET_RANKS ||
				commands[i] == SET_STANCE || commands[i] == NEXT_TARGET) {
			if (!selection(commands,true)) return drop_order();
			break;
		}
		if (commands[i] == LINE_MOVE || commands[i] == LINE_ATTACK ||
				commands[i] == LINE_RETREAT || (commands[i] >= NEXT_LINE && commands[i] <= NEXT_RETREAT)) {
			if (!line_move(commands,true)) return drop_order();
			break;
		}
		if (commands[i] == FOCUS_BATTERY) {
			auto *tower = focus_battery(commands[i+1]);
			if (!tower) return drop_order();
			tower->focus_engine = commands[i+2];
			break;
		}
		if (commands[i] == COMPACT_POST) {
			if (!compact_shared_wall(size_t(commands[i+1]-1))) return drop_order();
			break;
		}
		if (commands[i] == TURN_BATTERY) {
			auto *t = manual_battery(commands[i+1],commands[i+2]);
			if (!t) return drop_order();
			turn_battery(*t,commands[i+3]);
			break;
		}
		if (commands[i] == DEFENDER_ENGINE || commands[i] == LIGHT_TAR || commands[i] == SAPPER_REPAIR) {
			const auto j = size_t(commands[i+1]-1);
			if (!errand_order(j,{commands[i],commands[i+2],commands[i+3]},true)) return drop_order();
			break;
		}
		if (commands[i] == MOUNT) {
			order_mount(size_t(commands[i+1]-1),dense_section(commands[i+2]));
			break;
		}
		if (commands[i] == BUILD_CAMP) {
			build(size_t(commands[1]), vec(double(commands[2]), double(commands[3])));
			break;
		}
		if (commands[i] == BUY_ENGINE) {
			buy_engine(size_t(commands[i + 1]));
			break;
		}
		if (commands[i] == RAID_HIRE || commands[i] == QUOTED_RAID_HIRE) {
			const auto expected = commands[i] == QUOTED_RAID_HIRE ? commands[i+2] : -1;
			if (!raid_hire(commands[i+1],expected)) { w.aborted = true; return BD_NO; }
			break;
		}
		if (commands[i] == HIRE) {
			if (!hire(size_t(commands[i + 1]))) { w.aborted = true; return BD_NO; }
			break;
		}
		if (commands[i] == ADVANCE_ENGINE || commands[i] == HOLD_ENGINE) {
			command_engine(commands[i + 1], commands[i] == HOLD_ENGINE ? -1 : commands[i + 2]);
			if (commands[i] == ADVANCE_ENGINE) i += 2;
			continue;
		}
		const auto op = commands[i], id = commands[i + 1];
		if (talk.active() && (op == ATTACK || op == ATTACK_MOVE || op == MOVE || op == RETREAT))
			TalkTurn(talk,w,bodies).heard(size_t(id-1),op == RETREAT);
		if (op == ATTACK) {
			auto &o = orders[size_t(id - 1)];
			o.next.clear();
			o.defender_engine = o.tar_job = o.repair_job = -1;
			o.errand = {};
			o.focus = commands[2];
			if (defense.active) {
				o.destination = w.squads[size_t(o.focus - 1)].anchor;
				o.facing = w.squads[size_t(id - 1)].facing;
				o.detour = 0;
				o.progress = {};
			}
			o.marching = o.direct = o.every_tick = o.seeking = o.retreat = false;
			o.target = -1;
			w.squads[size_t(id - 1)].think_now = true;
			break;
		}
		if (op == MARCH_KEEP || op == MOVE || op == RETREAT || op == ATTACK_MOVE) {
			auto &o = orders[size_t(id - 1)];
			o.next.clear();
			o.defender_engine = o.tar_job = o.repair_job = -1;
			o.errand = {};
			o.focus = -1;
			o.seeking = op == ATTACK_MOVE;
			o.keep_priority = o.seeking && expedition.imported;
			o.mount = -1;
			o.detour = 0;
			o.retreat = op == RETREAT;
			o.marching = !o.seeking;
			o.direct = op != MARCH_KEEP;
			o.progress = {};
			o.every_tick = false;
			if (o.direct) {
				o.destination = vec(double(commands[i + 2]), double(commands[i + 3]));
				// FormationPlan.move: an order onto the squad's own anchor keeps its facing.
				const auto &moved = w.squads[size_t(id - 1)];
				o.facing = moved.anchor.distance_squared_to(o.destination) > 1.0 ?
						(o.destination - moved.anchor).normalized() : moved.facing;
				i += 2;
			}
			o.target = -1;
			w.squads[size_t(id - 1)].think_now = true;
			continue;
		}
		if (op == FIRE_GROUP) {
			const auto fire = commands[1];
			for (int64_t at=2; at<commands.size(); at+=2) {
				const auto squad = size_t(commands[at]-1);
				if (first(commands[at])->campaign_officer || keep_guard(commands[at]) || w.squads[squad].routed) continue;
				if (talk.active()) TalkTurn(talk,w,bodies).heard(squad,false);
				auto *soldier = first(commands[at]);
				if (w.definitions[size_t(soldier->def_id)].tags & BattleEvents::RANGED) {
					orders[squad].hold_fire = fire == HOLD_FIRE;
					orders[squad].volley = fire == VOLLEY;
				}
			}
			break;
		}
		if (op == HERO_RALLY) {
			if (!hero_rally(id)) return drop_order();
			break;
		}
		if (op >= FREE_FIRE) {
			if (talk.active()) TalkTurn(talk,w,bodies).heard(size_t(id-1),false);
			orders[size_t(id - 1)].hold_fire = op == HOLD_FIRE;
			orders[size_t(id - 1)].volley = op == VOLLEY;
			continue;
		}
		operate_gate(id, op == OPEN || op == CLOSE, op == OPEN || op == RAISE);
	}
	return true;
}

bool NativeSiegeSession::Core::advance(const I &commands) {
	if (!validate_orders(commands)) return BD_NO;
	++w.tick;
	wake = commands.size() > 0;
	w.events.clear();
	if (!apply_orders(commands)) return BD_NO;
	if (expedition.enabled) respond();
	if (defense.active && script.exact) {
		// A complete authored plan is the entire hostile army, not a bonus to the
		// ordinary director. Keep the day receipt's started flag without its purchases.
		if (!defense.waves) defense.waves = defense.wave_count;
	} else if (defense.active) {
		auto &r = defense.split;
		const bool last = defense.waves < defense.wave_count && w.tick+1 >= defense.next;
		if (r.triggered(w,map.x+defense.rules.turn,last)) {
			const bool wheel = defense.wave.wheel;
			int group=0, engine=0;
			for (auto i : r.soldiers) {
				auto &order = orders[i].wave;
				const auto &s = w.squads[i];
				if (s.routed || s.members.empty() || s.wall_section >= 0 || order.lane != r.origin || (!wheel && !(++group%2))) continue;
				order.lane = r.target;
				if (order.formed) order.marker.y += w.sections[size_t(r.target)].center.y-w.sections[size_t(r.origin)].center.y;
			}
			for (auto i : r.machines) {
				auto &m = w.machines[i];
				if (m.phase != BattleMachine::APPROACH) continue;
				if ((wheel || ++engine%2 == 0) && m.target_section == r.origin) m.target_section = r.target;
			}
			r.target = -1;
		}
		if (defense.raid && defense.smoke_id > 0) {
			const auto &s = w.squads[size_t(defense.smoke_id-1)];
			if (s.routed || s.members.empty()) defense.smoke_id = -1;
			else if (s.anchor.x-map.x <= 245.0) {
				defense.smoke_id = -1;
				w.combat.smoke = s.anchor + Vec(-float(w.combat.smoke_radius * 0.45),0);
				w.combat.smoke_until = w.tick + 7*20;
			}
		}
		if (!release_reserve()) { w.aborted = true; return BD_NO; }
		// CampWorks.update precedes reinforcements and reads the live camp;
		// the raid cannot use an asleep infirmary.
		if (!defense.raid && defense.waves && defense.dressing_period && w.tick % defense.dressing_period == 0) {
			const auto &sites = defense.wave.buildings;
			const auto found = std::find(sites.begin(),sites.end(),2);
			if (found != sites.end()) {
				const size_t slot = size_t(defense.sortie.enabled) + defense.wave.tents.size() + size_t(found-sites.begin());
				if (slot >= w.machines.size() || w.machines[slot].action != BattleMachine::CAMP) {
					w.aborted = true;
					return BD_NO;
				}
				if (w.machines[slot].hp > 0) {
					for (auto &a : w.actors)
						if (a.alive && a.team == 1 && !a.engaged_ticks && a.hp < a.max_hp) ++a.hp;
				}
			}
		}
		if (!defense.raid && defense.waves && !aid_groups()) { w.aborted = true; return BD_NO; }
		if (w.tick == defense.next && defense.waves < defense.wave_count && !deploy_opening()) {
			w.aborted = true;
			return BD_NO;
		}
		if (!trial_strikes()) { w.aborted = true; return BD_NO; }
		direct_sides();
		if (defense.waves && !shield_break()) { w.aborted = true; return BD_NO; }
	}
	if (!script_step()) { w.aborted = true; return BD_NO; }
	// Front.update runs after all director purchases, before morale.
	// Refugees are ordinary moving cohorts, not rewards or scripted arrivals.
	auto &evac = defense.evacuation;
	if (evac.enabled) {
		if (!evac.started) {
			evac.started = true;
			const auto &def = roster[size_t(evac.type)];
			for (const int offset : {-1,1}) {
				const auto y = map.front[size_t(defense.rules.gate+offset)].middle();
				if (w.actors.size()+size_t(def.size)>MAX_ACTORS) continue; // a full field
				if (!enlist(size_t(evac.type),vec(map.x-map.half-165,y),def.size,vec(-1,0)) ||
						!talk.enlist(w,size_t(evac.type))) {
					w.aborted = true;
					return BD_NO;
				}
				auto &group = w.squads.back();
				group.spirit.initial = def.size;
				group.spirit.baseline = evac.morale;
				auto &o = orders.back();
				o.destination = vec(evac.crossing-100,y);
				o.facing = vec(-1,0);
				o.direct = o.marching = true;
			}
		}
		for (auto &a : w.actors)
			if (a.def_id == evac.type && a.alive && a.position.x <= evac.crossing) {
				a.alive = false; // FLED, never a corpse, bounty or casualty.
				++evac.escaped;
			}
	}
	if (defense.well.enabled) {
		defense.well.update(w, [&](Vec p) {
			return p.x < map.x && !curtain::outside(map,p);
		}, [&](size_t i) {
			auto &o = orders[i];
			if (o.active()) return;
			o.next.clear();
			start_order(i,Intent{defense.well.point,vec(-1,0),-1,true});
		});
	}
	// BossTactics follows deployment and precedes the casualty/morale
	// pass. Wounding during the previous action is observed exactly once.
	auto &chief = defense.marshal;
	if (chief.squad > 0 && !chief.enraged) {
		const auto &leader = w.squads[size_t(chief.squad-1)];
		if (!leader.routed && !leader.members.empty()) {
			const auto &unit = w.actors[size_t(leader.members.front().id-1)];
			if (unit.hp*100 <= unit.max_hp*chief.percent) {
				chief.enraged = true;
				for (auto &s : w.squads)
					if (s.team != leader.team && !s.routed && !s.members.empty() &&
							s.anchor.distance_squared_to(leader.anchor) <= chief.radius*chief.radius)
						s.shock += chief.shock;
			}
		}
	}
	player_officer_phase();
	if (!raise_corpses() || !assess_morale()) {
		w.aborted = true;
		return BD_NO;
	}
	for (size_t i = 0; i < w.squads.size(); ++i) {
		cast(i);
		treat(i);
		const auto previous = w.squads[i].facing;
		orders[i].slot_right = Vec(-previous.y, previous.x);
		think_squad(i);
		if (w.aborted) return BD_NO;
		if (!w.squads[i].routed) turn(i, previous);
	}
	for (size_t i = 0; i < w.squads.size(); ++i) {
		if (!soldiers(i)) {
			w.aborted = true;
			return BD_NO;
		}
	}
	auto query = [&](Vec point, double reach) -> const std::vector<size_t> & {
		return bodies.query(point, reach + 1);
	};
	BattleEvents events(w);
	if (events.resolve(&map, balanced, max_radius, query) != BattleEvents::APPLIED || !separate()) {
		w.aborted = true;
		return BD_NO;
	}
	// SimWorld updates motion *before* siege. Salvos lead this tick's
	// velocity; landing after a breach must not count as a full run.
	for (size_t i = 0; i < w.actors.size(); ++i) {
		auto &a = w.actors[i];
		if (!a.alive) continue;
		const Vec delta = a.position - motion[i].previous;
		a.velocity = delta * 20.0f;
		const double full = roster[size_t(a.def_id)].speed / 20.0;
		const double run = 0.6 * full, still = 0.25 * full;
		const double traveled = delta.length_squared();
		if (a.engaged_ticks > 0) a.run_ticks = 0;
		else if (traveled >= run * run) a.run_ticks = std::min<int64_t>(200, a.run_ticks + 1);
		else a.run_ticks = std::max<int64_t>(0, a.run_ticks - 4);
		a.still_ticks = traveled >= still * still ? 0 : std::min<int64_t>(200, a.still_ticks + 1);
	}
	if (expedition.imported || defense.active) danger.refresh(w,map);
	if (defense.active) defense.west_losses.refresh_west_losses(w,map.rear);
	if (!warfare()) {
		w.aborted = true;
		return BD_NO;
	}
	if (w.tick % 20 == 0) {
		BattleStructures structures(events);
		auto damage = [&](BattleKey key, int64_t amount) { return wall_damage(key, amount); };
		if (!BattleFire(structures).pulse(damage)) {
			w.aborted = true;
			return BD_NO;
		}
	}
	if (expedition.enabled) support_camp();
	quarry();
	if (defense.active) incidents();
	if (!trial_wonders()) w.aborted = true;
	if (w.aborted) return BD_NO;
	leader_losses();
	if (talk.active()) {
		TalkTurn turn(talk,w,bodies);
		for (size_t i = 0; i < w.squads.size(); ++i) talk.speakers[i].mode = orders[i].mode;
		turn.watch();
		for (size_t i = 0; i < w.squads.size(); ++i) {
			const auto &s = w.squads[i];
			if (s.members.empty()) continue;
			const auto &o = orders[i];
			const auto &d = roster[size_t(w.actors[size_t(s.members.front().id-1)].def_id)];
			turn.sweep(i,d.sight,o.target >= 0 || o.focus >= 0 || o.marching || o.seeking || o.direct,defense.active);
		}
		turn.advance();
	}
	compact();
	// StoryOpening runs after the dead leave the active grid. New squads
	// count toward the outcome now, but do not act before the next tick.
	if (relief_deadline && !relief_complete && w.tick >= relief_deadline) {
		for (const auto &task : relief) {
			if (!deploy_relief(task)) {
				w.aborted = true;
				return BD_NO;
			}
		}
		relief.clear();
		relief_complete = true;
	}
	if (defense.reserve_task) escort();
	if (convoy.enabled) convoy_step();
	// SiegeKeep.update: the battlements fire before the hold is counted.
	if (!keep_fire()) {
		w.aborted = true;
		return BD_NO;
	}
	// CastleSiegeEvents.step: relief, recovered gold and the guard at a breach.
	if (!castle_step()) {
		w.aborted = true;
		return BD_NO;
	}
	int teams = 0, holding = 0;
	for (size_t i = 0; i < w.actors.size(); ++i) {
		auto &a = w.actors[i];
		if (!a.alive) continue;
		if (a.def_id == evac.type) continue;
		teams |= 1 << a.team;
		// SiegeKeep.update does not count routed squads in the hold,
		// but their members are still alive for team-elimination checks.
		if (at_keep(a) && !w.squads[size_t(a.squad_id-1)].routed) {
			holding |= 1 << a.team;
		}
	}
	if (BattleStructures(events).capture() != BattleEvents::APPLIED) {
		w.aborted = true;
		return BD_NO;
	}
	const bool slain = chief.squad > 0 && w.squads[size_t(chief.squad-1)].members.empty();
	// General death wins a simultaneous tie. The rival's fall ends
	// the objective before ordinary keep progress, even if waves remain.
	// A boss is a required kill at settlement, not a sudden-death objective.
	const bool early = slain && !defense.baron_boss;
	if (!early && !defense.general_fell && !defense.well.lost()) held = holding == 2 && !w.combat.guarded ? held + 1 : 0;
	const bool pending = (defense.active && defense.waves < defense.wave_count) || script_pending();
	if (defense.general_fell || defense.well.lost()) winner = 1;
	else if (early) winner = 0;
	else if (!keep_hp || held >= required || (!expedition.enabled && !(teams & 1))) winner = 1;
	else if ((!pending && morale.routed_since[1] >= 0 && (teams & 2) && w.tick - morale.routed_since[1] >= morale.rout_victory) ||
			w.tick >= end || (!pending && !(teams & 2) && std::none_of(w.machines.begin(), w.machines.end(),
			[](const auto &m) { return m.phase < BattleMachine::SPENT && m.action != BattleMachine::CAMP; }))) winner = 0;
	// A surviving sortie objective denies the defender a hold victory.
	if (winner == 0 && defense.sortie.enabled && w.machines.front().phase < BattleMachine::SPENT) winner = 1;
	// An open gate counts while its masonry stands. The western front
	// cannot substitute for an intact eastern gate at settlement.
	if (winner == 0 && defense.gates && !defense.gate_survives(w)) winner = 1;
	if (winner == 0 && chief.enabled && !slain) winner = 1;
	if (winner == 0 && defense.ram_objective && (defense.boss_engine < 1 ||
			size_t(defense.boss_engine) > w.machines.size() ||
			w.machines[size_t(defense.boss_engine-1)].phase < BattleMachine::SPENT)) winner = 1;
	if (winner == 0 && evac.enabled && evac.escaped < evac.required) winner = 1;
	script_verdict();
	if (winner != -1) {
		if (talk.active()) TalkTurn(talk,w,bodies).finish(int(winner));
		night_end = w.tick + night;
		w.projectiles.clear();
		w.salvos.clear();
	}
	return true;
}

bool NativeSiegeSession::Core::night_step(const I &commands) {
	if (expedition.enabled && !commands.is_empty()) return BD_NO;
	if (commands.size() && (commands.size() != 2 ||
			commands[0] != TOGGLE_REPAIR || commands[1] != -1)) return BD_NO;
	w.events.clear();
	++w.tick;
	if (commands.size()) night_repair = !night_repair;
	if (night_repair && w.tick % 20 == 0) {
		for (size_t i = 0; i < w.towers.size(); ++i) {
			auto &t = w.towers[i];
			if (t.hp <= 0 || t.heat_until > w.tick || t.struck_until > w.tick ||
					(!t.built && w.sections[size_t(t.section)].captured)) continue;
			t.hp = std::min(t.max_hp, t.hp + repairs);
		}
		for (auto &section : w.sections) {
			if (section.field || section.heat_until > w.tick) continue;
			const bool rebuild = section.hp == 0;
			if (section.captured || (rebuild && occupied(section))) continue;
			section.hp = std::min(section.max_hp, section.hp + repairs);
			if (!rebuild || !section.hp) continue;
			++w.passage_revision;
			set_standing(section, true);
		}
	}
	return true;
}
} // namespace blackday
