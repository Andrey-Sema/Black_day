#include "native_siege_session.h"
#include "battle_events.hpp"

namespace blackday {

// SimWorld.step: after impacts, before velocity, siege equipment and death
// removal. Actor slots survive deaths; body IDs, not slot order, break ties.
bool NativeSiegeSession::Core::separate() {
	using Vec = godot::Vector2;
	const auto count = int64_t(w.actors.size());
	if (motion.size() != w.actors.size()) return false;
	if (!count) return true;
	auto position = [&](int64_t i) { return w.actors[size_t(i)].position; };
	auto body_radius = [&](int64_t i) { return w.actors[size_t(i)].radius; };
	auto flies = [&](const BattleActor &a) { return w.definitions[size_t(a.def_id)].tags & BattleEvents::FLYER; };
	auto height = [&](int64_t i) {
		const auto &a = w.actors[size_t(i)];
		return flies(a) ? -a.z - 1.0 : a.z;
	};
	auto id = [&](int64_t i) { return w.actors[size_t(i)].key.id; };
	auto flags = [&](int64_t i) -> uint8_t {
		const auto &a = w.actors[size_t(i)];
		if (!a.alive) return 0;
		uint8_t f = separation::kAlive;
		if (a.still_ticks >= 2) f |= separation::kSettled;
		else if ((a.key.id & 1) == (w.tick & 1)) f |= separation::kLooks;
		if (motion[size_t(i)].squeezing) f |= separation::kSlips;
		return f;
	};
	auto serial = [count](const auto &solve, auto &touching, const auto &, size_t) {
		solve(0, count, touching);
	};
	pushes.resize(w.actors.size());
	if (!push_scratch.find(count, position, body_radius, height, id, flags, max_body_radius, 1.5, 8,
				pushes.data(), serial)) return false;

	for (size_t i = 0; i < w.actors.size(); ++i) {
		auto &a = w.actors[i];
		if (!a.alive) continue;
		auto &m = motion[i];
		const auto share = pushes[i] / real_t(4);
		m.shoved = share + m.carry;
		m.carry = m.later + share;
		m.later = m.last + share;
		m.last = share;
		if (m.shoved == Vec()) continue;
		auto &s = w.squads[size_t(a.squad_id - 1)];
		const auto from = a.position;
		const auto to = (from + m.shoved).clamp(w.combat.field_min, w.combat.field_max);
		// The only elevated units admitted by this owner have a fixed rampart slot.
		if (a.z > 0 && s.wall_section >= 0) continue;
		auto moved = flies(a) ? to : map.slide(from, map.step(from, to, a.radius), a.radius);
		if (!flies(a) && a.z <= 0) moved = water.step(from, moved, a.radius);
		if (moved == from) continue;
		if (a.still_ticks > 0) s.settled = false;
		a.position = moved;
		bodies.move(from, moved, i);
	}
	return true;
}

} // namespace blackday
