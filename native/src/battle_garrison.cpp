#include "native_siege_session.h"
#include "battle_structures.hpp"
#include "battle_ring.hpp"

#include <array>
#include <cmath>
#include <limits>

namespace blackday {

// On either fort layout, mounted squads still have one actor. No positions, chosen
// places or computed results cross the boundary: only the requested reservations.
bool NativeSiegeSession::Core::mount(const F &data) {
	if (data.size() < 3 || (data.size() - 3) % 2 || size_t((data.size() - 3) / 2) > w.squads.size()) return false;
	constexpr int slots = 8;
	if (!(data[0] >= 1 && data[0] <= slots) || data[0] != std::floor(data[0]) || data[1] != slots ||
			!(data[2] >= 0 && data[2] <= 10000)) return false;
	wall_reach = balanced ? data[2] : 0;
	if (data.size() == 3) return true;
	if (!map.solids.empty()) return false;
	struct Lane {
		std::array<int, slots> occupants{};
		std::array<bool, slots> taken{};
	};
	std::vector<Lane> reservations(w.sections.size());
	const int places = int(data[0]);
	for (int64_t offset = 3; offset < data.size(); offset += 2) {
		const double id = data[offset], section = data[offset + 1];
		if (!(id >= 1 && id <= double(w.squads.size())) || std::floor(id) != id ||
				!(section >= 0 && section < double(w.sections.size())) || std::floor(section) != section) return false;
		const auto index = size_t(id) - 1;
		auto &sq = w.squads[index];
		if (sq.members.size() != 1) return false;
		const auto body = size_t(sq.members.front().id - 1);
		auto &actor = w.actors[body];
		const auto &s = w.sections[size_t(section)];
		if (sq.team != 0 || sq.wall_section != -1 || sq.members.size() != 1 ||
				sq.members[0] != actor.key || !actor.alive || s.hp <= 0 || s.captured || s.tower_bonus) return false;
		if (map.west) {
			const auto previous = sq.anchor;
			if (!reserve_pair(sq, actor, size_t(section))) return false;
			bodies.move(actor.position, sq.anchor, body);
			anchors.move(previous, sq.anchor, index);
			sq.wall_section = s.key.id;
			sq.previous = sq.anchor;
			sq.think_now = true;
			actor.z = map.height;
			actor.target_id = -1;
			actor.position = motion[body].previous = sq.anchor;
			++w.occupancy_revision;
			continue;
		}
		auto &lane = reservations[size_t(section)];
		const double height = double(s.band.y) - s.band.x;
		if (height <= 0) return false;
		const double width = height / places;
		// WallPlaces._pick_legacy: fewest reservations, then nearest, then earlier.
		int place = 0;
		double best = std::numeric_limits<double>::infinity();
		for (int p = 0; p < places; ++p) {
			const auto center = real_t(s.band.x + width * (p + 0.5));
			const auto distance = std::abs(double(center) - sq.anchor.y);
			if (lane.occupants[p] < lane.occupants[place] ||
					(lane.occupants[p] == lane.occupants[place] && distance < best)) {
				place = p;
				best = distance;
			}
		}
		// FieldWorks.free_rampart_slots: preserve physical slot order even after
		// spilling into an adjacent place. Raise the whole squad in one operation.
		int seat = -1;
		godot::Vector2 point;
		for (int k = 0; k < slots; ++k) {
			if (lane.taken[k]) continue;
			const auto candidate = siege_shadow::vec(map.x + map.half * (0.5 - k / 4),
					s.band.x + height / 4 * (0.5 + k % 4));
			const bool preferred = int(std::floor((double(candidate.y) - s.band.x) / width)) == place;
			if (seat < 0 || preferred) {
				point = candidate;
				seat = k;
			}
			if (preferred) break;
		}
		if (seat < 0) return false;
		lane.taken[seat] = true;
		++lane.occupants[place];
		bodies.move(actor.position, point, body);
		anchors.move(sq.anchor, point, index);
		sq.wall_section = s.key.id;
		sq.anchor = sq.previous = point;
		sq.think_now = true;
		sq.facing = godot::Vector2(1, 0);
		actor.z = map.height;
		actor.target_id = -1;
		actor.position = motion[body].previous = point;
		++w.occupancy_revision;
	}
	return true;
}

bool NativeSiegeSession::Core::dismount(BattleSquad &sq, BattleSection &section) {
	if (sq.team != 0 || sq.members.size() != 1 || sq.key.id < 1 ||
			size_t(sq.key.id) > w.squads.size() || sq.wall_section != section.key.id) return false;
	const auto index = size_t(sq.key.id - 1);
	const auto body = size_t(sq.members.front().id - 1);
	auto &actor = w.actors[body];
	const auto original = actor.position, anchor = sq.anchor;
	formation::Landing q;
	q.radius = actor.radius;
	q.courtyard = map.bounds;
	q.courtyard.size.x = real_t(map.x - map.half - map.bounds.position.x);
	q.preferred = section.center - siege_shadow::vec(map.half + actor.radius + 18.0, 0);
	if (map.west) {
		q.courtyard = siege_shadow::rect(map.rear + map.half, map.north + map.half,
				map.x - map.rear - 2 * map.half, map.south - map.north - 2 * map.half);
		const auto side = curtain::run(map, size_t(section.key.id));
		q.preferred = section.center - curtain::outward(side) * real_t(map.half + actor.radius + 18.0);
		if (side == curtain::WEST) q.preferred.x = real_t(map.rear + map.half + actor.radius + 18.0);
	}
	auto clear = [&](godot::Vector2 point) {
		// Breaches are rare. Avoid overwriting a borrowed grid-query result when
		// the collapse is itself triggered inside a target/impact iteration.
		for (const auto &other : w.actors) {
			if (!other.alive || other.squad_id == sq.key.id || other.z > 0) continue;
			const double gap = actor.radius + other.radius;
			if (other.position.distance_squared_to(point) < gap * gap) return false;
		}
		return true;
	};
	auto relocate = [&](BattleActor &moved) {
		if (&moved != &actor) return false;
		bodies.move(original, moved.position, body);
		anchors.move(anchor, sq.anchor, index);
		motion[body].previous = moved.position;
		return true;
	};
	BattleEvents events(w);
	return BattleStructures(events).dismount(sq, section, map, q, 1, godot::Vector2(0, 1),
			0.0, clear, relocate);
}

} // namespace blackday
