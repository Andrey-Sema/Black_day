#include "native_siege_session.h"
#include "battle_ring.hpp"
#include "battle_events.hpp"
#include "siege_map_io.hpp"

namespace blackday {
using siege_shadow::vec;

bool NativeSiegeSession::Core::walls(const I &hp) {
	const size_t count = map.front.size() + map.top.size() + map.back.size() + map.bottom.size();
	if (count > 2048 || size_t(hp.size()) != count || map.west != !map.back.empty()) return false;
	if (map.west && (map.x - map.rear <= 2 * map.half || map.south - map.north <= 2 * map.half ||
			map.back.size() != map.front.size() || map.top.size() != map.bottom.size())) return false;
	int front_gates = 0, rear_gates = 0;
	latches.resize(count);
	for (size_t i = 0; i < count; ++i) {
		auto &m = curtain::segment(map, i);
		const auto side = curtain::run(map, i);
		if (!m.standing || m.open || hp[int64_t(i)] <= 0 || hp[int64_t(i)] > 1000000) return false;
		if (m.gate) {
			if (side == curtain::EAST) {
				if (front_gates++ == 0) gate = int64_t(i);
			} else if (side == curtain::WEST) ++rear_gates;
			else return false;
		}
		auto &s = w.sections.emplace_back();
		s.key = {int64_t(i), w.generation};
		s.band = vec(m.lo, m.hi);
		s.flammable_gate = m.gate;
		s.front = side == curtain::EAST;
		s.horizontal = side == curtain::NORTH || side == curtain::SOUTH;
		s.center = s.horizontal ? vec(m.middle(), m.line) : vec(m.line, m.middle());
		s.hp = s.max_hp = hp[int64_t(i)];
	}
	return map.west ? front_gates == 2 && rear_gates >= 1 : front_gates == 1;
}

bool NativeSiegeSession::Core::valid_gate(int64_t id) const {
	return id >= 0 && size_t(id) < w.sections.size() && w.sections[size_t(id)].flammable_gate;
}

bool NativeSiegeSession::Core::occupied(const BattleSection &s) const {
	const auto box = curtain::area(map, s);
	for (const auto &a : w.actors) {
		if (!a.alive || a.z != 0) continue;
		if (!s.front) {
			if (box.grow(real_t(a.radius)).has_point(a.position)) return true;
		} else if (std::abs(double(a.position.x) - map.x) < map.half + a.radius &&
				a.position.y + a.radius > s.band.x && a.position.y - a.radius < s.band.y) return true;
	}
	return false;
}

void NativeSiegeSession::Core::operate_gate(int64_t id, bool door, bool opening) {
	auto &s = w.sections[size_t(id)];
	auto &part = curtain::segment(map, size_t(id));
	if (s.hp <= 0 || s.captured || (!opening && part.open && occupied(s))) return;
	auto &latch = latches[size_t(id)];
	(door ? latch.leaves : latch.raised) = opening;
	const bool passable = latch.leaves && latch.raised;
	if (part.open == passable) return;
	++w.passage_revision;
	part.open = s.open_gate = passable;
	if (!s.front) map.rebuild_ring();
}

void NativeSiegeSession::Core::set_standing(BattleSection &s, bool standing) {
	auto &piece = curtain::segment(map, size_t(s.key.id));
	piece.standing = standing;
	piece.open = !standing;
	if (standing && piece.gate) {
		latches[size_t(s.key.id)] = {};
		s.open_gate = false;
	}
	if (!s.front) map.rebuild_ring();
}

bool NativeSiegeSession::Core::at_keep(const BattleActor &a) const {
	return a.z == 0 && !curtain::outside(map, a.position) &&
			((!map.west && a.position.x <= line) || a.position.distance_squared_to(keep) <= zone * zone);
}

// SiegeRing.nearby_wall: last equidistant module wins. The inner face of a
// projecting rear tower stays flush with the rear curtain, even after damage.
BattleSection *NativeSiegeSession::Core::near_wall(godot::Vector2 point, double reach, godot::Vector2 &face) {
	BattleSection *chosen = nullptr;
	double best = reach * reach;
	for (size_t i = map.front.size(); i < w.sections.size(); ++i) {
		auto &s = w.sections[i];
		if (s.hp <= 0 || s.captured || s.open_gate) continue;
		const auto box = curtain::area(map, s);
		const auto candidate = point.clamp(box.position, box.get_end());
		const double d = candidate.distance_squared_to(point);
		if (d <= best) {
			best = d;
			chosen = &s;
			face = candidate;
		}
	}
	return chosen;
}

bool NativeSiegeSession::Core::reserve_pair(BattleSquad &sq, BattleActor &actor, size_t primary) {
	if (actor.radius * 2 > 30 || !(w.definitions[size_t(actor.def_id)].tags & BattleEvents::INFANTRY)) return false;
	auto available = [&](size_t slot) {
		const auto &piece = w.sections[slot];
		if (piece.flammable_gate || piece.hp <= 0 || piece.captured || piece.tower_bonus) return false;
		for (const auto &other : w.squads) {
			for (auto taken : other.wall_modules) {
				if (size_t(taken) == slot || curtain::corner_overlap(map, piece, w.sections[size_t(taken)])) return false;
			}
		}
		return true;
	};
	if (!available(primary)) return false;
	for (int64_t neighbor : {int64_t(primary) + 1, int64_t(primary) - 1}) {
		if (neighbor < 0 || size_t(neighbor) >= w.sections.size() ||
				curtain::run(map, primary) != curtain::run(map, size_t(neighbor)) || !available(size_t(neighbor))) continue;
		sq.wall_modules = {int64_t(primary), neighbor};
		sq.facing = curtain::outward(curtain::run(map, primary));
		sq.anchor = curtain::slot(map, w.sections[std::min(primary, size_t(neighbor))], 0);
		return true;
	}
	return false;
}

// Standalone ring castles use CornerWatch unless the separate campaign
// RingTurrets system owns these windows. They fire after impact and movement.
bool NativeSiegeSession::Core::corner_fire() {
	if (!windows) return true;
	const auto &d = w.definitions.back();
	BattleEvents events(w);
	BattleActor emitter;
	emitter.key = {-1, w.generation};
	emitter.team = 0;
	emitter.def_id = int64_t(roster.size() - 1);
	emitter.radius = roster.back().radius;
	for (int i = 0; i < 4; ++i) {
		if (w.tick < corner_ready[i]) continue;
		const auto corner = vec(i == 0 || i == 3 ? map.x : map.rear, i < 2 ? map.north : map.south);
		const auto joint = corner + vec(0, i < 2 ? 1 : -1);
		corner_ready[i] = w.tick + 10;
		bool manned = false;
		for (const auto &s : w.sections) {
			if (!s.hp || s.captured) continue;
			if (s.front ? (i == 0 || i == 3) && corner.y >= s.band.x && corner.y < s.band.y :
					curtain::area(map, s).has_point(joint)) {
				manned = true;
				break;
			}
		}
		if (!manned) continue;
		const BattleActor *chosen = nullptr;
		double best = d.reach;
		for (auto j : bodies.query(corner, d.reach + emitter.radius + max_radius)) {
			const auto &b = w.actors[j];
			if (!b.alive || !b.team) continue;
			const double gap = double(corner.distance_to(b.position)) - emitter.radius - b.radius;
			if (gap <= best && (!chosen || gap < best || b.key.id < chosen->key.id)) {
				best = gap;
				chosen = &b;
			}
		}
		if (!chosen) continue;
		const auto out = (chosen->position - corner).normalized();
		for (int64_t shot = 0; shot < windows; ++shot) {
			emitter.position = corner + out * real_t(window_reach) + out.orthogonal() * real_t(shot % 3 - 1) * real_t(11);
			emitter.z = corner_z - double(shot % 2) * 14;
			if (events.window_shot(emitter, *chosen) != BattleEvents::APPLIED) return false;
		}
		corner_shot[i] = w.tick;
		corner_ready[i] = w.tick + d.attack_interval;
	}
	return true;
}

} // namespace blackday
