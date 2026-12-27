#include "native_siege_session.h"
#include "battle_events.hpp"

namespace blackday {

// CrowdSqueeze.update: once per ten ticks, before deciding and turning.
// A jam behind a friendly body is distinct from a wall on the way to a slot.
// Re-evaluate even after a dismount; a foe ends the grace period immediately.
void NativeSiegeSession::Core::squeeze(size_t i) {
	const auto &s = w.squads[i];
	if ((w.tick + s.key.id) % 10) return;
	auto &o = orders[i];
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto &d = roster[size_t(a.def_id)];
	bool unsafe = s.team != (defense.active ? 0 : 1) || airborne(a) || s.wall_section >= 0;
	if (!unsafe) {
		for (auto j : anchors.query(s.anchor, 261, 1-int(s.team))) {
			const auto &other = w.squads[j];
			if (other.team != s.team && !other.members.empty() && !other.routed &&
					other.anchor.distance_squared_to(s.anchor) <= 260 * 260) {
				unsafe = true;
				break;
			}
		}
	}
	// Two men shoulder to shoulder in an open gateway hold each other there: his slot beyond
	// the wall is no reason to call him stopped by it.
	const auto gateway = [&](godot::Vector2 at, double radius) {
		return std::any_of(map.front.begin(), map.front.end(), [&](const auto &part) {
			const auto band = part.band(map.opening);
			return part.open && double(band.y) - band.x > radius * 2 && at.y >= band.x && at.y <= band.y &&
					std::abs(double(at.x) - part.line) <= map.half + radius * 4;
		});
	};
	bool jam = false, gathered = true;
	for (size_t n = 0; !unsafe && n < s.members.size(); ++n) {
		const size_t j = size_t(s.members[n].id - 1);
		const auto &b = w.actors[j];
		unsafe = b.engaged_ticks > 0;
		if (b.withdrawing || !b.alive) continue;
		const auto spot = slot(s, d, o.files, n);
		const auto toward = spot - b.position;
		if (toward.length_squared() >= 24 * 24) gathered = false;
		if (toward.length_squared() < 70 * 70) continue;
		if ((b.position.x < map.x) == (spot.x < map.x)) jam |= motion[j].shoved.dot(toward) < 0;
		else jam |= motion[j].shoved.length_squared() > 0.25 && gateway(b.position, b.radius);
	}
	if (unsafe) {
		if (o.squeezing) o.squeeze_rest = w.tick;
		o.squeezing = false;
		o.squeezed = 0;
	} else if (o.squeezing) {
		if (w.tick >= o.squeeze_rest - 120 || gathered) o.squeezing = false;
	} else if (w.tick < o.squeeze_rest || !jam) {
		o.squeezed = 0;
	} else if ((o.squeezed += 10) >= 40) {
		o.squeezed = 0;
		o.squeezing = true;
		o.squeeze_rest = w.tick + 260;
	}
	for (const auto &key : s.members) motion[size_t(key.id - 1)].squeezing = o.squeezing;
}

// SimWorld.step: after impacts, before velocity, siege equipment and death
// removal. Actor slots survive deaths; body IDs, not slot order, break ties.
bool NativeSiegeSession::Core::separate() {
	using Vec = godot::Vector2;
	const auto count = int64_t(w.actors.size());
	if (motion.size() != w.actors.size()) return BD_NO;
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
		const auto group = size_t(a.squad_id - 1);
		const auto &o = orders[group];
		if (a.def_id == defense.evacuation.type || motion[size_t(i)].squeezing || (w.squads[group].spirit.role == BattleSpirit::CAPTAIN &&
				(o.marching || o.mode == 4))) f |= separation::kSlips;
		return f;
	};
	auto serial = [count](const auto &solve, auto &touching, const auto &, size_t) {
		solve(0, count, touching);
	};
	pushes.resize(w.actors.size());
	if (!push_scratch.find(count, position, body_radius, height, id, flags, max_body_radius, 1.5, 8,
				pushes.data(), serial)) return BD_NO;

	for (size_t i = 0; i < w.actors.size(); ++i) {
		auto &a = w.actors[i];
		auto &m = motion[i];
		if (!a.alive) {
			// _apply_pushes still applies a stored push on the tick of death,
			// before compact. Its final position can anchor the squad's line.
			if (m.carry == Vec()) continue;
			const auto &members = w.squads[size_t(a.squad_id-1)].members;
			if (std::none_of(members.begin(),members.end(),[&](BattleKey key) { return key.id == a.key.id; })) continue;
		}
		const auto share = pushes[i] / real_t(4);
		m.shoved = share + m.carry;
		m.carry = m.later + share;
		m.later = m.last + share;
		m.last = share;
		if (m.shoved == Vec()) continue;
		auto &s = w.squads[size_t(a.squad_id - 1)];
		const auto from = a.position;
		const auto to = (from + m.shoved).clamp(w.combat.field_min, w.combat.field_max);
		// Only defenders have fixed slots. Climbers share the standing walk.
		const bool high = a.z > 0 && s.wall_section >= 0;
		if (high && (s.team == 0 || !s.wall_modules.empty())) continue;
		auto moved = high ? map.walk(a.position, to, a.radius) : ((flies(a) || orders[size_t(a.squad_id-1)].tunnel_open) ? to : map.slide(from, map.step(from, to, a.radius), a.radius));
		if (!flies(a) && a.z <= 0) moved = water.step(from, moved, a.radius);
		if (moved == from) continue;
		if (a.still_ticks > 0) s.settled = false;
		a.position = moved;
		bodies.move(from, moved, i);
	}
	return true;
}

} // namespace blackday
