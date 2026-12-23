#include "battle_tactics.hpp"
#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"

namespace blackday {
using godot::Vector2;

// Before this squad decides, not a whole-world healing pass. Another squad's
// medics may tend the same person later, but a single group may not.
void NativeSiegeSession::Core::treat(size_t index) {
	const auto &s = w.squads[index];
	if (s.spirit.role != BattleSpirit::MEDIC || s.routed || (w.tick+s.key.id)%morale.medic_interval_ticks) return;
	std::vector<size_t> treated(s.members.size());
	size_t count = 0;
	for (const auto &key : s.members) {
		const auto &medic = w.actors[size_t(key.id-1)];
		size_t best = w.actors.size();
		double share = 1;
		const auto reach = morale.medic_range;
		for (auto j : bodies.query(medic.position,reach+1,int(medic.team))) {
			const auto &b = w.actors[j];
			if (!b.alive || b.team != medic.team || b.z != medic.z || b.hp >= b.max_hp ||
					medic.position.distance_squared_to(b.position) > reach*reach) continue;
			if (std::find(treated.data(),treated.data()+count,j) != treated.data()+count) continue;
			const double ratio = double(b.hp)/double(b.max_hp);
			if (ratio < share || (ratio == share && j < best)) {
				best = j;
				share = ratio;
			}
		}
		if (best == w.actors.size()) continue;
		treated[count++] = best;
		auto &b = w.actors[best];
		b.hp = std::min(b.max_hp,b.hp+morale.medic_heal);
		if (b.hp*2 >= b.max_hp) b.withdrawing = false;
	}
}

void NativeSiegeSession::Core::fugitive(size_t i) {
	auto &a = w.actors[i];
	auto &m = motion[i];
	auto &s = w.squads[size_t(a.squad_id-1)];
	const auto &d = roster[size_t(a.def_id)];
	auto point = s.anchor;
	double stop = 0;
	a.target_id = -1;
	m.attacking = m.moving = false;
	m.withdrawal = s.routed ? 6 : 5;
	// Dressing happens before the wall-slot early return and never during a rout.
	if (!s.routed && a.team == 0 && defense.infirmary_heal && (w.tick + a.key.id) % 20 == 0) {
		a.hp = std::min(a.max_hp,a.hp+defense.infirmary_heal);
		if (a.hp*100 >= a.max_hp*defense.infirmary_return) a.withdrawing = false;
	}
	if (s.routed) {
		const bool shelter = s.team == 0 && map.west;
		const auto lane = orders[size_t(a.squad_id-1)].wave.lane;
		const bool west = defense.active && lane >= 0 && curtain::run(map,size_t(lane)) == curtain::WEST;
		const auto edge = s.team == 0 || west ? w.combat.field_min.x : w.combat.field_max.x;
		const auto wall = s.team == 1 && defense.active ? curtain::lane_run(map,lane) : curtain::EAST;
		const bool aside = curtain::across(wall); // back to the northern or the southern edge
		const auto rim = wall == curtain::NORTH ? w.combat.field_min.y : w.combat.field_max.y;
		point = shelter ? keep : aside ? Vector2(a.position.x,rim) : Vector2(edge,a.position.y);
		if (shelter ? a.position.distance_to(keep) <= radius : std::abs(aside ? a.position.y-rim : a.position.x-edge) <= 10) {
			++s.spirit.escaped;
			a.alive = false; // no corpse, DIED event, shock or reward
			return;
		}
	} else if (!(s.team == (defense.active ? 0 : 1) && s.spirit.role == BattleSpirit::CAPTAIN && s.spirit.initial == 1)) {
		// The player's lone General follows his anchor on both sides;
		// only ordinary troops withdraw to an imaginary rear rank.
		const auto files = orders[size_t(a.squad_id-1)].files;
		const auto depth = double((s.members.size()-1)/files)*formation_spacing(size_t(a.squad_id-1),d) + d.radius;
		point = (s.anchor - s.facing*real_t(depth+52)).clamp(w.combat.field_min,w.combat.field_max);
		stop = 8;
	}
	if (a.z > 0) return; // assigned rampart slot
	// Burrowing bypasses the rampart, not a river bank or the ford.
	const bool checks_water = !airborne(a) && a.z <= 0;
	const bool bypass_wall = airborne(a) || orders[size_t(a.squad_id-1)].tunnel_open;
	auto destination = bypass_wall ? point : map.detour(a.position,map.goal(a.position,point,a.radius),a.radius);
	if (destination != point) stop = 0;
	if (checks_water && water.active()) {
		auto leg = water.goal(a.position,destination.clamp(w.combat.field_min,w.combat.field_max),a.radius);
		if (leg != destination) stop = 0;
		destination = leg;
	}
	const auto delta = destination-a.position;
	const double length = delta.length();
	if (length <= stop) return;
	double slow = a.slow_until > w.tick ? a.slow_factor : 1;
	if (!airborne(a)) slow *= water.speed(a.position);
	// Withdrawal uses the same body stride as a regular move, not the
	// squad anchor pace. Frenzy therefore still applies to wounded units.
	if (defense.horde && a.team == 1 && a.hp*100 <= a.max_hp*defense.frenzy_percent)
		slow *= defense.frenzy_speed;
	const double stride = d.speed*(s.routed ? 1.2 : 0.9)*slow/20.0;
	const auto old = a.position;
	const auto request = (old+delta/real_t(length)*real_t(std::min(stride,length-stop))).clamp(
			w.combat.field_min,w.combat.field_max);
	const auto moved = bypass_wall ? request : map.slide(old,map.step(old,request,a.radius),a.radius);
	a.position = checks_water ? water.step(old,moved,a.radius) : moved;
	bodies.move(old,a.position,i);
}

int64_t NativeSiegeSession::Core::weighted_target(size_t i, double reach, bool ranged, bool lost) {
	const auto &s = w.squads[i];
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto &r = morale;
	std::vector<Vector2> guarded;
	bool in_melee = false;
	if (!ranged && orders[i].stance && !orders[i].seeking && !orders[i].patrol && orders[i].wave.lane < 0) {
		for (auto j : anchors.query(s.anchor, r.guard_reach + 1, int(s.team))) {
			const auto &b = w.squads[j];
			if (j == i || s.team != b.team || b.routed || b.members.empty()) continue;
			const auto &unit = w.actors[size_t(b.members.front().id-1)];
			if (b.spirit.role != BattleSpirit::MEDIC && !(w.definitions[size_t(unit.def_id)].tags & (BattleEvents::RANGED | BattleEvents::MAGE))) continue;
			if (b.anchor.distance_to(s.anchor) <= r.guard_reach) guarded.push_back(b.anchor);
		}
		if (!guarded.empty()) reach = std::max(reach,r.guard_reach);
	}
	// SquadAI.any_engaged applies equally to defenders and an active
	// AttackMove. A unit in contact does not chase a better counter matchup.
	if (!ranged) {
		for (const auto &key : s.members) {
			if (w.actors[size_t(key.id-1)].engaged_ticks > 0) { in_melee = true; break; }
		}
	}
	const auto &drill = defense.drill;
	const int64_t focus = defense.drill_focus(w,s,[&](size_t slot) { return orders[slot].target; });
	int64_t winner_id = -1;
	double best = siege_shadow::inf;
	const auto level = defense.active && s.team == 1 ? defense.tactics_level : 0;
	for (auto j : anchors.query(s.anchor,reach+1,1-int(s.team))) {
		const auto &b = w.squads[j];
		if (b.members.empty() || (expedition.imported && orders[i].seeking && orders[i].keep_priority && b.routed)) continue;
		double distance = s.anchor.distance_squared_to(b.anchor);
		if (distance >= reach*reach) continue;
		const auto &other = w.actors[size_t(b.members.front().id-1)];
		if (!ranged && (s.wall_section >= 0) != (b.wall_section >= 0)) continue;
		if (ranged && balanced && !airborne(a) && !airborne(other) && s.wall_section < 0 && b.wall_section < 0 &&
				map.shot_blocked(s.anchor,b.anchor)) continue;
		if (!guarded.empty() && distance > 160*160 && std::none_of(guarded.begin(),guarded.end(),
				[&](Vector2 p){ return b.anchor.distance_squared_to(p) <= r.guard_threat * r.guard_threat; })) continue;
		const double range_squared = distance;
		if (w.definitions[size_t(other.def_id)].tags & BattleEvents::SABOTEUR) distance *= 0.45;
		double factor = 1;
		if (!in_melee) {
			const auto source_type = size_t(a.def_id), target_type = size_t(other.def_id);
			if (source_type >= r.types || target_type >= r.types ||
					r.fit.size() != r.types * r.types) {
				w.aborted = true;
				return -1;
			}
			factor = r.fit[source_type * r.types + target_type];
			if (level) factor *= tactics::matchup(level, defense.waves, w.tick,
					w.definitions[source_type].tags, w.definitions[target_type].tags, s, b,
					range_squared);
			if (!ranged && (w.definitions[size_t(a.def_id)].tags & BattleEvents::CAVALRY) &&
					(w.definitions[size_t(other.def_id)].tags & BattleEvents::BRACE) &&
					std::none_of(b.members.begin(),b.members.end(),[&](const auto &key){
						return w.actors[size_t(key.id-1)].engaged_ticks > 0;
					})) factor *= riders.avoid*riders.avoid;
			if (b.spirit.initial > 1 && int64_t(b.members.size())*2 <= b.spirit.initial)
				factor *= r.weakened_pull*r.weakened_pull;
			if (b.members.size() >= 3 && (w.definitions[size_t(a.def_id)].tags & (BattleEvents::MAGIC_FIRE | BattleEvents::GRENADE)))
				factor *= spells.crowd_pull*spells.crowd_pull;
		}
		if (b.routed) factor *= r.routed_push*r.routed_push;
		distance *= factor;
		if (b.key.id == focus) distance *= drill.pull*drill.pull;
		if (!lost && !b.routed && b.key.id == orders[i].target) distance *= 0.7225;
		if (distance < best || (distance == best && b.key.id < winner_id)) {
			best = distance;
			winner_id = b.key.id;
		}
	}
	return winner_id;
}
} // namespace blackday
