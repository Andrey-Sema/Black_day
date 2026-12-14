#include "native_siege_session.h"
#include "battle_fire.hpp"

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

enum Command { OPEN = 1, CLOSE, RAISE, LOWER, FREE_FIRE, HOLD_FIRE, TOGGLE_REPAIR, MARCH_KEEP };
} // namespace

BattleActor *NativeSiegeSession::Core::alive(int64_t id) {
	if (id <= 0 || size_t(id) > w.actors.size()) return nullptr;
	auto &a = w.actors[size_t(id - 1)];
	return a.alive ? &a : nullptr;
}

// A fresh march to the objective through the open central gate. The ordered
// corridor must be free of collision pairs, contested approach slots and
// alternate wall routes. Wider command forms are not downgraded to this one.
bool NativeSiegeSession::Core::clear_lane(int64_t id) {
	if (w.actors.size() != w.squads.size()) return false;
	const auto *a = alive(id);
	const auto &g = map.front[size_t(gate)];
	if (!w.towers.empty() || !w.traps.empty() || !w.machines.empty() || !a || a->team != 1 || a->position.y != g.middle() || a->position.x <= map.x ||
			!g.admits(map.opening, a->position.y, a->radius) || a->engaged_ticks ||
			std::abs(double(keep.y) - g.middle()) > radius) return false;
	for (size_t i = 0; i < w.actors.size(); ++i) {
		const auto &b = w.actors[i];
		if (!b.alive) continue;
		if (orders[i].marching || w.squads[i].wall_section >= 0) return false;
		if (b.key.id == id) continue;
		const auto separation = std::abs(double(b.position.y) - a->position.y);
		if (separation < a->radius + b.radius + 2 || (a->team != b.team && separation <= 220)) return false;
	}
	return true;
}

void NativeSiegeSession::Core::march(size_t i, bool decide) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	const auto &a = w.actors[i];
	const auto &d = roster[size_t(a.def_id)];
	if (decide) {
		s.think_now = false;
		s.thought_pass = s.thought_tick = w.tick;
		o.every_tick = s.anchor.x < map.x;
	}
	const double x = o.every_tick ? double(keep.x) + radius + a.radius + 4.0 : double(keep.x);
	const auto point = vec(x, s.anchor.y);
	if (o.every_tick && dist(s.anchor, point) <= 40.0) {
		o.mode = 2;
		return;
	}
	o.mode = 0;
	const auto via = map.goal(s.anchor, point, a.radius);
	const auto delta = via - s.anchor;
	const double distance = delta.length();
	const double stop = o.every_tick && via.is_equal_approx(point) ? 20.0 : 0.0;
	if (distance <= stop) return;
	const double travel = std::min(d.speed * d.pace / 20.0, distance - stop);
	s.anchor = map.step(s.anchor, s.anchor + delta / real_t(distance) * real_t(travel), a.radius);
	anchors.move(s.previous, s.anchor, i);
}

bool NativeSiegeSession::Core::follow(size_t i, Vec point) {
	auto &a = w.actors[i];
	auto &m = motion[i];
	const auto &s = w.squads[size_t(a.squad_id - 1)];
	const auto &d = roster[size_t(a.def_id)];
	const double distance = dist(a.position, point);
	if (s.anchor == s.previous && (distance <= a.radius * 0.35 ||
			(distance <= a.radius * 1.2 && (a.still_ticks >= 2 || m.shoved.dot(point - a.position) < 0)))) return true;
	const double catchup = 1 + 0.25 * std::min(1.0, distance / (a.radius * 3));
	const Vec delta = map.goal(a.position, point, a.radius) - a.position;
	const double length = delta.length();
	if (length <= 0 || s.wall_section >= 0) return true;
	const double slow = a.slow_until > w.tick ? a.slow_factor : 1.0;
	const double step = d.speed * (d.pace * catchup) * slow / 20.0;
	const double travel = std::min(length, step);
	const Vec old = a.position;
	a.position = map.step(old, old + delta / real_t(length) * real_t(travel), a.radius);
	bodies.move(old, a.position, i);
	return travel < step;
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
				[&](const auto &key) { return !w.actors[size_t(key.id - 1)].alive; }), members.end());
		if (members.empty() || old == members.size()) continue;
		const auto &unit = w.actors[size_t(members.front().id - 1)];
		const auto ranks = size_t(roster[size_t(unit.def_id)].ranks);
		orders[j].files = (members.size() + ranks - 1) / ranks;
	}
}

void NativeSiegeSession::Core::think_squad(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	if (s.members.empty()) return;
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const bool lost = o.target != -1 && !first(o.target);
	s.previous = s.anchor;
	for (const auto &key : s.members) {
		const auto body = size_t(key.id - 1);
		motion[body].previous = w.actors[body].position;
	}
	const bool decide = s.think_now || lost || wake || o.every_tick || due(w.tick, s.key.id, think);
	if (o.marching) {
		march(i, decide);
		return;
	}
	if (!decide) return;
	o.mode = 2;
	s.think_now = false;
	const auto offset = (w.tick + s.key.id) % 10;
	const bool retarget = think == 1 ? offset == 0 : w.tick - offset > s.thought_tick;
	s.thought_pass = s.thought_tick = w.tick;
	if (!retarget && !lost) {
		idle_engine_fire(i);
		return;
	}
	const bool ranged = w.definitions[a.def_id].tags & BattleEvents::RANGED;
	const auto &d = roster[size_t(a.def_id)];
	const double reach = ranged ? d.sight + double(o.files) * d.spacing +
			(s.wall_section >= 0 ? wall_reach : 0) : 160.0;
	double best = reach * reach;
	int64_t chosen = -1;
	for (auto j : anchors.query(s.anchor, reach / 0.85 + 1)) {
		const auto &other = w.squads[j];
		if (s.team == other.team || other.members.empty()) continue;
		double distance = s.anchor.distance_squared_to(other.anchor);
		if (other.key.id == o.target && !lost) distance *= 0.7225;
		if (distance > best || (distance == best && (chosen < 0 || chosen < other.key.id))) continue;
		if (!ranged && (s.wall_section >= 0) != (other.wall_section >= 0)) continue;
		if (ranged && balanced && s.wall_section < 0 && other.wall_section < 0 &&
				map.blocked(s.anchor, other.anchor, 0.0)) continue;
		best = distance;
		chosen = other.key.id;
	}
	o.target = chosen;
	idle_engine_fire(i);
}

int64_t NativeSiegeSession::Core::choose(const BattleActor &a, int64_t target) {
	const auto &d = w.definitions[a.def_id];
	const bool ranged = d.tags & BattleEvents::RANGED;
	if (ranged && target > 0) {
		const auto &enemy = w.squads[size_t(target - 1)];
		double distance = d.reach + (a.z > 0 ? wall_reach : 0);
		target = -1;
		for (const auto &key : enemy.members) {
			const auto &b = w.actors[size_t(key.id - 1)];
			if (!b.alive) continue;
			const double value = gap(a, b);
			if (value > distance || (value == distance && target > 0 && target < key.id) ||
					(balanced && a.z == 0 && b.z == 0 && map.blocked(a.position, b.position, 0))) continue;
			distance = value;
			target = key.id;
		}
		if (target >= 0 && distance <= 22.0) return target;
	}
	const double reach = (ranged ? 22.0 : d.reach + max_radius) + a.radius;
	double best = siege_shadow::inf;
	int64_t result = ranged ? target : -1;
	for (auto j : bodies.query(a.position, reach + a.radius + max_radius + 1)) {
		const auto &b = w.actors[j];
		if (!b.alive || b.team == a.team) continue;
		const double distance = std::sqrt(double(a.position.distance_squared_to(b.position))) - a.radius - b.radius;
		if (distance > reach || distance > best || (distance == best && b.key.id >= result) ||
				a.z != b.z || map.blocked(a.position, b.position, a.z)) continue;
		best = distance;
		result = b.key.id;
	}
	return result;
}

bool NativeSiegeSession::Core::assault(size_t i) {
	auto &a = w.actors[i];
	if (a.team != 1) return true;
	const auto &d = w.definitions[a.def_id];
	const bool ranged = d.tags & BattleEvents::RANGED;
	if (a.position.x < map.x) {
		if (w.powder_hp > 0 && dist(a.position, w.powder_position) < d.reach + a.radius + store_radius) {
			motion[i].attacking = true;
			if (!a.cooldown_ticks) {
				a.cooldown_ticks = d.attack_interval;
				BattleEvents combat(w);
				BattleStructures structures(combat);
				auto damage = [&](BattleKey key, int64_t amount) { return wall_damage(key, amount); };
				if (!BattleFire(structures).powder(d.damage, damage)) return false;
				blow(a, w.powder_position);
			}
			return true;
		}
		if (keep_hp > 0 && dist(a.position, keep) <= d.reach + a.radius + radius + 6.0) {
			motion[i].attacking = true;
			if (!a.cooldown_ticks) {
				a.cooldown_ticks = d.attack_interval;
				keep_hp = std::max<int64_t>(0, keep_hp - d.damage);
				blow(a, keep);
			}
		}
		return true;
	}
	const double face = map.x + map.half;
	if (double(a.position.x) - face > d.reach + a.radius + (ranged ? 0.0 : 6.0)) return true;
	const size_t slot = size_t(&map.at(a.position.y) - map.front.data());
	auto &wall = w.sections[slot];
	if (!wall.hp || wall.captured) return true;
	motion[i].attacking = true;
	if (a.cooldown_ticks) return true;
	a.cooldown_ticks = d.attack_interval;
	const int64_t damage = std::max<int64_t>(1, int64_t(std::round(double(d.damage) * wall_rate)));
	if (!wall_damage(wall.key, damage)) return false;
	blow(a, vec(face, a.position.y));
	return true;
}

bool NativeSiegeSession::Core::wall_damage(BattleKey key, int64_t damage) {
	auto breach = [&](BattleState &, BattleSection &s) {
		const auto slot = size_t(s.key.id);
		auto &segment = map.front[slot];
		segment.standing = false;
		segment.open = true;
		return true;
	};
	auto land = [&](BattleState &, BattleSquad &squad, BattleSection &s) { return dismount(squad, s); };
	BattleEvents events(w);
	return BattleStructures(events).damage_wall(key, damage, breach, land) != BattleEvents::INVALID;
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
	bool settled = !o.marching && o.mode == 2 && o.target == -1;
	if (s.settled && settled && !s.think_now && s.anchor == s.previous && !due(w.tick, s.key.id, doze)) return true;
	const auto elapsed = s.updated_pass < 0 ? 1 : w.tick - s.updated_pass;
	s.updated_pass = w.tick;
	for (size_t n = 0; n < s.members.size(); ++n) {
		const auto i = size_t(s.members[n].id - 1);
		const auto &a = w.actors[i];
		if (!a.alive) continue;
		const auto point = slot(s, roster[size_t(a.def_id)], o.files, n);
		if (!soldier(i, point, elapsed)) return false;
		const auto &m = motion[i];
		if (m.attacking || m.moving || m.previous != a.position) settled = false;
	}
	s.settled = settled;
	return true;
}

bool NativeSiegeSession::Core::soldier(size_t i, Vec point, int64_t elapsed) {
	auto &a = w.actors[i];
	const auto j = size_t(a.squad_id - 1);
	auto &s = w.squads[j];
	const auto &o = orders[j];
	auto &m = motion[i];
	a.cooldown_ticks = std::max<int64_t>(0, a.cooldown_ticks - elapsed);
	a.engaged_ticks = std::max<int64_t>(0, a.engaged_ticks - elapsed);
	if (o.marching) {
		m.attacking = false;
		m.moving = true;
		follow(i, point);
		return true;
	}
	const auto &d = w.definitions[a.def_id];
	const bool ranged = d.tags & BattleEvents::RANGED;
	auto *target = alive(a.target_id);
	if (due(w.tick, a.key.id, 10) || (!target && (a.target_id != -1 || !ranged))) {
		a.target_id = choose(a, o.target);
		target = alive(a.target_id);
	}
	const double distance = target ? gap(a, *target) : siege_shadow::inf;
	const bool melee = distance <= (ranged ? 22.0 : d.reach + (m.attacking ? 6.0 : 0.0)) &&
			a.z == target->z && !map.blocked(a.position, target->position, a.z);
	const bool shoot = !melee && ranged && dist(a.position, point) < roster[size_t(a.def_id)].spacing &&
			distance <= d.reach + (s.wall_section >= 0 ? wall_reach : 0) &&
			(!balanced || a.z > 0 || target->z > 0 || !map.blocked(a.position, target->position, 0));
	m.moving = false;
	m.attacking = melee || shoot;
	if (m.attacking) {
		if (!a.cooldown_ticks && (melee || !o.hold_fire)) {
			BattleEvents events(w);
			// A wall bonus belongs to this shot, not the shared definition.
			const auto extra = s.drill.extra_reach;
			if (shoot && a.z > 0) s.drill.extra_reach += int64_t(std::round(wall_reach));
			const auto result = melee ? events.strike(a.key, target->key, ranged, true) :
					events.fire(a.key, target->key, true);
			s.drill.extra_reach = extra;
			if (result != BattleEvents::APPLIED) return false;
			a.cooldown_ticks = melee && ranged ? 20 : d.attack_interval;
		}
		if (shoot) follow(i, point);
	} else if (ranged) {
		m.moving = !follow(i, point);
		if (!m.moving && !assault(i)) return false;
	} else {
		if (!assault(i)) return false;
		if (!m.attacking) m.moving = !follow(i, point);
	}
	return true;
}

bool NativeSiegeSession::Core::advance(const I &commands) {
	// All input validation precedes any mutation. A rejected batch may be retried;
	// an invariant failure after the commit point poisons the session instead.
	if (commands.size() > 8192 || commands.size() % 2) return false;
	for (int64_t i = 0; i < commands.size(); i += 2) {
		const auto op = commands[i], id = commands[i + 1];
		if (op == MARCH_KEEP) {
			if (commands.size() != 2 || !clear_lane(id)) return false;
			continue;
		}
		if (op < OPEN || op > HOLD_FIRE) return false;
		if (op == CLOSE || op == LOWER) {
			for (size_t j = 0; j < orders.size(); ++j) {
				if (orders[j].marching && w.actors[j].alive &&
						double(w.actors[j].position.x) >= map.x + map.half + w.actors[j].radius) return false;
			}
		}
		if (op < FREE_FIRE) {
			if (id != gate) return false;
		} else if (!first(id) || !(w.definitions[first(id)->def_id].tags & BattleEvents::RANGED)) return false;
	}

	++w.tick;
	wake = commands.size() > 0;
	w.events.clear();
	for (int64_t i = 0; i < commands.size(); i += 2) {
		const auto op = commands[i], id = commands[i + 1];
		if (op == MARCH_KEEP) {
			auto &o = orders[size_t(id - 1)];
			o.marching = true;
			o.target = -1;
			w.squads[size_t(id - 1)].think_now = true;
			continue;
		}
		if (op >= FREE_FIRE) {
			orders[size_t(id - 1)].hold_fire = op == HOLD_FIRE;
			continue;
		}
		if (w.sections[size_t(gate)].hp == 0) continue;
		if ((op == CLOSE || op == LOWER) && map.front[size_t(gate)].open &&
				std::any_of(w.actors.begin(), w.actors.end(), [&](const auto &a) {
					return a.alive && std::abs(double(a.position.x) - map.x) < map.half + a.radius;
				})) continue;
		if (op == OPEN || op == CLOSE) leaves = op == OPEN;
		else raised = op == RAISE;
		auto &g = map.front[size_t(gate)];
		if (g.open != (leaves && raised)) ++w.passage_revision;
		g.open = leaves && raised;
	}
	for (size_t i = 0; i < w.squads.size(); ++i) think_squad(i);
	for (size_t i = 0; i < w.squads.size(); ++i) {
		if (!soldiers(i)) {
			w.aborted = true;
			return false;
		}
	}
	auto query = [&](Vec point, double reach) -> const std::vector<size_t> & {
		return bodies.query(point, reach + 1);
	};
	BattleEvents events(w);
	if (events.resolve(&map, balanced, max_radius, query) != BattleEvents::APPLIED || !separate()) {
		w.aborted = true;
		return false;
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
	if (!warfare()) {
		w.aborted = true;
		return false;
	}
	if (w.tick % 20 == 0) {
		BattleStructures structures(events);
		auto damage = [&](BattleKey key, int64_t amount) { return wall_damage(key, amount); };
		if (!BattleFire(structures).pulse(damage)) {
			w.aborted = true;
			return false;
		}
	}
	compact();
	int teams = 0, holding = 0;
	for (size_t i = 0; i < w.actors.size(); ++i) {
		auto &a = w.actors[i];
		if (!a.alive) continue;
		teams |= 1 << a.team;
		if (a.position.x <= line || a.position.distance_squared_to(keep) <= zone * zone) {
			holding |= 1 << a.team;
		}
	}
	if (BattleStructures(events).capture() != BattleEvents::APPLIED) {
		w.aborted = true;
		return false;
	}
	held = holding == 2 ? held + 1 : 0;
	if (!keep_hp || held >= required || !(teams & 1)) winner = 1;
	else if (w.tick >= end || (!(teams & 2) && std::none_of(w.machines.begin(), w.machines.end(),
			[](const auto &m) { return m.phase < BattleMachine::SPENT; }))) winner = 0;
	if (winner != -1) {
		night_end = w.tick + night;
		w.projectiles.clear();
		w.salvos.clear();
	}
	return true;
}

bool NativeSiegeSession::Core::night_step(const I &commands) {
	if (commands.size() && (commands.size() != 2 ||
			commands[0] != TOGGLE_REPAIR || commands[1] != -1)) return false;
	w.events.clear();
	++w.tick;
	if (commands.size()) night_repair = !night_repair;
	if (night_repair && w.tick % 20 == 0) {
		for (size_t i = 0; i < w.towers.size(); ++i) {
			auto &t = w.towers[i];
			if (t.hp <= 0 || t.heat_until > w.tick || t.struck_until > w.tick ||
					w.sections[size_t(t.section)].captured) continue;
			t.hp = std::min(t.max_hp, t.hp + repairs);
		}
		for (auto &section : w.sections) {
			if (section.heat_until > w.tick) continue;
			const bool rebuild = section.hp == 0;
			if (rebuild && section.key.id == gate &&
					std::any_of(w.actors.begin(), w.actors.end(), [&](const auto &a) {
						return a.alive && std::abs(double(a.position.x) - map.x) < map.half + a.radius;
					})) continue;
			section.hp = std::min(section.max_hp, section.hp + repairs);
			if (!rebuild || !section.hp) continue;
			++w.passage_revision;
			auto &segment = map.front[size_t(section.key.id)];
			segment.standing = true;
			segment.open = false;
			if (segment.gate) {
				leaves = false;
				raised = true;
			}
		}
	}
	return true;
}
} // namespace blackday
