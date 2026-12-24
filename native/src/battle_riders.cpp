#include "native_siege_session.h"
#include "battle_events.hpp"

namespace blackday {
using siege_shadow::vec;
using siege_shadow::clip;
using siege_shadow::dist;

bool NativeSiegeSession::Core::configure_riders(const F &rules, int64_t base) {
	if (rules.size() < base + BattleRiders::WIDTH) return BD_NO;
	const auto *p = rules.ptr() + base;
	if (p[10] < -1 || p[11] < 0 || p[12] < 0) return BD_NO;
	for (int j : {10,11,12}) if (p[j] != std::floor(p[j])) return BD_NO;
	w.supplies = int64_t(p[10]);
	w.combat.rewards = w.supplies >= 0;
	w.combat.powder_cost = int64_t(p[11]);
	w.combat.crystal_cap = int64_t(p[12]);
	for (int j = 0; j < 10; ++j) if (p[j] < 0 || p[j] > 10000) return BD_NO;
	for (const int j : {0, 1, 6, 7}) if (p[j] != std::floor(p[j])) return BD_NO;
	w.combat.charge_shock = int64_t(p[0]);
	w.combat.charge_shock_cap = int64_t(p[1]);
	w.combat.mounted_guard_factor = p[2];
	w.combat.cavalry_missile_factor = p[3];
	riders.rate = p[4];
	riders.minimum = p[5];
	riders.after = int64_t(p[6]);
	riders.duration = int64_t(p[7]);
	riders.distance = p[8];
	riders.avoid = p[9];
	return p[2] <= 10 && p[3] <= 10 && riders.rate <= 1 && riders.minimum <= 10 &&
			riders.after > 0 && riders.duration > 0 && riders.avoid <= 10;
}

// A pike formation reconsiders every tick against horse, including the first
// tick the incoming formation actually starts moving. An ordinary HOLD does
// not turn, so do not call fight() merely to change this mode.
bool NativeSiegeSession::Core::set_pikes(size_t index, const BattleSquad &enemy, bool holding) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	const auto tag = [&](const BattleSquad &squad) {
		return w.definitions[size_t(w.actors[size_t(squad.members.front().id-1)].def_id)].tags;
	};
	if (!(tag(s) & BattleEvents::BRACE) || !(tag(enemy) & BattleEvents::CAVALRY) ||
			dist(s.anchor, enemy.anchor) >= 260) return BD_NO;
	const bool incoming = ((enemy.anchor - enemy.previous) * real_t(20)).dot(s.anchor - enemy.anchor) > 0;
	if (incoming) o.mode = 3;
	else if (holding) o.mode = 2;
	return incoming || holding || o.mode == 3;
}

// Preserve both the elapsed decision count and the staggered movement
// between decisions. On the tick of commitment no displacement happens.
bool NativeSiegeSession::Core::regroup(size_t index, const BattleSquad &enemy, bool decide, int64_t elapsed) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto &d = w.definitions[size_t(a.def_id)];
	if (!w.combat.morale || d.charge_bonus < riders.minimum || (d.tags & BattleEvents::RANGED)) return BD_NO;
	const auto forget = [&]() {
		for (const auto &key : s.members) w.actors[size_t(key.id-1)].target_id = -1;
	};
	if (!decide) {
		if (o.mode != 4) return BD_NO;
		if (o.rejoining && move_anchor(index, s.recharge_point, a.radius)) s.think_now = true;
		return true;
	}
	o.rejoining = false;
	if (s.recharge_until > w.tick) {
		o.mode = 4;
		o.rejoining = true;
		if (move_anchor(index, s.recharge_point, a.radius)) {
			s.recharge_until = w.tick;
			forget();
		}
		return true;
	}
	const auto fighting = [&](const BattleKey &key) {
		const auto j = size_t(key.id-1);
		return w.actors[j].engaged_ticks > 0 || motion[j].attacking;
	};
	s.melee_ticks = std::any_of(s.members.begin(),s.members.end(),fighting) ? s.melee_ticks+elapsed : 0;
	const auto &b = w.actors[size_t(enemy.members.front().id-1)];
	if (s.melee_ticks < riders.after || (w.definitions[size_t(b.def_id)].tags & BattleEvents::BRACE)) return BD_NO;
	s.melee_ticks = 0;
	s.recharge_until = w.tick + riders.duration;
	auto away = (s.anchor - enemy.anchor).normalized();
	if (away.is_zero_approx()) away = -s.facing;
	s.recharge_point = (s.anchor + away * real_t(riders.distance)).clamp(w.combat.field_min,w.combat.field_max);
	o.mode = 4;
	forget();
	return true;
}

// Only expedition orders pointing at masonry unlock mounted attacks.
// A rider on Hold, or one ordered through the gate, never attacks a wall.
bool NativeSiegeSession::Core::rider_order(size_t index, godot::Vector2 point) const {
	const auto &s = w.squads[index];
	if (!expedition.enabled || s.team != 1 || s.anchor.x < map.x || s.members.empty()) return BD_NO;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	return (w.definitions[size_t(a.def_id)].tags & BattleEvents::CAVALRY) &&
			std::abs(double(point.x) - map.x) <= map.half + a.radius;
}

bool NativeSiegeSession::Core::approach_wall(size_t index) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	if (!o.direct || o.retreat || !rider_order(index, o.destination)) return false;
	const auto &segment = map.at(o.destination.y);
	const auto slot_index = size_t(&segment - map.front.data());
	o.every_tick = true;
	s.think_now = false;
	s.thought_pass = s.thought_tick = w.tick;
	if (segment.open || w.sections[slot_index].captured) {
		o.marching = o.seeking = o.direct = o.every_tick = false;
		o.target = o.focus = -1;
		s.think_now = true;
		return true;
	}
	o.marching = false;
	o.seeking = true;
	o.mode = 1;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	move_anchor(index, vec(map.x,segment.middle()) + vec(map.half + a.radius + 6.0, 0), 6.0);
	return true;
}

bool NativeSiegeSession::Core::strike_wall(size_t index) {
	auto &a = w.actors[index];
	const size_t squad_index = size_t(a.squad_id-1);
	const auto &o = orders[squad_index];
	if (!o.direct || o.retreat || !rider_order(squad_index,o.destination)) return true;
	const auto &segment = map.at(o.destination.y);
	const auto &section = w.sections[size_t(&segment - map.front.data())];
	if (segment.open || section.captured) return true;
	const auto &d = w.definitions[size_t(a.def_id)];
	const auto face = vec(map.x + map.half, clip(a.position.y, segment.lo, segment.hi));
	if (dist(a.position,face) > d.reach + a.radius + 6.0) return true;
	motion[index].attacking = true;
	if (a.cooldown_ticks > 0) return true;
	a.cooldown_ticks = d.attack_interval;
	const int64_t amount = std::max<int64_t>(1,int64_t(std::round(double(d.damage)*riders.rate)));
	if (!wall_damage(section.key,amount)) return BD_NO;
	blow(a,face);
	return true;
}
} // namespace blackday
