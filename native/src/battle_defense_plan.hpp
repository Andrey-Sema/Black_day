#pragma once
#include "battle_state.hpp"
#include "siege_geometry.hpp"
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <array>
#include <utility>

namespace blackday {
struct NativeDefense;
struct DefensePlan {
	// PETARDIER and MINER: NightRaid's charges against masonry they can finish.
	enum Machine { RAM, LADDER, CATAPULT, TENT, BUILDING, BALLISTA, BOMBARD, PETARDIER, MINER };
	enum Troop { SAPPER, CREW, SWORD, RONDASH, CROSSBOW, MILITIA, ARCHER };
	struct Tent { int64_t branch, level, cost; };
	struct Entry {
		bool engine;
		int64_t kind, lane;
		godot::Vector2 point;
		double rally;
		int64_t hp, crew;
		bool formed = false;
	};
	std::vector<Tent> tents;
	std::vector<int64_t> buildings;
	std::vector<Entry> entries;
	int64_t budget = 0, spent = 0, western = 0, camp = 0, stakes = 0, rate = 0;
	int64_t main = 0, next_wave = 0, shape = 0;
	int screened[3] = {0,0,0}; // squads per row of the shield screen (AttackPlan._screen)
	int64_t breakers = 0; // rams this wave hired against field walls
	int64_t ranged = 0, riders = 0; // this wave's observed threat (make)
	int64_t split_lane = -1;
	bool wheel = false;
	int64_t reserve_gold = 0, reserve_at = 0, reserve_front = SWORD;
	// The explicit faction-ruse contract retains the same affordable mix
	// (including all counter suffixes) and prices used by the ordered wave.
	std::vector<std::pair<int64_t,int64_t>> reserve_mix;
	std::vector<int> observed;
	int64_t weakest(const NativeDefense &,const BattleState &,const siege_shadow::Map &,bool,
			int64_t = -1,bool watch_crossfire = false) const;
	size_t east = 0;
	int64_t musters = 0; // squads in the battle when the wave was planned: crew numbers count on from it
	std::pair<int64_t,int64_t> raid_threat(const NativeDefense &,const BattleState &,const siege_shadow::Map &,int64_t lane) const;
	int64_t raid_lane(const NativeDefense &,const BattleState &,const siege_shadow::Map &,int64_t excluded = -1) const;
	bool faction(const NativeDefense &,const BattleState &,const siege_shadow::Map &,int64_t limit,int64_t &squads,int placed);
	// The cheapest module of the northern or southern wall for a side column, and its price.
	static std::pair<int64_t,double> side_order(const NativeDefense &,const BattleState &,const siege_shadow::Map &,int wall,int64_t only = -1);
	// A column bought for [gold] at the wall of [side] (curtain::Run), from the field edge.
	// Returns the gold spent: 0 when nothing can march there.
	int64_t strike(const NativeDefense &, const BattleState &, const siege_shadow::Map &, int side, int64_t gold);
	void column(const NativeDefense &, const BattleState &, const siege_shadow::Map &, int side, int64_t kind, int64_t count, int64_t turn);
	// A wave whose drill or ruse no doctrine here covers attacks in a plain line instead:
	// a battle under way must not stop for it.
	bool plain = false;
	// Predictable ruses must fit before the first tick, using only their own seeds.
	static bool ordered_ruses_supported(const NativeDefense &d);
	bool make(const NativeDefense &d, const BattleState &w, const siege_shadow::Map &map);
	godot::PackedInt64Array trace() const;
};
struct DefenseRules {
	int64_t seed = 0, gate = 0, keep = 0, free = 0, limit = 0, market = 0;
	int64_t share = 0, tents = 0, stakes = 0, price = 0, stake = 0, upgrade = 0;
	int64_t levels = 0, tent_hp = 0, gain = 0, works_hp = 0, depth = 0, reload = 0;
	int64_t approach = 0, interval = 0, speed = 0, catapults = 0, ruse = 0;
	int64_t split = 0, battery = 0, captains = 0, intel = 0, vigor = 0, types = 0;
	// AssaultRuses RESERVE: stratagems.ruse_reserve_percent / ruse_reserve_ticks.
	int64_t reserve_percent = 0, reserve_ticks = 0;
	std::array<uint64_t,6> dice{};
	int64_t battery_max = 0, per_battery = 0;
	double turn = 0, lane_span = 0;
	std::array<int64_t,9> cost{}, hp{};
	std::array<int64_t,7> troops{};
	std::array<int64_t,18> muster{};
	bool yard = false; // a courtyard day: the front's roster may carry the counter pavise
	bool load(const godot::PackedFloat64Array &p);
};
} // namespace blackday
