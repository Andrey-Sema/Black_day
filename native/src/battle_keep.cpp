#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"

#include <cmath>

// KeepDefense (src/sim/siege/keep_defense.gd): a campaign castle of rank 1 or more fires
// archer shots from both battlements without spawning soldiers, and its gate guard is an
// ordinary squad that only its local duty may command.

namespace blackday {
namespace {
using siege_shadow::vec;
constexpr int64_t KEEP_DATA = 8;

bool integral(double v, double low, double high) {
	// Non-finite values fail every comparison below.
	return std::isfinite(v) && v >= low && v <= high && v == std::floor(v);
}
}

bool NativeSiegeSession::keep_defense(int64_t generation, const F &data) {
	auto &c = core_;
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || c.battlements.enabled) return false;
	return c.configure_keep(data);
}

// [arrows per battlement, battlement x offset, battlement height, guard squad id (0: none),
//  guard range, guard post x, guard post y, retry ticks]. The shots use the ring's archer row.
bool NativeSiegeSession::Core::configure_keep(const F &data) {
	if (data.size() != KEEP_DATA || turrets.count <= 0 || turrets.archer < 0 ||
			!integral(data[0], 1, 16) || !(data[1] > 0 && data[1] <= 400) ||
			!(data[2] > 0 && data[2] <= 400) || !integral(data[3], 0, double(w.squads.size())) ||
			!(data[4] > 0 && data[4] <= 2000) || !integral(data[7], 1, 1000)) return false;
	auto &k = battlements;
	k.post = vec(data[5], data[6]);
	if (!map.bounds.has_point(k.post)) return false;
	const auto guard = int64_t(data[3]);
	if (guard) {
		const auto &s = w.squads[size_t(guard - 1)];
		const auto *a = first(guard);
		if (!a || s.team != 0 || s.routed || s.wall_section >= 0 || airborne(*a) ||
				orders[size_t(guard - 1)].stance != 1) return false;
	}
	k.arrows = int64_t(data[0]);
	k.z = data[2];
	k.range = data[4];
	k.retry = int64_t(data[7]);
	k.guard = guard;
	for (int side = 0; side < 2; ++side) {
		k.emitter[side] = keep + vec(side == 0 ? -data[1] : data[1], 0);
		k.ready[side] = 0;
		if (!map.bounds.has_point(k.emitter[side])) return false;
	}
	k.enabled = true;
	return true;
}

// KeepDefense.fire: each battlement picks the nearest living attacker in its archer's reach
// (gap, then lower id) and looses its arrows, or looks again after the retarget period.
bool NativeSiegeSession::Core::keep_fire() {
	auto &k = battlements;
	if (!k.enabled || keep_hp <= 0) return true;
	BattleEvents events(w);
	BattleActor emitter;
	emitter.key = {-1, w.generation};
	emitter.team = 0;
	emitter.def_id = turrets.archer;
	emitter.radius = roster[size_t(turrets.archer)].radius;
	emitter.z = k.z;
	const double reach = w.definitions[size_t(turrets.archer)].reach;
	for (int side = 0; side < 2; ++side) {
		if (w.tick < k.ready[side]) continue;
		emitter.position = k.emitter[side];
		const BattleActor *best = nullptr;
		double distance = reach;
		for (auto j : bodies.query(emitter.position, reach + emitter.radius + max_body_radius, 1)) {
			const auto &b = w.actors[j];
			if (!b.alive || b.team == 0) continue;
			const double gap = double(emitter.position.distance_to(b.position)) - emitter.radius - b.radius;
			if (gap <= distance && (!best || gap < distance || b.key.id < best->key.id)) {
				best = &b;
				distance = gap;
			}
		}
		if (!best) {
			k.ready[side] = w.tick + k.retry;
			continue;
		}
		for (int64_t shot = 0; shot < k.arrows; ++shot)
			if (events.window_shot(emitter, *best) != BattleEvents::APPLIED) return false;
		k.ready[side] = w.tick + w.definitions[size_t(turrets.archer)].attack_interval;
	}
	return true;
}

// KeepDefense.intruder: a standing, grounded attacker squad within reach of the keep, inside
// the curtain ring (SiegeRing.outside) when the fortress has one.
bool NativeSiegeSession::Core::intruder(const BattleSquad &squad, double reach) const {
	if (squad.team == 0 || squad.routed || squad.members.empty()) return false;
	const auto &a = w.actors[size_t(squad.members.front().id - 1)];
	if (!a.alive || airborne(a)) return false;
	return squad.anchor.distance_squared_to(keep) <= reach * reach &&
			!(map.west && curtain::outside(map, squad.anchor));
}

// The squad's present target while it is an intruder; when it looks round, the nearest one.
int64_t NativeSiegeSession::Core::nearest_intruder(const BattleSquad &squad, int64_t best, double reach, bool look) {
	if (best <= 0 || size_t(best) > w.squads.size() || !intruder(w.squads[size_t(best - 1)], reach)) best = -1;
	if (!look) return best;
	double nearest = siege_shadow::inf;
	for (auto j : anchors.query(keep, reach)) {
		const auto &other = w.squads[j];
		if (!intruder(other, reach)) continue;
		const double d = squad.anchor.distance_squared_to(other.anchor);
		if (d < nearest || (d == nearest && best > 0 && other.key.id < best)) {
			best = other.key.id;
			nearest = d;
		}
	}
	return best;
}

// SquadAI._keep_duty: fight the nearest intruder defensively, else return to the post.
void NativeSiegeSession::Core::keep_duty(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	const auto best = nearest_intruder(s, o.target, battlements.range, (w.tick + s.key.id) % battlements.retry == 0);
	o.target = best;
	o.focus = -1;
	o.stance = 1;
	if (best > 0) {
		fight(i, true);
		return;
	}
	s.think_now = false;
	s.thought_pass = s.thought_tick = w.tick;
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const bool arrived = move_anchor(i, battlements.post, a.radius, 1, true);
	o.mode = arrived ? 2 : 0;
}

bool NativeSiegeSession::keep_relief(int64_t generation, const F &data) {
	auto &c = core_;
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || c.keep_aid.enabled) return false;
	return c.configure_relief(data);
}

// [how far the reserve comes from, reach round the keep, retry ticks, percent of the reserve that
// goes to a breached side, answering kinds...].
bool NativeSiegeSession::Core::configure_relief(const F &data) {
	if (data.size() < 4 || !(data[0] >= 0 && data[0] <= 2000) || !(data[1] > 0 && data[1] <= 2000) ||
			!integral(data[2], 1, 1000) || !integral(data[3], 0, 100)) return false;
	keep_aid.range = data[0];
	keep_aid.reach = data[1];
	keep_aid.retry = int64_t(data[2]);
	keep_aid.breach = int64_t(data[3]);
	keep_aid.answers.assign(roster.size(), false);
	for (int64_t i = 4; i < data.size(); ++i) {
		if (!integral(data[i], 0, double(roster.size()) - 1)) return false;
		keep_aid.answers[size_t(data[i])] = true;
	}
	keep_aid.enabled = keep_aid.range > 0;
	return true;
}

// A squad of the reserve: foot soldiers on the ground by the keep, without an order.
bool NativeSiegeSession::Core::idle_reserve(size_t i) const {
	const auto &s = w.squads[i];
	const auto &o = orders[i];
	if (s.team != 0 || s.members.empty() || s.routed || o.active() || !o.next.empty() || s.wall_section >= 0 ||
			o.task > 0 || o.mount >= 0 || o.defender_engine >= 0 || o.tar_job >= 0 || o.repair_job >= 0) return false;
	const auto kind = size_t(w.actors[size_t(s.members.front().id - 1)].def_id);
	return o.relieving || (o.stance && !o.patrol && kind < keep_aid.answers.size() && keep_aid.answers[kind] &&
			s.anchor.distance_squared_to(keep) <= keep_aid.range * keep_aid.range);
}

// The nearest attackers who got into the castle over or through any of its four walls, while
// that part of the reserve which may leave the keep is not all away yet. -1: stay.
int64_t NativeSiegeSession::Core::breach_intruder(size_t index) const {
	if (!keep_aid.breach) return -1;
	int64_t reserve = 0, away = 0;
	for (size_t j = 0; j < w.squads.size(); ++j) {
		if (!idle_reserve(j)) continue;
		++reserve;
		if (j != index && orders[j].relieving && orders[j].at_breach) ++away;
	}
	if (away >= (reserve * keep_aid.breach + 99) / 100) return -1;
	int64_t best = -1;
	double nearest = siege_shadow::inf;
	const auto &from = w.squads[index].anchor;
	for (const auto &foe : w.squads) {
		if (foe.wall_section >= 0 || !intruder(foe, siege_shadow::inf) || foe.anchor.x >= map.x) continue;
		const double d = from.distance_squared_to(foe.anchor);
		if (d >= nearest) continue;
		nearest = d;
		best = foe.key.id;
	}
	return best;
}

// KeepRelief.lead: an idle squad of the reserve fights the intruders at the keep, or, where the
// rules allow it, those who broke in at one of the walls, then walks back to its post. True when it led the squad this tick.
bool NativeSiegeSession::Core::relieve_keep(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	if (!keep_aid.enabled || s.team != 0) return false;
	const bool free = !o.active() && o.next.empty() && s.wall_section < 0 && o.task <= 0 && o.mount < 0 &&
			o.defender_engine < 0 && o.tar_job < 0 && o.repair_job < 0;
	const auto dismiss = [&] {
		o.stance = o.relief_stance;
		o.relieving = o.at_breach = false;
		s.think_now = true;
	};
	if (o.relieving && !free) {
		dismiss();
		return false;
	}
	const bool look = (w.tick + s.key.id) % keep_aid.retry == 0;
	const auto kind = size_t(w.actors[size_t(s.members.front().id - 1)].def_id);
	if (!o.relieving && (!look || !free || !o.stance || o.patrol ||
			kind >= keep_aid.answers.size() || !keep_aid.answers[kind] ||
			s.anchor.distance_squared_to(keep) > keep_aid.range * keep_aid.range)) return false;
	const auto chased = o.relieving && o.at_breach ? o.target : -1;
	auto best = nearest_intruder(s, o.target, keep_aid.reach, look);
	const bool afield = best <= 0;
	if (afield && look) best = breach_intruder(i);
	else if (afield && chased > 0 && size_t(chased) <= w.squads.size() &&
			intruder(w.squads[size_t(chased - 1)], siege_shadow::inf)) best = chased;
	if (best <= 0 && !o.relieving) return false;
	if (!o.relieving) {
		o.relieving = true;
		o.relief_post = s.anchor;
		o.relief_stance = o.stance;
		o.stance = 1;
	}
	o.target = best;
	o.at_breach = afield && best > 0;
	s.think_now = false;
	s.thought_pass = s.thought_tick = w.tick;
	if (best > 0) {
		fight(i, true);
		return true;
	}
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const bool arrived = move_anchor(i, o.relief_post, a.radius, 1, true);
	o.mode = arrived ? 2 : 0;
	if (arrived) dismiss();
	return true;
}

} // namespace blackday
