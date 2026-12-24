#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include "battle_structures.hpp"

#include <algorithm>
#include <cmath>

// The defenders' own walls before the castle. Each standing wall adds two wall-walk modules
// after the ring's sections, so every rule that seats, moves or lands a garrison reads them
// like the curtain. The game knows the modules by FieldRamparts numbers (public ids).
namespace blackday {
namespace {
using siege_shadow::rect;
using siege_shadow::vec;
constexpr int64_t PUBLIC_BASE = 100000;
constexpr int64_t MODULES = 2;
constexpr int64_t HEADER = 7;
constexpr int64_t ROW = 9;
constexpr double SEALED_GAP = 16;
} // namespace

int64_t NativeSiegeSession::Core::public_section(int64_t id) const {
	const auto ring = int64_t(map.pieces());
	if (id < ring) return id;
	return PUBLIC_BASE + ramparts.walls[size_t((id - ring) / MODULES)].id * MODULES + (id - ring) % MODULES;
}

int64_t NativeSiegeSession::Core::dense_section(int64_t id) const {
	const auto ring = int64_t(map.pieces());
	if (id < PUBLIC_BASE) return id < ring ? id : -1;
	for (size_t i = 0; i < ramparts.walls.size(); ++i) {
		const auto first = PUBLIC_BASE + ramparts.walls[i].id * MODULES;
		if (id >= first && id < first + MODULES) return ring + int64_t(i) * MODULES + id - first;
	}
	return -1;
}

// Header: format, deck height, half the walk's thickness, soldiers' share of damage, rams a
// wave may hire against the walls, walls per ram, the Shield Break flag. Then one row a wall:
// id, health, full health, level, runs across, centre x and y, outward x and y.
bool NativeSiegeSession::Core::load_field_walls(const F &data) {
	if (data.is_empty()) return map.walls.empty();
	const auto *p = data.ptr();
	if (data.size() <= HEADER || (data.size() - HEADER) % ROW || p[0] != 1 || !defense.active) return BD_NO;
	for (int64_t i = 0; i < data.size(); ++i)
		if (!(std::abs(p[i]) <= 1e6)) return BD_NO;
	const auto count = size_t((data.size() - HEADER) / ROW);
	if (count != map.walls.size() || count > size_t(MAX_WALLS) || p[1] <= 0 || p[2] <= 0 || p[3] < 0 || p[3] > 10 ||
			p[4] < 0 || p[4] > 6 || p[5] < 1 || (p[6] != 0 && p[6] != 1)) return BD_NO;
	for (int i : {4, 5}) if (p[i] != std::floor(p[i])) return BD_NO;
	map.field_height = p[1];
	map.field_half = p[2];
	ramparts.strike = p[3];
	defense.breaker_engines = int64_t(p[4]);
	defense.walls_per_breaker = int64_t(p[5]);
	ramparts.shield_break = p[6] != 0;
	for (size_t i = 0; i < count; ++i) {
		const auto *row = p + HEADER + ROW * int64_t(i);
		const auto &box = map.walls[i];
		const bool across = row[4] == 1;
		const auto out = vec(row[7], row[8]);
		for (int k : {0, 1, 2, 3, 4}) if (row[k] != std::floor(row[k])) return BD_NO;
		if (row[0] < 1 || (i && row[0] <= double(ramparts.walls.back().id)) || row[1] < 1 || row[1] > row[2] ||
				(row[4] != 0 && !across) || !box.get_center().is_equal_approx(vec(row[5], row[6])) ||
				out.length_squared() != 1 || (across ? out.x : out.y) != 0 ||
				!map.bounds.encloses(box)) return BD_NO;
		const double middle_x = box.get_center().x;
		ramparts.shield = ramparts.shield || middle_x >= map.x || (map.west && middle_x <= map.rear);
		ramparts.walls.push_back({int64_t(row[0]), int64_t(row[3]), w.sections.size(), box});
		const double start = across ? box.position.x : box.position.y;
		const double length = across ? box.size.x : box.size.y;
		for (int64_t k = 0; k < MODULES; ++k) {
			const double lo = start + length * double(k) / double(MODULES), hi = lo + length / double(MODULES);
			const double middle = (lo + hi) * 0.5;
			map.field.push_back({out, across});
			auto &s = w.sections.emplace_back();
			s.key = {int64_t(w.sections.size()) - 1, w.generation};
			s.band = vec(lo, hi);
			s.front = false;
			s.field = true;
			s.horizontal = across;
			s.center = across ? vec(middle, row[6]) : vec(row[5], middle);
			s.hp = int64_t(row[1]);
			s.max_hp = int64_t(row[2]);
		}
	}
	return true;
}

// FieldWorks.solids and FortificationJoints.merge_obstructions: walls in the order they were
// built, then the castle's turrets. Works a body cannot pass between are one obstruction.
void NativeSiegeSession::Core::merge_works(std::vector<godot::Rect2> &rects) {
	bool joined = true;
	while (joined) {
		joined = false;
		for (size_t i = 0; i < rects.size() && !joined; ++i) {
			for (size_t j = i + 1; j < rects.size(); ++j) {
				if (!rects[i].grow(real_t(SEALED_GAP)).intersects(rects[j])) continue;
				rects[i] = rects[i].merge(rects[j]);
				rects.erase(rects.begin() + int64_t(j));
				joined = true;
				break;
			}
		}
	}
}

// Damages the first standing wall within reach of a point. Returns -1 when there is none, 0
// when the wall is only touched (no damage yet), 1 when it took the blow. A failure aborts.
int NativeSiegeSession::Core::strike_field_wall(godot::Vector2 point, double reach, int64_t amount) {
	for (auto &wall : ramparts.walls) {
		auto &half = w.sections[wall.section];
		if (half.hp <= 0 || !wall.box.grow(real_t(reach)).has_point(point)) continue;
		if (amount <= 0) return 0;
		const auto hp = std::max<int64_t>(0, half.hp - amount);
		for (int64_t k = 0; k < MODULES; ++k) w.sections[wall.section + size_t(k)].hp = hp;
		if (hp) return 1;
		BattleEvents events(w);
		BattleStructures structures(events);
		const auto land = [&](BattleState &, BattleSquad &squad, BattleSection &) {
			return squad.members.empty() || squad.wall_section < 0 ||
					dismount(squad, w.sections[size_t(squad.wall_section)]);
		};
		for (int64_t k = 0; k < MODULES; ++k)
			if (!structures.drop_garrison(w.sections[wall.section + size_t(k)], land)) w.aborted = true;
		structures.field_wall_fell(public_section(int64_t(wall.section)));
		++w.passage_revision;
		if (!turret_obstacles(false)) w.aborted = true;
		return 1;
	}
	return -1;
}

int64_t NativeSiegeSession::Core::field_blow(const BattleDefinition &d) const {
	if (full_sapper(d)) return std::max<int64_t>(1, d.damage);
	return std::max<int64_t>(1, int64_t(std::round(double(d.damage) * ramparts.strike)));
}

// Shield Break: once the player shields the castle with walls of their own, enemy sappers
// break masonry with their whole blow. The walls of the castle's own court shield nothing.
bool NativeSiegeSession::Core::full_sapper(const BattleDefinition &d) const {
	return ramparts.shield_break && ramparts.shield && (d.tags & BattleEvents::SAPPER);
}

// The first pair of the player's walls standing shoulder to shoulder on one open approach, in
// the order they were built: the section behind it, or -1. Works hidden inside the castle and
// its own masonry are not scouted.
int64_t NativeSiegeSession::Core::shield_lane() const {
	const auto shows = [&](const FieldWall &wall) {
		const double x = wall.box.get_center().x;
		return w.sections[wall.section].hp > 0 && (x >= map.x || (map.west && x <= map.rear));
	};
	for (size_t i = 0; i < ramparts.walls.size(); ++i) {
		const auto &a = ramparts.walls[i];
		if (!shows(a)) continue;
		const bool west = a.box.get_center().x < map.x;
		for (size_t j = i + 1; j < ramparts.walls.size(); ++j) {
			const auto &b = ramparts.walls[j];
			if (!shows(b) || (b.box.get_center().x < map.x) != west ||
					!a.box.grow(real_t(SEALED_GAP)).intersects(b.box, true)) continue;
			const double y = (double(a.box.get_center().y) + b.box.get_center().y) * 0.5;
			if (!west) return int64_t(&map.at(y) - map.front.data());
			size_t row = 0;
			while (row + 1 < map.back.size() && y >= map.back[row].hi) ++row;
			return int64_t(map.front.size() + map.top.size() + row);
		}
	}
	return -1;
}

// Shield Break, once a battle and never in a night raid: after the first wave a ram, two
// ballistae and a sapper squad come for a joined line of the player's walls, free of charge.
bool NativeSiegeSession::Core::shield_break() {
	using P = DefensePlan;
	if (!ramparts.shield_break || ramparts.answered || defense.raid) return true;
	ramparts.answered = true; // walls only fall during a battle: a pair missing now never comes
	const auto lane = shield_lane();
	const auto &r = defense.rules;
	const auto sapper = defense.troops[P::SAPPER].type;
	if (lane < 0 || sapper < 0 || r.cost[P::RAM] <= 0 || r.cost[P::BALLISTA] <= 0 ||
			w.actors.size() + size_t(roster[size_t(sapper)].size) > MAX_ACTORS) return true;
	constexpr double REACH = 300, STEP = 65, LEAD = 114;
	const bool west = size_t(lane) >= map.front.size();
	const auto low = map.band.position, high = map.band.get_end();
	const double edge = high.x - 60.0, first = map.x + map.half;
	const double shift = std::max(double(r.approach), edge - map.x - 900.0);
	const auto &back = map.back[west ? size_t(lane) - map.front.size() - map.top.size() : 0];
	const double middle = west ? back.middle() : map.front[size_t(lane)].middle();
	const auto camp = [&](double row) {
		return vec(low.x + 85.0 + STEP * row, std::clamp(middle, low.y + 280.0, high.y - 280.0));
	};
	std::vector<P::Entry> party;
	double row = 0;
	for (auto kind : {P::RAM, P::BALLISTA, P::BALLISTA}) {
		const double rally = west ? back.line - map.half - REACH - STEP * row : first + REACH + STEP * row;
		const auto at = west ? camp(row + 1) : vec(std::max(first, std::min(edge, rally + shift) - STEP * row), middle);
		party.push_back({true, kind, lane, at, rally, (r.hp[size_t(kind)] * defense.hp_percent + 50) / 100, -1});
		++row;
	}
	party.push_back({false, P::SAPPER, lane, west ? camp(0) : vec(std::min(edge, first + LEAD + shift), middle),
			west ? double(real_t(back.line - map.half - 160)) : first + LEAD, 0, -1});
	BattleEvents events(w);
	BattleStructures(events).shield_break(lane);
	return deploy_groups(party, false, false);
}

} // namespace blackday
