#include "native_siege_session.h"
#include "battle_ring.hpp"
#include "battle_structures.hpp"
#include "battle_events.hpp"
#include "siege_map_io.hpp"

namespace blackday {
using siege_shadow::vec;

bool NativeSiegeSession::Core::walls(const I &hp, bool inherited) {
	const size_t count = map.front.size() + map.top.size() + map.back.size() + map.bottom.size();
	if (count > size_t(MAX_WALLS) || size_t(hp.size()) != count * (inherited ? 2 : 1) || (map.west && map.back.empty())) return BD_NO;
	if (!map.back.empty() && (map.x - map.rear <= 2 * map.half || map.south - map.north <= 2 * map.half ||
			map.back.size() != map.front.size() || map.top.size() != map.bottom.size())) return BD_NO;
	int front_gates = 0, rear_gates = 0;
	latches.resize(count);
	for (size_t i = 0; i < count; ++i) {
		auto &m = curtain::segment(map, i);
		const auto side = curtain::run(map, i);
		const auto health = hp[int64_t(i)];
		const auto capacity = inherited ? hp[int64_t(count+i)] : health;
		const bool sortie_gate = defense.sortie.enabled && int64_t(i) == defense.rules.gate;
		if (sortie_gate && (side != curtain::EAST || !m.gate || !health)) return BD_NO;
		// A standing front gate may come in open: a sortie gate, or leaves the traitors' incident
		// broke yesterday (SiegeIncidents.gate_broken), which stay open with the grate raised.
		const bool left_open = m.gate && health > 0 && m.open && side == curtain::EAST;
		if (health < 0 || health > capacity || capacity <= 0 || capacity > 1000000 ||
				m.standing != (health > 0) || (m.open != (health == 0 || sortie_gate) && !left_open)) return BD_NO;
		if (m.gate) {
			if (side == curtain::EAST) {
				if (front_gates++ == 0) gate = int64_t(i);
			} else if (side == curtain::WEST) ++rear_gates;
			else if (!map.west) return BD_NO; // CastleShape.side_gate: no towers of its own
		}
		auto &s = w.sections.emplace_back();
		s.key = {int64_t(i), w.generation};
		s.band = vec(m.lo, m.hi);
		s.deep = m.deep;
		s.flammable_gate = m.gate;
		s.closed = curtain::closed(map, i);
		s.bare = curtain::bare(map, i);
		if (sortie_gate || left_open) s.open_gate = latches[i].leaves = true;
		s.front = side == curtain::EAST;
		s.horizontal = side == curtain::NORTH || side == curtain::SOUTH;
		s.center = s.horizontal ? vec(m.middle(), m.line) : vec(m.line, m.middle());
		s.hp = health;
		s.max_hp = capacity;
	}
	// Four corner towers and two to every gatehouse.
	if (map.west) defense.fixed_towers = 4 + 2 * size_t(front_gates+rear_gates);
	if (defense.sortie.enabled) {
		// How many gates the rear has is the castle's own affair (CastleShape).
		const bool ford = defense.evacuation.beasts;
		const bool paired = water.coastal_river() || defense.crossroads;
		if (front_gates != 2 || rear_gates < 1 || gate != defense.rules.gate ||
				((ford || paired) && gate != water.primary_gate())) return BD_NO;
	}
	if (defense.veteran.enabled || (!defense.sortie.enabled && defense.field_front())) {
		if (front_gates != 2 || rear_gates < 1 || gate != defense.rules.gate) return BD_NO;
	}
	if (!map.west && water.river()) {
		gate = water.primary_gate();
		return front_gates == 2 && valid_gate(gate);
	}
	return !map.back.empty() ? front_gates == 2 && (!map.west || rear_gates >= 1) : front_gates == 1;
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
	return BD_NO;
}

bool NativeSiegeSession::Core::gate_change(int64_t id, bool door, bool opening, Latch &latch, bool *blocked) const {
	const auto &s = w.sections[size_t(id)];
	if (s.hp <= 0 || s.captured) return BD_NO;
	if (!opening && latch.leaves && latch.raised && occupied(s)) {
		if (blocked) *blocked = true;
		return BD_NO;
	}
	(door ? latch.leaves : latch.raised) = opening;
	return true;
}

void NativeSiegeSession::Core::preview_gate(const I &command, siege_shadow::Map &preview) const {
	const auto op = command[0], id = command[1];
	auto latch = latches[size_t(id)];
	if (gate_change(id,op==OPEN || op==CLOSE,op==OPEN || op==RAISE,latch)) {
		curtain::segment(preview,size_t(id)).open = latch.leaves && latch.raised;
		if (size_t(id)>=preview.front.size()) preview.rebuild_ring();
	}
}

void NativeSiegeSession::Core::operate_gate(int64_t id, bool door, bool opening) {
	auto &latch = latches[size_t(id)];
	bool blocked = false;
	if (!gate_change(id, door, opening, latch, &blocked)) {
		if (blocked && defense.active) {
			BattleEvents events(w);
			BattleStructures(events).gate_occupied(id);
		}
		return;
	}
	auto &s = w.sections[size_t(id)];
	auto &part = curtain::segment(map, size_t(id));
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
	// Two pixels of slack in both quick checks: the exact distance still decides near the edge.
	const double far = std::abs(reach) + 2;
	const size_t first = map.front.size(), count = w.sections.size();
	if (wall_groups_of != count) { // the pieces stand where they were built; only their state changes
		wall_groups.clear();
		for (size_t i = first; i < count; ++i) {
			const auto box = curtain::area(map, w.sections[i]);
			if ((i - first) % siege_shadow::Map::GROUP == 0) wall_groups.push_back(box);
			else wall_groups.back() = wall_groups.back().merge(box);
		}
		wall_groups_of = count;
	}
	for (size_t g = 0; g < wall_groups.size(); ++g) {
		const auto &hull = wall_groups[g];
		if (hull.position.x > point.x + far || hull.position.y > point.y + far ||
				double(hull.position.x) + hull.size.x < point.x - far || double(hull.position.y) + hull.size.y < point.y - far) continue;
		const size_t begin = first + g * siege_shadow::Map::GROUP;
		for (size_t i = begin; i < std::min(count, begin + siege_shadow::Map::GROUP); ++i) {
			auto &s = w.sections[i];
			if (s.field || s.hp <= 0 || s.captured || s.open_gate) continue;
			const auto box = curtain::area(map, s);
			const auto candidate = point.clamp(box.position, box.get_end());
			const double d = candidate.distance_squared_to(point);
			if (d <= best) {
				best = d;
				chosen = &s;
				face = candidate;
			}
		}
	}
	return chosen;
}

bool NativeSiegeSession::Core::wall_reservation_free(size_t slot, const BattleSquad *except,
		const std::vector<int64_t> *preview) const {
	const auto &piece = w.sections[slot];
	const auto overlaps = [&](int64_t taken) {
		return size_t(taken) == slot || curtain::corner_overlap(map,piece,w.sections[size_t(taken)]);
	};
	if (preview && std::any_of(preview->begin(),preview->end(),overlaps)) return BD_NO;
	for (const auto &other : w.squads) {
		if (&other == except || other.members.empty() || other.wall_section < 0) continue;
		if (std::any_of(other.wall_modules.begin(),other.wall_modules.end(),overlaps)) return BD_NO;
		// Only Raven owns live transfers. Existing static reservations
		// and non-Raven admission retain their old behavior.
		if ((defense.commanded || shared_posts) && !map.back.empty() && (overlaps(other.wall_section) ||
				std::any_of(other.wall_walk_path.begin(),other.wall_walk_path.end(),overlaps))) return BD_NO;
	}
	return true;
}

bool NativeSiegeSession::Core::reserve_modules(BattleSquad &sq, BattleActor &actor, size_t primary,
		bool commit, bool exempt_self, const std::vector<int64_t> *preview, bool retake) {
	if (actor.radius * 2 > 30 || !(w.definitions[size_t(actor.def_id)].tags & BattleEvents::INFANTRY)) return BD_NO;
	auto available = [&](size_t slot) {
		const auto &piece = w.sections[slot];
		if (piece.flammable_gate || piece.hp <= 0 || (piece.captured && !(sq.team == 0 ? retake : w.sections[primary].captured)) || piece.built_over()) return false;
		return wall_reservation_free(slot,exempt_self ? &sq : nullptr,preview);
	};
	if (!available(primary)) return BD_NO;
	const size_t needed = std::max<size_t>(2, (sq.members.size() + 3) / 4);
	// Primary first, then the rest of a contiguous run in map order. Try
	// extending forward before shifting the span one module toward the start.
	for (size_t shift = 0; shift < needed && shift <= primary; ++shift) {
		const auto begin = primary - shift;
		if (begin + needed > w.sections.size()) continue;
		size_t n = begin;
		for (; n < begin + needed; ++n) {
			if (n == primary) continue;
			if (curtain::run(map, n) != curtain::run(map, primary) || !available(n)) break;
		}
		if (n != begin + needed) continue;
		if (!commit) return true; // Preview without copying a squad or allocating a reservation.
		sq.wall_modules.clear();
		sq.wall_modules.reserve(needed);
		sq.wall_modules.push_back(int64_t(primary));
		for (n = begin; n < begin + needed; ++n)
			if (n != primary) sq.wall_modules.push_back(int64_t(n));
		sq.facing = curtain::outward(map, curtain::run(map, primary)) * (sq.team == 0 ? 1.0f : -1.0f);
		return true;
	}
	return BD_NO;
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
		for (auto j : bodies.query(corner, d.reach + emitter.radius + max_radius, 1)) {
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
			if (events.window_shot(emitter, *chosen) != BattleEvents::APPLIED) return BD_NO;
		}
		corner_shot[i] = w.tick;
		corner_ready[i] = w.tick + d.attack_interval;
	}
	return true;
}

} // namespace blackday
