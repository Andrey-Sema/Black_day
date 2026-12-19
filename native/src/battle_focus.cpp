#include "native_siege_session.h"
#include "battle_events.hpp"

namespace blackday {
using siege_shadow::dist;
using Vec = godot::Vector2;

// AttackCommand: explicit focus is not a normal periodic re-target. Only
// detached field opponents here: no wall task, carrier or siege-director logic.
bool NativeSiegeSession::Core::attack_order(int64_t source, int64_t target) {
	const auto *a = first(source), *b = first(target);
	if (!a || !b || airborne(*a) || airborne(*b) || a->team == b->team || map.west || !w.machines.empty()) return false;
	const auto exterior = [&](int64_t id) {
		const auto &s = w.squads[size_t(id - 1)];
		return s.wall_section < 0 && s.anchor.x > map.x + map.half + 180;
	};
	if (!exterior(source) || !exterior(target)) return false;
	return std::none_of(orders.begin(), orders.end(), [](const auto &o) { return o.marching || o.seeking; });
}

void NativeSiegeSession::Core::fight(size_t i, bool decide) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	const bool uncommanded = !o.active() && o.stance != 2;
	const bool guarding = uncommanded && o.stance == 1;
	const auto selected = (uncommanded || o.seeking || o.patrol || o.wave.lane >= 0) ? o.target : o.focus;
	const auto *b = first(selected);
	const auto elapsed = s.thought_pass < 0 ? 1 : w.tick - s.thought_pass;
	if (decide) {
		s.think_now = false;
		s.thought_pass = s.thought_tick = w.tick;
		if (!b) {
			o.target = o.focus = -1;
			o.hold_point = true;
			s.think_now = true;
			o.mode = 2;
			return;
		}
	}
	if (!b) {
		s.think_now = true;
		return;
	}
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto &d = w.definitions[a.def_id];
	const bool ranged = d.tags & BattleEvents::RANGED;
	const auto &enemy = w.squads[size_t(selected - 1)];
	if (decide) {
		o.target = selected;
		const auto axis = enemy.anchor - s.anchor;
		const double distance = axis.length();
		if (distance > 1) s.facing = axis / real_t(distance);
		if (!ranged && set_pikes(i,enemy,guarding)) return;
		if (ranged && guarding) { o.mode = 2; return; }
		o.mode = 1;
		if (ranged && !(w.definitions[b->def_id].tags & BattleEvents::RANGED) &&
				distance - a.radius - b->radius < 140 && std::any_of(s.members.begin(), s.members.end(),
				[&](const auto &key) { return w.actors[size_t(key.id - 1)].cooldown_ticks > 0; })) {
			o.mode = 4;
			o.kite = s.anchor + (s.anchor - enemy.anchor).normalized() * real_t(1000);
		}
	}
	if ((ranged && guarding) || o.mode == 3 || regroup(i,enemy,decide,elapsed)) return;
	Vec point = o.mode == 4 ? o.kite : enemy.anchor;
	if (!ranged && enemy.wall_section < 0 && !(d.tags & BattleEvents::CAVALRY)) {
		double best = siege_shadow::inf;
		for (const auto &key : enemy.members) {
			const auto &unit = w.actors[size_t(key.id - 1)];
			if (!unit.alive) continue;
			const double d2 = unit.position.distance_squared_to(s.anchor);
			if (d2 < best) {
				best = d2;
				point = unit.position;
			}
		}
	}
	const auto attack_range = d.reach + (ranged && s.wall_section >= 0 ? wall_reach : 0);
	const double stop = o.mode == 4 ? 0 : a.radius + b->radius + attack_range * (ranged ? 0.85 : 0.8);
	const bool arrived = move_anchor(i, point, stop, o.mode == 4 ? 0.6 : 1, false);
	if (guarding) o.mode = 2;
	if (arrived && !decide) s.think_now = true;
}

// SquadAI._nearest_enemy_behind for a leftward advance. The first enemy
// still ahead cancels the turn, even if another is much closer behind.
// Match the ordered opposing_squads scan, including ties.
Vec NativeSiegeSession::Core::turn_back(const BattleSquad &s, Vec fallback) const {
	double nearest_sq = siege_shadow::inf;
	Vec goal = fallback;
	for (const auto &b : w.squads) {
		if (b.team == s.team || b.members.empty() || b.routed) continue;
		if (b.anchor.x < s.anchor.x) return fallback;
		const double d2 = b.anchor.distance_squared_to(s.anchor);
		if (d2 < nearest_sq) { nearest_sq = d2; goal = b.anchor; }
	}
	return goal;
}

// The player's stance affects idle behaviour only. Keep the remembered
// advance goal between scheduled decisions, as SquadCadence does.
void NativeSiegeSession::Core::autonomous(size_t i, bool decide) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	if (o.target > 0) {
		fight(i,decide);
		return;
	}
	if (decide) {
		s.think_now = false;
		s.thought_tick = s.thought_pass = w.tick;
		o.mode = 2;
		idle_engine_fire(i);
		if (o.stance || o.hold_point) return;
		o.mode = 0;
		// Wall defenders have team advance = 0. Aggressive targeting
		// does not march troops toward the edge with no enemy in sight.
		if (defense.active && s.team == 0) {
			o.kite = s.anchor;
			return;
		}
		const auto &a = w.actors[size_t(s.members.front().id-1)];
		o.kite = turn_back(s,!airborne(a) && s.anchor.x >= map.x ? keep : s.anchor - Vec(1000,0));
	}
	if (o.mode == 0 && move_anchor(i,o.kite,0) && !decide) s.think_now = true;
}

// Retain an individual target in the designated squad until lost or obscured.
int64_t NativeSiegeSession::Core::focused(const BattleActor &a, int64_t squad) {
	const auto visible = [&](const BattleActor &b) {
		return !balanced || !(w.definitions[a.def_id].tags & BattleEvents::RANGED) ||
				a.z > 0 || b.z > 0 || !map.blocked(a.position, b.position, 0);
	};
	const auto *current = alive(a.target_id);
	if (current && current->squad_id == squad && visible(*current)) return current->key.id;
	double best = siege_shadow::inf;
	int64_t selected = -1;
	for (const auto &key : w.squads[size_t(squad - 1)].members) {
		const auto &b = w.actors[size_t(key.id - 1)];
		if (!b.alive) continue;
		const double gap = dist(a.position, b.position) - a.radius - b.radius;
		if (gap >= best || !visible(b)) continue;
		best = gap;
		selected = key.id;
	}
	return selected;
}

bool NativeSiegeSession::Core::approach(size_t i, const BattleActor &target, Vec point) {
	auto &a = w.actors[i];
	const auto &d = roster[size_t(a.def_id)];
	const auto stop = a.radius + target.radius + w.definitions[a.def_id].reach * 0.9;
	auto wanted = target.position - (target.position - a.position).normalized() * real_t(stop);
	double leash = 50;
	const size_t j = size_t(a.squad_id-1);
	const auto &o = orders[j];
	if (o.stance != 2 || o.wave.lane >= 0) {
		// Flanking.track counts net progress across the whole contact window,
		// not speed: a soldier blocked by friends is still being shoved.
		auto &m = motion[i];
		const auto &s = w.squads[j];
		const bool allowed = s.wall_section < 0 && (o.mode == 1 || o.mode == 2);
		const Vec right(-s.facing.y,s.facing.x);
		if (m.flank_until > w.tick || !allowed) {
			m.blocked_ticks = 0;
			if (allowed) {
				leash = 170;
				const auto across = right * real_t(m.flank_side);
				if ((a.position-target.position).dot(across) < a.radius*2.5+target.radius) {
					const auto ahead = (target.position-a.position).normalized();
					wanted = a.position + (across*3.0f+ahead).normalized() * real_t(a.radius) * 2.0f;
				}
			}
		} else if (w.tick >= m.flank_until+40) {
			const auto distance = a.position.distance_to(target.position);
			if (!m.blocked_ticks || distance < m.blocked_gap-a.radius) {
				m.blocked_gap = distance;
				m.blocked_ticks = 0;
			}
			if (++m.blocked_ticks == 24) {
				m.blocked_ticks = 0;
				m.flank_until = w.tick+100;
				auto lean = (a.position-target.position).dot(right);
				if (std::abs(lean) < a.radius) lean = (a.position-s.anchor).dot(right);
				m.flank_side = std::abs(lean) < 0.01 ? (a.key.id%2 ? -1 : 1) : (lean > 0 ? 1 : -1);
			}
		}
	}
	const auto offset = wanted - point;
	if (offset.length() > leash) wanted = point + offset.normalized() * real_t(leash);
	// UnitAI._melee steps at squad.pace(), including an active wave march
	// multiplier. It matters when a Raven defender exits to meet that wave
	// before the host has reached its ordinary rally point.
	const auto speed = formation_speed(j,d) * (defense.town ? o.wave.pace : 1.0);
	return walk_body(i, wanted, 0.5, speed);
}

// UnitAI.fire_volley. If any live member is reloading, in melee or out of
// position, no one shoots. Resolve every target before the first RNG draw.
bool NativeSiegeSession::Core::fire_volley(size_t i) {
	auto &s = w.squads[i];
	const auto &o = orders[i];
	salvo.clear();
	for (size_t n = 0; n < s.members.size(); ++n) {
		const auto &a = w.actors[size_t(s.members[n].id - 1)];
		if (!a.alive || a.withdrawing) continue;
		if (a.cooldown_ticks) return true;
		double distance;
		const auto *target = alive(nearest_shot(a, o.target, distance));
		if (!target || (distance <= 22 && a.z == target->z &&
				!map.blocked(a.position, target->position, a.z))) return true;
		const auto &d = roster[size_t(a.def_id)];
		if (s.wall_section < 0 && dist(a.position, slot(s, d, o.files, n)) >= formation_spacing(i,d)) return true;
		salvo.emplace_back(a.key, target->key);
	}
	BattleEvents events(w);
	const auto extra = s.drill.extra_reach;
	if (s.wall_section >= 0) s.drill.extra_reach += int64_t(std::round(wall_reach));
	size_t fired = 0;
	for (const auto &pair : salvo) {
		const auto result = events.fire(pair.first, pair.second, true);
		if (result == BattleEvents::INVALID) return false;
		if (result == BattleEvents::APPLIED) ++fired;
		auto &a = w.actors[size_t(pair.first.id - 1)];
		a.cooldown_ticks = w.definitions[a.def_id].attack_interval;
	}
	s.drill.extra_reach = extra;
	return fired < 2 || volley_shock(size_t(o.target - 1));
}

} // namespace blackday
