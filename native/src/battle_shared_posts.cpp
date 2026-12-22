#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include "battle_structures.hpp"

#include <algorithm>
#include <array>
#include <cmath>

namespace blackday {

bool NativeSiegeSession::Core::shared_shooter(const BattleSquad &s, const BattleActor &a) const {
	const auto tags = w.definitions[size_t(a.def_id)].tags;
	return shared_posts && !s.team && !map.back.empty() && a.radius <= 15 &&
			(tags & BattleEvents::RANGED) && (tags & BattleEvents::INFANTRY) &&
			!(tags & (BattleEvents::FLYER | BattleEvents::CAVALRY));
}

std::vector<int64_t> NativeSiegeSession::Core::shared_seats(size_t index, int64_t target, bool compact) const {
	std::vector<int64_t> seats;
	if (target < 0 || size_t(target) >= w.sections.size()) return seats;
	const auto &s = w.squads[index];
	const auto run = curtain::run(map, size_t(target));
	const auto valid = [&](int64_t id) {
		if (id < 0 || size_t(id) >= w.sections.size() || curtain::run(map, size_t(id)) != run) return false;
		const auto &part = w.sections[size_t(id)];
		const auto &home = w.sections[size_t(target)];
		return part.hp > 0 && !part.flammable_gate && !part.captured && !part.tower_bonus &&
				std::abs((home.center - part.center).dot(curtain::outward(run))) < 0.00001;
	};
	if (!valid(target)) return seats;
	const int64_t north = int64_t(map.front.size()), west = north + int64_t(map.top.size());
	const int64_t origin = run == curtain::EAST ? 0 : run == curtain::NORTH ? north :
			run == curtain::WEST ? west : west + int64_t(map.back.size());
	int64_t left = target, right = target;
	while (valid(left - 1)) --left;
	while (valid(right + 1)) ++right;
	std::vector<uint8_t> mask(w.sections.size());
	for (size_t i = 0; i < w.squads.size(); ++i) {
		const auto &other = w.squads[i];
		if (i == index || other.members.empty() || other.wall_section < 0) continue;
		if (!other.shared_wall_slots || !other.wall_walk_path.empty()) {
			mask[size_t(other.wall_section)] = 15;
			for (auto part : other.wall_modules) mask[size_t(part)] = 15;
			for (auto part : other.wall_walk_path) mask[size_t(part)] = 15;
			continue;
		}
		for (auto part : other.wall_modules) {
			for (int n = 0; n < 4; ++n) {
				const auto spot = curtain::slot(map, w.sections[size_t(part)], n);
				for (auto key : other.members) {
					const auto &body = w.actors[size_t(key.id - 1)];
					if (body.alive && body.position == spot) mask[size_t(part)] |= uint8_t(1 << n);
				}
			}
		}
	}
	const auto free = [&](int64_t module, int slot) {
		if (mask[size_t(module)] & (1 << slot)) return false;
		const auto spot = curtain::slot(map, w.sections[size_t(module)], slot);
		for (size_t id = 0; id < mask.size(); ++id) {
			if (!mask[id] || curtain::run(map, id) == run) continue;
			for (int old = 0; old < 4; ++old) {
				if ((mask[id] & (1 << old)) &&
						spot.distance_squared_to(curtain::slot(map, w.sections[id], old)) < 30 * 30) return false;
			}
		}
		return true;
	};
	const int64_t home = (target - origin) / 2;
	const int64_t turns = compact ? 1 : 2 * ((right - origin) / 2 - (left - origin) / 2 + 1);
	for (int64_t t = 0; t < turns; ++t) {
		const auto first = origin + 2 * (home + (t + 1) / 2 * (t % 2 ? 1 : -1));
		std::array<int64_t, 2> pair{first, first + 1};
		if (!t && target == first + 1) std::swap(pair[0], pair[1]);
		for (int rank = 0; rank < 2; ++rank) {
			for (auto id : pair) {
				if (id < left || id > right) continue;
				for (int file = 0; file < 2; ++file) {
					const auto local = 2 * rank + file;
					if (!free(id, local)) continue;
					seats.push_back(id * 4 + local);
					if (seats.size() == s.members.size()) return seats;
				}
			}
		}
	}
	return {};
}

bool NativeSiegeSession::Core::deploy_shared_wall(size_t index, const std::vector<int64_t> &seats) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	if (s.members.empty() || s.members.size() != seats.size()) return false;
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto &d = roster[size_t(a.def_id)];
	o.wall_files = 4;
	o.wall_place = 0;
	o.wall_spacing = std::min(d.spacing, a.radius * wall_ratio);
	o.mount = -1;
	o.marching = o.direct = o.retreat = o.seeking = false;
	o.focus = o.target = -1;
	o.detour = 0;
	o.progress = {};
	s.wall_modules.clear();
	s.wall_walk_path.clear();
	s.wall_section = seats.front() / 4;
	s.shared_wall_slots = true;
	s.facing = curtain::outward(curtain::run(map, size_t(s.wall_section)));
	godot::Vector2 middle;
	for (size_t i = 0; i < seats.size(); ++i) {
		const auto id = seats[i] / 4;
		if (std::find(s.wall_modules.begin(), s.wall_modules.end(), id) == s.wall_modules.end())
			s.wall_modules.push_back(id);
		const auto spot = curtain::slot(map, w.sections[size_t(id)], int(seats[i] % 4));
		const auto body = size_t(s.members[i].id - 1);
		auto &unit = w.actors[body];
		if (!unit.alive) return false;
		bodies.move(unit.position, spot, body);
		unit.position = motion[body].previous = spot;
		unit.z = map.height;
		unit.target_id = -1;
		middle += spot;
	}
	middle /= real_t(seats.size());
	anchors.move(s.anchor, middle, index);
	s.anchor = s.previous = middle;
	s.wall_since = w.tick;
	s.think_now = true;
	++w.occupancy_revision;
	return true;
}

bool NativeSiegeSession::Core::shared_to_wall(size_t index, int64_t wanted) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	if (s.wall_section == wanted || std::find(s.wall_modules.begin(), s.wall_modules.end(), wanted)
			!= s.wall_modules.end()) return true;
	const auto seats = shared_seats(index, wanted, false);
	if (seats.empty()) {
		BattleEvents events(w);
		BattleStructures(events).wall_full(wanted);
		return true;
	}
	if (s.wall_section >= 0) {
		if (!dismount(s, w.sections[size_t(s.wall_section)])) return false;
		if (s.wall_section >= 0) {
			o.mount = wanted;
			return true;
		}
	}
	const auto primary = size_t(seats.front() / 4);
	const auto run = curtain::run(map, primary);
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	auto point = w.sections[primary].center - curtain::outward(run) * real_t(map.half + a.radius + 4.0);
	if (run == curtain::WEST) point.x = real_t(map.rear + map.half + a.radius + 4.0);
	constexpr double work_reach = 45.0;
	if (s.anchor.distance_to(point) > work_reach) {
		o.mount = wanted;
		move_anchor(index, point, work_reach * 0.6);
		return true;
	}
	return deploy_shared_wall(index, seats);
}

bool NativeSiegeSession::Core::compact_shared_wall(size_t index) {
	const auto wanted = w.squads[index].wall_section;
	const auto seats = shared_seats(index, wanted, true);
	if (seats.empty()) {
		BattleEvents events(w);
		BattleStructures(events).wall_full(wanted);
		return true;
	}
	return deploy_shared_wall(index, seats);
}

} // namespace blackday
