#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"

namespace blackday {
namespace {
using siege_shadow::vec;
using siege_shadow::rect;
using siege_shadow::Map;
constexpr int64_t HEADER = 13;
constexpr int64_t ROW = 10;
constexpr int64_t FLANK = 6;
constexpr int64_t GUARD = 3;
}

bool NativeSiegeSession::Core::load_turrets(const F &initial, int64_t at) {
	if (at >= initial.size()) return BD_NO;
	const auto *p = initial.ptr()+at;
	if (!p[0]) return at + 1 == initial.size() && turret_obstacles(true);
	const int64_t expected = map.west ? int64_t(defense.fixed_towers) : 8;
	if (p[0] != double(expected) || at + HEADER + expected * ROW >= initial.size()) return BD_NO;
	const auto *flanks = p + HEADER + expected * ROW;
	if (flanks[0] < 0 || flanks[0] > 256 || flanks[0] != std::floor(flanks[0]) ||
			at + HEADER + expected * ROW + 1 + int64_t(flanks[0]) * FLANK >= initial.size()) return BD_NO;
	const auto *guards = flanks + 1 + int64_t(flanks[0]) * FLANK;
	if (guards[0] < 0 || guards[0] > 256 || guards[0] != std::floor(guards[0]) ||
			guards + 1 + int64_t(guards[0]) * GUARD != initial.ptr() + initial.size()) return BD_NO;
	if (p[1] < 0 || p[1] + 2 >= double(roster.size()) || p[1] != std::floor(p[1]) ||
			p[2] < 1 || p[2] > 1000 || p[2] != std::floor(p[2]) ||
			p[3] <= p[6] || p[4] < 0 || p[5] < 0 || p[6] < 0 || p[9] <= 0 || p[10] <= 0) return BD_NO;
	for (auto i : {11,12}) if (p[i] < 0 || p[i] > 65535 || p[i] != std::floor(p[i])) return BD_NO;
	for (int64_t size = 0; size < 3; ++size)
		if (roster[size_t(p[1]) + size_t(size)].team != 0 || w.definitions[size_t(p[1]) + size_t(size)].projectile != 1) return BD_NO;
	turrets = {int64_t(p[0]), int64_t(p[1]), int64_t(p[2]), p[3], p[4], p[5], p[6],
			rect(p[7],p[8],p[9],p[10]), {}, {}, {}};
	for (int64_t i = 0; i < turrets.count; ++i) {
		const auto *row = p + HEADER + ROW * i;
		if (row[0] < 0 || row[0] >= double(w.sections.size()) || row[0] != std::floor(row[0]) ||
				row[5] < 0 || row[5] > row[6] || row[5] != std::floor(row[5]) ||
				row[6] <= 0 || row[6] != std::floor(row[6]) || (row[7] && row[7] != 1) ||
				row[8] != (i < 4 ? 56 : 28) || (row[9] && row[9] != 1)) return BD_NO;
		const bool great = row[9] != 0;
		const auto &d = w.definitions[size_t(turrets.archer) + (great ? 1 : 2)];
		turrets.great.push_back(great);
		auto &t = w.towers.emplace_back();
		t.key = {-200000-i,w.generation};
		t.section = int64_t(row[0]);
		t.position = vec(row[1],row[2]);
		t.facing = t.outward = vec(row[3],row[4]);
		t.hp = int64_t(row[5]);
		t.max_hp = int64_t(row[6]);
		t.masked = row[7] != 0;
		t.look = int64_t(p[11])*65536 + int64_t(p[12]);
		t.on_field = t.sector = true;
		t.footing = row[8];
		t.base_damage = t.damage = d.damage;
		t.arc_cos = -0.0001;
		t.period = d.attack_interval;
		t.reach = d.reach;
		if (!map.bounds.has_point(t.position) || !t.facing.is_normalized()) return BD_NO;
	}
	for (int64_t i = 0; i < int64_t(flanks[0]); ++i) {
		const auto *row = flanks + 1 + FLANK * i;
		if (row[0] < 0 || row[0] >= double(w.sections.size()) || row[0] != std::floor(row[0]) ||
				(row[5] && row[5] != 1)) return BD_NO;
		turrets.flanks.push_back({size_t(row[0]), vec(row[1],row[2]), vec(row[3],row[4]), row[5] != 0, 0});
		if (!map.bounds.has_point(turrets.flanks.back().position) || !turrets.flanks.back().facing.is_normalized()) return BD_NO;
	}
	for (int64_t i = 0; i < int64_t(guards[0]); ++i) {
		const auto *row = guards + 1 + GUARD * i;
		if (row[2] && row[2] != 1) return BD_NO;
		turrets.guards.push_back({vec(row[0],row[1]), row[2] != 0, 0});
		if (!turrets.court.has_point(turrets.guards.back().position)) return BD_NO;
	}
	return turret_obstacles(true);
}

// Standing field walls and towers in the order they were built, then the castle's turrets. The import
// must hold exactly these; later losses rebuild them.
bool NativeSiegeSession::Core::turret_obstacles(bool verify) {
	const size_t first_fixed = w.towers.size() - size_t(turrets.count);
	std::vector<godot::Rect2> walls, solids;
	for (const auto &wall : ramparts.walls) if (w.sections[wall.section].hp > 0) walls.push_back(wall.box);
	solids = walls;
	for (size_t i = 0; i < first_fixed; ++i)
		if (w.towers[i].built && w.towers[i].hp > 0) solids.push_back(w.towers[i].ground());
	for (size_t i = first_fixed; i < w.towers.size(); ++i) {
		auto &t = w.towers[i];
		const auto box = t.ground();
		bool hidden = false;
		for (size_t j = 0; j < first_fixed; ++j) {
			const auto &other = w.towers[j];
			if (other.hp > 0 && (other.built ? box.intersects(other.ground()) :
					box.grow(18).has_point(other.position))) hidden = true;
		}
		if (verify && hidden != t.masked) return BD_NO;
		t.masked = hidden;
		if (hidden || !t.hp) continue;
		solids.push_back(box);
	}
	auto blocks = solids;
	merge_works(blocks);
	if (verify && (map.walls != walls || map.solids != solids || map.blocks != blocks)) return BD_NO;
	map.walls = std::move(walls);
	map.solids = std::move(solids);
	map.blocks = std::move(blocks);
	map.turrets.rebuild(map.solids,(map.x+map.rear)*0.5);
	return true;
}

bool NativeSiegeSession::Core::turret_fire() {
	for (size_t i = 0, first = w.towers.size() - size_t(turrets.count); i < size_t(turrets.count); ++i) {
		auto &t = w.towers[first + i];
		if (t.hp && !t.masked && !window_fire(int64_t(t.section),t.position,t.facing,turrets.great[i],t.ready_at)) return BD_NO;
	}
	for (auto &t : turrets.flanks) {
		if (w.sections[t.section].hp > 0 && !window_fire(int64_t(t.section),t.position,t.facing,t.great,t.ready_at)) return BD_NO;
	}
	const auto touch = real_t(map.half + 3);
	for (auto &t : turrets.guards) {
		if (t.ready_at > w.tick) continue;
		const bool stands = std::any_of(ramparts.walls.begin(),ramparts.walls.end(),[&](const auto &wall) {
			return w.sections[wall.section].hp > 0 && wall.box.grow(touch).has_point(t.position);
		});
		if (!stands) t.ready_at = w.tick + turrets.retry;
		else if (!window_fire(-1,t.position,{},t.great,t.ready_at)) return BD_NO;
	}
	return true;
}

// Two arrows at the nearest enemy before the tower's face, never across the court; a tower
// within the court (section -1) shoots at those who are inside.
bool NativeSiegeSession::Core::window_fire(int64_t section, godot::Vector2 at, godot::Vector2 facing, bool great, int64_t &ready_at) {
	if (ready_at > w.tick) return true;
	ready_at = w.tick + turrets.retry;
	if (section >= 0 && w.sections[size_t(section)].captured) return true;
	BattleEvents events(w);
	BattleActor emitter;
	emitter.key = {-1,w.generation};
	emitter.team = 0;
	emitter.def_id = turrets.archer + (great ? 1 : 2);
	emitter.radius = roster[size_t(emitter.def_id)].radius;
	const auto &archer = w.definitions[size_t(emitter.def_id)];
	const auto &court = turrets.court;
	const BattleActor *best = nullptr;
	double nearest_gap = archer.reach;
	for (auto j : bodies.query(at,archer.reach + emitter.radius + max_body_radius,1)) {
		const auto &b = w.actors[j];
		if (!b.alive || b.team != 1 || court.has_point(b.position) != (section < 0)) continue;
		if (section >= 0 && Map::entry(court,at,b.position) >= 0) continue;
		const auto axis = b.position-at;
		if (section >= 0 && axis.length_squared() >= 1 && axis.normalized().dot(facing) < -0.0001) continue;
		const double gap = double(at.distance_to(b.position))-emitter.radius-b.radius;
		if (gap < nearest_gap || (gap == nearest_gap && (!best || b.key.id < best->key.id))) {
			best = &b;
			nearest_gap = gap;
		}
	}
	if (!best) return true;
	const auto face = at.direction_to(best->position);
	for (int shot = 0; shot < 2; ++shot) {
		emitter.position = at + face * real_t(turrets.distance) +
				face.orthogonal() * real_t((2 * shot - 1) * turrets.spread);
		emitter.z = turrets.elevation - shot * turrets.step;
		if (section >= 0 && Map::entry(court,emitter.position,best->position) >= 0) emitter.position = at;
		if (events.window_shot(emitter,*best,section < 0 ? nullptr : &court) != BattleEvents::APPLIED) return BD_NO;
	}
	ready_at = w.tick + archer.attack_interval;
	return true;
}

} // namespace blackday
