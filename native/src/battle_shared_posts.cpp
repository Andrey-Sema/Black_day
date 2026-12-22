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

// Places on the wall held by everybody but this squad: four bits a module.
std::vector<uint8_t> NativeSiegeSession::Core::shared_mask(size_t index) const {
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
	return mask;
}

// WallPlaces.plan_modules on the requested module: it first, then the rest of the free run.
bool NativeSiegeSession::Core::free_frontage(size_t index, size_t primary, const std::vector<uint8_t> &mask,
		std::vector<int64_t> &modules, bool retake) const {
	const auto run = curtain::run(map, primary);
	const auto open = [&](size_t id) {
		const auto &part = w.sections[id];
		if (curtain::run(map, id) != run || part.hp <= 0 || part.flammable_gate || (part.captured && !retake) ||
				part.built_over()) return false;
		for (size_t other = 0; other < mask.size(); ++other)
			if (mask[other] && (other == id || curtain::corner_overlap(map, part, w.sections[other]))) return false;
		return true;
	};
	const size_t needed = std::max<size_t>(2, (w.squads[index].members.size() + 3) / 4);
	for (size_t shift = 0; shift < needed && shift <= primary; ++shift) {
		const auto begin = primary - shift;
		if (begin + needed > w.sections.size()) continue;
		size_t n = begin;
		while (n < begin + needed && open(n)) ++n;
		if (n != begin + needed) continue;
		modules.push_back(int64_t(primary));
		for (n = begin; n < begin + needed; ++n)
			if (n != primary) modules.push_back(int64_t(n));
		return true;
	}
	return false;
}

// Free places from the target outwards along one unbroken stretch of the walk, straight or round.
std::vector<int64_t> NativeSiegeSession::Core::fill_seats(size_t index, int64_t target, bool compact,
		const std::vector<uint8_t> &mask) const {
	std::vector<int64_t> seats;
	if (target < 0 || size_t(target) >= w.sections.size()) return seats;
	const auto &s = w.squads[index];
	const auto run = curtain::run(map, size_t(target));
	const auto valid = [&](int64_t id) {
		if (id < 0 || size_t(id) >= w.sections.size() || curtain::run(map, size_t(id)) != run) return false;
		const auto &part = w.sections[size_t(id)];
		return part.hp > 0 && !part.flammable_gate && !part.captured && !part.built_over();
	};
	if (!valid(target)) return seats;
	// RangedWallSlots._joins: a tower of the castle has no places, yet does not part the walk.
	const auto joins = [&](int64_t id) {
		if (id < 0 || size_t(id) >= w.sections.size() || curtain::run(map, size_t(id)) != run) return false;
		const auto &part = w.sections[size_t(id)];
		return part.hp > 0 && !part.flammable_gate && !part.captured && !part.tower_bonus;
	};
	const int64_t north = int64_t(map.front.size()), west = north + int64_t(map.top.size());
	const int64_t origin = run == curtain::EAST ? 0 : run == curtain::NORTH ? north :
			run == curtain::WEST ? west : run == curtain::SOUTH ? west + int64_t(map.back.size()) :
			int64_t(map.pieces()) + 2 * int64_t(run - curtain::FIELD);
	int64_t left = target, right = target;
	while (joins(left - 1)) --left;
	while (joins(right + 1)) ++right;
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
				if (id < left || id > right || w.sections[size_t(id)].closed) continue;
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

// An empty frontage: the places any squad would take (occupy), so a battle where nobody
// shares stays as it was. Crowding a small squad at the parapet loses more men.
std::vector<int64_t> NativeSiegeSession::Core::frontage_seats(std::vector<int64_t> frontage, size_t count) {
	std::vector<int64_t> seats;
	std::sort(frontage.begin(), frontage.end());
	for (size_t n = 0; n < frontage.size(); ++n) {
		const auto used = count / frontage.size() + (n < count % frontage.size() ? 1 : 0);
		for (size_t i = 0; i < used; ++i)
			seats.push_back(frontage[n] * 4 + (used == 2 && i == 1 ? 3 : int64_t(i)));
	}
	return seats;
}

// The module of the seats nearest to the requested one: the squad's section.
int64_t NativeSiegeSession::Core::primary_module(const std::vector<int64_t> &seats, int64_t wanted) {
	auto best = seats.front() / 4;
	for (auto seat : seats)
		if (std::abs(seat / 4 - wanted) < std::abs(best - wanted)) best = seat / 4;
	return best;
}

// A squad shares only the section it was sent to: a free frontage there comes first, then
// places beside the shooters already on it, then the nearest free frontage of the same side
// (as for any squad, also from a gate or a tower), and only on a full side other gaps.
std::vector<int64_t> NativeSiegeSession::Core::shared_seats(size_t index, int64_t target, bool compact) const {
	if (target < 0 || size_t(target) >= w.sections.size()) return {};
	const auto count = w.squads[index].members.size();
	const auto mask = shared_mask(index);
	const auto run = curtain::run(map, size_t(target));
	const bool retake = w.sections[size_t(target)].captured;
	std::vector<int64_t> frontage;
	if (free_frontage(index, size_t(target), mask, frontage, retake)) return frontage_seats(std::move(frontage), count);
	const auto taken = mask[size_t(target)];
	if (compact || (taken && taken != 15)) {
		auto seats = fill_seats(index, target, compact, mask);
		if (compact || !seats.empty()) return seats;
	}
	for (const bool gaps : {false, true}) {
		for (int64_t turn = 0; turn < int64_t(w.sections.size()) * 2; ++turn) {
			const auto id = target + (turn + 1) / 2 * (turn % 2 ? 1 : -1);
			if (id < 0 || size_t(id) >= w.sections.size() || curtain::run(map, size_t(id)) != run) continue;
			if (gaps) {
				auto seats = fill_seats(index, id, false, mask);
				if (!seats.empty()) return seats;
			} else if (free_frontage(index, size_t(id), mask, frontage, retake)) {
				return frontage_seats(std::move(frontage), count);
			}
		}
	}
	return {};
}

bool NativeSiegeSession::Core::deploy_shared_wall(size_t index, const std::vector<int64_t> &seats, int64_t wanted) {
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
	s.wall_section = primary_module(seats, wanted);
	s.wall_modules.push_back(s.wall_section);
	s.shared_wall_slots = true;
	s.facing = curtain::outward(map, curtain::run(map, size_t(s.wall_section)));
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
		unit.z = curtain::deck(map, s.wall_section);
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

// Where a mounted shooter squad can walk without coming down; -1 when it has to share.
// Its own section with an empty corridor means that it already stands nearest.
int64_t NativeSiegeSession::Core::shared_walk(size_t index, int64_t wanted, std::vector<int64_t> *corridor,
		const std::vector<int64_t> *preview) {
	const auto target = wall_walk_plan(index, wanted, corridor, preview);
	if (target != w.squads[index].wall_section) return target;
	return shared_mask(index)[size_t(wanted)] == 15 ? target : -1;
}

bool NativeSiegeSession::Core::shared_to_wall(size_t index, int64_t wanted) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	if (s.wall_section == wanted || std::find(s.wall_modules.begin(), s.wall_modules.end(), wanted)
			!= s.wall_modules.end()) {
		o.mount = -2; // done, as with a completed classic order: wake once, then the usual cadence
		return true;
	}
	if (s.wall_section >= 0) {
		// Along a free walk the squad stays on the wall. It comes down only to fill
		// places next to other shooters or to reach another side of the castle.
		std::vector<int64_t> corridor;
		const auto target = shared_walk(index, wanted, &corridor);
		if (target >= 0) {
			if (corridor.empty()) o.mount = -2;
			else start_wall_walk(index, target, std::move(corridor));
			return true;
		}
	}
	const auto seats = shared_seats(index, wanted, false);
	if (seats.empty()) {
		BattleEvents events(w);
		BattleStructures(events).wall_full(public_section(wanted));
		return true;
	}
	if (s.wall_section >= 0) {
		if (!dismount(s, w.sections[size_t(s.wall_section)])) return false;
		if (s.wall_section >= 0) {
			o.mount = wanted;
			return true;
		}
	}
	const auto primary = size_t(primary_module(seats, wanted));
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto point = curtain::inner_foot(map, w.sections[primary], a.radius + 4.0);
	constexpr double work_reach = 45.0;
	if (s.anchor.distance_to(point) > work_reach) {
		o.mount = wanted;
		move_anchor(index, point, work_reach * 0.6);
		return true;
	}
	return deploy_shared_wall(index, seats, wanted);
}

bool NativeSiegeSession::Core::compact_shared_wall(size_t index) {
	const auto wanted = w.squads[index].wall_section;
	const auto seats = shared_seats(index, wanted, true);
	if (seats.empty()) {
		BattleEvents events(w);
		BattleStructures(events).wall_full(public_section(wanted));
		return true;
	}
	return deploy_shared_wall(index, seats, wanted);
}

} // namespace blackday
