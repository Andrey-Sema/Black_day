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

// KeepDefense._intruder: a standing, grounded attacker squad within the guard's range, inside
// the curtain ring (SiegeRing.outside) when the fortress has one.
bool NativeSiegeSession::Core::keep_intruder(const BattleSquad &squad) const {
	if (squad.team == 0 || squad.routed || squad.members.empty()) return false;
	const auto &a = w.actors[size_t(squad.members.front().id - 1)];
	if (!a.alive || airborne(a)) return false;
	return squad.anchor.distance_squared_to(keep) <= battlements.range * battlements.range &&
			!(map.west && curtain::outside(map, squad.anchor));
}

// SquadAI._keep_duty: fight the nearest intruder defensively, else return to the post.
void NativeSiegeSession::Core::keep_duty(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	int64_t best = o.target;
	if (best <= 0 || size_t(best) > w.squads.size() || !keep_intruder(w.squads[size_t(best - 1)])) best = -1;
	if ((w.tick + s.key.id) % battlements.retry == 0) {
		double nearest = siege_shadow::inf;
		for (auto j : anchors.query(keep, battlements.range)) {
			const auto &other = w.squads[j];
			if (!keep_intruder(other)) continue;
			const double d = s.anchor.distance_squared_to(other.anchor);
			if (d < nearest || (d == nearest && best > 0 && other.key.id < best)) {
				best = other.key.id;
				nearest = d;
			}
		}
	}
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

} // namespace blackday
