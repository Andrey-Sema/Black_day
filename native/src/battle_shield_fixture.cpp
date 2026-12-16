#include "native_siege_session.h"
#include "battle_structures.hpp"
#include "shield_break_placement.hpp"

namespace blackday {

bool NativeSiegeSession::configure_shield_fixture(int64_t generation, const F &walls) {
	auto &c = core_;
	const auto &w = c.w;
	if (generation <= 0 || w.generation != uint64_t(generation) ||
			w.mode != BattleState::Mode::AUTHORITATIVE || w.tick != 0 || w.publish ||
			c.shield_fixture_active || !c.defense.active || !c.defense.ready || c.defense.raid ||
			c.defense.day != 1 || !c.full_sappers || !c.map.west || c.map.back.empty() ||
			!c.map.walls.empty() || walls.size() != NativeFieldWalls::ROW * 2) return false;
	NativeFieldWalls loaded;
	if (!loaded.load(walls, 0)) return false;
	using namespace shield_break;
	constexpr double gap = 16.0;
	if (first_pair(loaded.scout_rows(), true, false, false, 1, c.map.x, c.map.rear, true, gap) != 1)
		return false;
	std::vector<godot::Rect2> rects;
	for (const auto &field : loaded.walls()) {
		const auto &r = field.rect;
		const godot::Rect2 box(r.x, r.y, r.w, r.h);
		if (!c.map.bounds.encloses(box)) return false;
		for (const auto &solid : c.map.solids)
			if (box.grow(float(gap)).intersects(solid)) return false;
		for (const auto &solid : c.map.ring)
			if (box.grow(float(gap)).intersects(solid)) return false;
		rects.push_back(box);
	}
	// This diagnostic has no destruction/physics handoff. It rejects commands and
	// refuses to advance past a known short observation window.
	c.map.walls = rects;
	c.map.solids.insert(c.map.solids.begin(), rects.begin(), rects.end());
	if (rects[0].grow(float(gap)).intersects(rects[1]))
		c.map.blocks.insert(c.map.blocks.begin(), rects[0].merge(rects[1]));
	else c.map.blocks.insert(c.map.blocks.begin(), rects.begin(), rects.end());
	c.shield_fixture_walls = std::move(loaded);
	c.shield_fixture_active = true;
	return true;
}

bool NativeSiegeSession::Core::deploy_shield_fixture() {
	if (!shield_fixture_active || shield_fixture_lane >= 0) return true;
	using P = DefensePlan;
	using Placement = shield_break::Placement;
	const auto &pieces = shield_fixture_walls.walls();
	// configure_shield_fixture admits exactly the first connected pair on one front.
	const double y = (pieces[0].cy + pieces[1].cy) * 0.5;
	const bool west = pieces[0].cx < map.x;
	const auto index = west
			? size_t(std::clamp(std::floor((y - map.back.front().lo) / map.span),
					0.0, double(map.back.size() - 1)))
			: size_t(&map.at(y) - map.front.data());
	const auto &section = west ? map.back[index] : map.front[index];
	const auto lane = int64_t(index + (west ? map.front.size() + map.top.size() : 0));
	const auto min = map.bounds.position;
	const auto max = map.bounds.get_end();
	const std::array<double, Placement::INPUT_COUNT> inputs{
		min.x, min.y, max.x, max.y, map.x, section.line, section.middle(), map.half,
		60.0, 900.0, double(defense.rules.approach), 85.0, 195.0, 65.0, 300.0, 114.0
	};
	std::array<float, Placement::OUTPUT_COUNT> positions;
	if (!Placement::make(inputs, west, true, positions)) return false;
	const std::array<P::Machine, 3> types{P::RAM, P::BALLISTA, P::BALLISTA};
	std::vector<P::Entry> group;
	for (size_t row = 0; row < types.size(); ++row) {
		const auto kind = types[row];
		const auto hp = (defense.rules.hp[kind] * defense.hp_percent + 50) / 100;
		if (hp <= 0 || size_t(kind) >= defense.machines.size()) return false;
		const auto slot = row * Placement::ENGINE_WIDTH;
		group.push_back({true, kind, lane,
				godot::Vector2(positions[slot], positions[slot+1]), positions[slot+2], hp, -1});
	}
	const godot::Vector2 lead(positions[Placement::LEAD], positions[Placement::LEAD+1]);
	auto entry = lead;
	double march = section.line - map.half - 160.0;
	if (!west) {
		const double edge = max.x - 60.0;
		const double shift = std::max(double(defense.rules.approach), edge - map.x - 900.0);
		entry.x = float(std::min(double(lead.x) + shift, edge));
		entry = entry.clamp(min, max);
		march = lead.x;
	}
	if (defense.troops.empty() || defense.troops[P::SAPPER].type < 0) return false;
	group.push_back({false, P::SAPPER, lane, entry, march, 0, -1});
	shield_fixture_first_machine = w.machines.size();
	shield_fixture_squad = w.squads.size();
	if (!deploy_groups(group, false, false)) return false;
	shield_fixture_lane = lane;
	BattleEvents events(w);
	BattleStructures(events).shield_break(lane);
	return true;
}

} // namespace blackday
