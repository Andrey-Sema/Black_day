#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"

namespace blackday {
namespace {
using siege_shadow::vec;
using siege_shadow::rect;
using siege_shadow::Map;
constexpr int64_t HEADER = 13;
constexpr int64_t ROW = 9;
}

bool NativeSiegeSession::Core::load_turrets(const F &initial, int64_t at) {
	if (at >= initial.size()) return false;
	const auto *p = initial.ptr()+at;
	if (!p[0]) return at + 1 == initial.size() && map.solids.empty() && map.blocks.empty();
	const int64_t expected = map.west ? int64_t(defense.fixed_towers) : 6;
	if (p[0] != double(expected) || at + HEADER + expected * ROW != initial.size()) return false;
	if (p[1] < 0 || p[1] >= double(roster.size()) || p[1] != std::floor(p[1]) ||
			p[2] < 1 || p[2] > 1000 || p[2] != std::floor(p[2]) ||
			p[3] <= p[6] || p[4] < 0 || p[5] < 0 || p[6] < 0 || p[9] <= 0 || p[10] <= 0) return false;
	for (auto i : {11,12}) if (p[i] < 0 || p[i] > 65535 || p[i] != std::floor(p[i])) return false;
	const auto &d = w.definitions[size_t(p[1])];
	if (roster[size_t(p[1])].team != 0 || d.projectile != 1) return false;
	turrets = {int64_t(p[0]), int64_t(p[1]), int64_t(p[2]), p[3], p[4], p[5], p[6],
			rect(p[7],p[8],p[9],p[10])};
	for (int64_t i = 0; i < turrets.count; ++i) {
		const auto *row = p + HEADER + ROW * i;
		if (row[0] < 0 || row[0] >= double(w.sections.size()) || row[0] != std::floor(row[0]) ||
				row[5] < 0 || row[5] > row[6] || row[5] != std::floor(row[5]) ||
				row[6] <= 0 || row[6] != std::floor(row[6]) || (row[7] && row[7] != 1) ||
				row[8] != (i < 4 ? 56 : 28)) return false;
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
		t.base_damage = t.damage = d.damage;
		t.arc_cos = -0.0001;
		t.period = d.attack_interval;
		t.reach = d.reach;
		if (!map.bounds.has_point(t.position) || !t.facing.is_normalized()) return false;
	}
	return turret_obstacles(true);
}

// Only authored, widely spaced castle turrets are accepted here. Field walls
// or joined player works would need a separate ownership and merge policy.
bool NativeSiegeSession::Core::turret_obstacles(bool verify) {
	const size_t first_fixed = w.towers.size() - size_t(turrets.count);
	// Diagnostic walls are prepended to the authored turret geometry. Rebuilding
	// turret state must never silently remove those field obstacles mid-tick.
	const bool keep_field = shield_fixture_active && !verify;
	size_t pos = keep_field ? map.walls.size() : 0;
	std::vector<godot::Rect2> joined;
	if (keep_field) {
		map.solids.resize(pos);
		std::copy(map.walls.begin(), map.walls.end(), map.solids.begin());
		joined = map.walls;
		if (joined.size() == 2 && joined[0].grow(16).intersects(joined[1])) {
			joined[0] = joined[0].merge(joined[1]);
			joined.pop_back();
		}
	}
	for (size_t i = first_fixed; i < w.towers.size(); ++i) {
		auto &t = w.towers[i];
		const double size = i - first_fixed < 4 ? 56 : 28;
		const auto box = rect(t.position.x - size/2,t.position.y - size/2,size,size);
		bool hidden = false;
		for (size_t j = 0; j < first_fixed; ++j) {
			const auto &other = w.towers[j];
			if (other.hp && box.grow(18).has_point(other.position)) hidden = true;
		}
		if (verify && hidden != t.masked) return false;
		t.masked = hidden;
		if (hidden || !t.hp) continue;
		if (verify) {
			if (pos >= map.solids.size() || pos >= map.blocks.size() ||
					map.solids[pos] != box || map.blocks[pos] != box) return false;
			for (size_t j = 0; j < pos; ++j) if (map.solids[j].grow(16).intersects(box)) return false;
		} else {
			if (pos == map.solids.size()) map.solids.push_back(box);
			else map.solids[pos] = box;
			if (keep_field) joined.push_back(box);
			else if (pos == map.blocks.size()) map.blocks.push_back(box);
			else map.blocks[pos] = box;
		}
		++pos;
	}
	if (verify) return pos == map.solids.size() && pos == map.blocks.size();
	map.solids.resize(pos);
	if (keep_field) map.blocks = std::move(joined);
	else map.blocks.resize(pos);
	return true;
}

bool NativeSiegeSession::Core::turret_fire() {
	BattleEvents events(w);
	BattleActor emitter;
	emitter.key = {-1,w.generation};
	emitter.team = 0;
	emitter.def_id = turrets.archer;
	emitter.radius = roster[size_t(turrets.archer)].radius;
	const auto &court = turrets.court;
	for (size_t i = w.towers.size()-size_t(turrets.count); i < w.towers.size(); ++i) {
		auto &t = w.towers[i];
		if (!t.hp || t.masked || t.ready_at > w.tick) continue;
		t.ready_at = w.tick + turrets.retry;
		if (w.sections[size_t(t.section)].captured) continue;
		const BattleActor *best = nullptr;
		double nearest_gap = t.reach;
		for (auto j : bodies.query(t.position,t.reach + emitter.radius + max_body_radius)) {
			const auto &b = w.actors[j];
			if (!b.alive || b.team != 1 || court.has_point(b.position) ||
					Map::entry(court,t.position,b.position) >= 0) continue;
			const auto axis = b.position-t.position;
			if (axis.length_squared() >= 1 && axis.normalized().dot(t.facing) < t.arc_cos) continue;
			const double gap = double(t.position.distance_to(b.position))-emitter.radius-b.radius;
			if (gap < nearest_gap || (gap == nearest_gap && (!best || b.key.id < best->key.id))) {
				best = &b;
				nearest_gap = gap;
			}
		}
		if (!best) continue;
		const auto face = t.position.direction_to(best->position);
		for (int shot = 0; shot < 2; ++shot) {
			emitter.position = t.position + face * real_t(turrets.distance) +
					face.orthogonal() * real_t((2 * shot - 1) * turrets.spread);
			emitter.z = turrets.elevation - shot * turrets.step;
			if (Map::entry(court,emitter.position,best->position) >= 0) emitter.position = t.position;
			if (events.window_shot(emitter,*best,&court) != BattleEvents::APPLIED) return false;
		}
		t.ready_at = w.tick + t.period;
	}
	return true;
}

} // namespace blackday
