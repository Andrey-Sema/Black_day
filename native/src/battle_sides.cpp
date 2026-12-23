#include "battle_ring.hpp"
#include "battle_structures.hpp"
#include "native_siege_session.h"

namespace blackday {
using siege_shadow::vec;
using Vec = godot::Vector2;
using M = BattleMachine;

namespace {
bool whole(double v, double lo, double hi) { return v >= lo && v <= hi && v == std::floor(v); }
// Squads and engines that go round the castle keep this far off its outermost masonry, out of
// most of its archers' reach.
constexpr double BERTH = 330;
constexpr double RALLY = 160;
constexpr double FAR_SIDE = 60; // the price of the way round the castle
constexpr double CONTACT = 40; // a man this near the masonry is at the wall
} // namespace

// [first wave, every so many, the director's period, ticks an order stands, share of the
// present price another side must beat, changes per column, catapults and rams per column].
bool NativeSiegeSession::side_fronts(int64_t generation, const F &data) {
	auto &c = core_;
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || c.defense.raid || c.defense.sides.enabled) return false;
	return c.configure_sides(data);
}

bool NativeSiegeSession::Core::configure_sides(const F &data) {
	if (data.size() != 8 || !map.west || map.top.empty() || !whole(data[0],1,20) || !whole(data[1],1,20) ||
			!whole(data[2],1,1000) || !whole(data[3],0,10000) || !(data[4] > 0 && data[4] <= 1) || !whole(data[5],0,10) ||
			!whole(data[6],0,2) || !whole(data[7],0,2)) return false;
	defense.sides = {true,int64_t(data[0]),int64_t(data[1]),int64_t(data[2]),int64_t(data[3]),int64_t(data[5]),
			int64_t(data[6]),int64_t(data[7]),data[4],{}};
	map.sides = true;
	return true;
}

Vec NativeSiegeSession::Core::hold_point(Vec from) const {
	return curtain::across(curtain::facing(map,from)) ? keep : vec(line,from.y);
}

// Between the northern and the southern field a column marches round the western corners,
// clear of the walls. Once on its own side it goes straight to its goal.
Vec NativeSiegeSession::Core::flank_way(Vec from, int wall, Vec goal) const {
	const auto side = curtain::Run(wall);
	if (curtain::facing(map,from) == side) return goal;
	const auto yard = map.yard();
	double west = map.rear - map.half;
	for (const auto &box : map.bastions) west = std::min(west,double(box.position.x));
	west = std::max(west - BERTH,double(map.bounds.position.x) + 30);
	const double north = yard.position.y - BERTH, south = double(yard.get_end().y) + BERTH;
	const double rim = side == curtain::NORTH ? north : south;
	if (side == curtain::NORTH ? from.y <= rim + 16 : from.y >= rim - 16)
		return vec(std::max(double(goal.x),map.rear + map.half + 20),rim);
	if (from.x <= west + 16) return vec(west,rim);
	return vec(west,from.y < map.y_middle() ? north : south);
}

// The siege director. It gives a side column its wall and its module. Until the column's ladder
// stands or its men are in a fight, it may send the whole of it to a weaker place: further along
// the same wall or round the castle to the other side.
void NativeSiegeSession::Core::direct_sides() {
	auto &rule = defense.sides;
	if (!rule.enabled || w.tick % rule.period) return;
	rule.manned.clear();
	for (size_t i = 0; i < w.squads.size(); ++i) {
		const auto &s = w.squads[i];
		if (s.team != 0 || s.members.empty() || s.routed) continue;
		const auto post = s.wall_section >= 0 ? s.wall_section : orders[i].mount;
		if (post >= 0 && size_t(post) < w.sections.size()) rule.manned.push_back(post);
	}
	if (!rule.turns) return;
	std::vector<int64_t> lanes;
	for (size_t i = 0; i < w.squads.size(); ++i) {
		const auto &s = w.squads[i];
		const auto lane = orders[i].wave.lane;
		if (s.team == 1 && !s.members.empty() && !s.routed && curtain::across(curtain::lane_run(map,lane)) &&
				std::find(lanes.begin(),lanes.end(),lane) == lanes.end()) lanes.push_back(lane);
	}
	for (const auto lane : lanes) {
		const auto side = curtain::lane_run(map,lane);
		std::vector<size_t> column;
		bool free = true;
		for (size_t i = 0; i < w.squads.size() && free; ++i) {
			const auto &s = w.squads[i];
			const auto &march = orders[i].wave;
			if (s.team != 1 || s.members.empty() || s.routed || march.lane != lane) continue;
			free = s.wall_section < 0 && march.turned < rule.turns && w.tick - march.ordered >= rule.hold &&
					curtain::facing(map,s.anchor) == side &&
					curtain::depth(side,s.anchor) > curtain::depth(side,w.sections[size_t(lane)].center) + map.half + CONTACT &&
					std::none_of(s.members.begin(),s.members.end(),[&](const auto &key) {
						return w.actors[size_t(key.id-1)].engaged_ticks > 0;
					});
			column.push_back(i);
		}
		for (const auto &m : w.machines)
			free &= m.hp <= 0 || m.target_section != lane || m.phase == M::APPROACH;
		if (!free || column.empty()) continue;
		// A catapult or a ram does not go round the castle: the column that brought it stays on
		// its side, though it may still choose another module there.
		const bool heavy = std::any_of(w.machines.begin(),w.machines.end(),[&](const auto &m) {
			return m.bearers < 0 && m.action != M::CAMP && m.hp > 0 && m.phase < M::SPENT &&
					curtain::lane_run(map,m.target_section) == side;
		});
		const auto other = side == curtain::NORTH ? curtain::SOUTH : curtain::NORTH;
		const auto now = DefensePlan::side_order(defense,w,map,side,lane);
		const auto along = DefensePlan::side_order(defense,w,map,side);
		const auto round = DefensePlan::side_order(defense,w,map,other);
		const bool turn = !heavy && round.second + FAR_SIDE < along.second;
		const auto next = turn ? round : along;
		if (next.first < 0 || next.first == lane || now.first < 0 || next.second + (turn ? FAR_SIDE : 0) > now.second * rule.gain) continue;
		const auto &module = w.sections[size_t(next.first)];
		const double rally = module.center.y + curtain::outward(map,turn ? other : side).y * (map.half + RALLY);
		for (const auto i : column) {
			auto &march = orders[i].wave;
			march.lane = next.first;
			march.rally = rally;
			march.ordered = w.tick;
			++march.turned;
		}
		for (auto &m : w.machines) {
			if (m.target_section != lane || m.phase != M::APPROACH) continue;
			m.target_section = next.first;
			m.march_x = rally;
		}
		if (!turn) continue;
		BattleEvents events(w);
		BattleStructures(events).side_turn(next.first);
	}
}

} // namespace blackday
