#pragma once

#include <array>
#include <cstdint>
#include <utility>
#include <vector>
#include "battle_state.hpp"
#include <godot_cpp/variant/vector2.hpp>

namespace blackday {

// The upgraded keep's two private emitters have no unit or order IDs.
struct NativeKeepDefense {
	int64_t level = 0, guard = 0, swords = 0, archer = -1;
	int64_t arrows = 0, retarget = 0;
	double spread = 0, elevation = 0, guard_range = 0;
	godot::Vector2 post;
	std::array<int64_t,2> ready = {};
	struct CastleEventTroop {
		int64_t type = -1, morale = 0, veteran = 0;
		BattleDrill drill;
	};
	struct CastleEvents {
		int64_t day = 0, room = 0, cavalry_day = 0, gold_day = 0;
		int64_t vassal_period = 0, vassal_chance = 0, spacing = 0;
		int64_t gold_period = 0, gold_chance = 0, gold_min = 0, gold_max = 0, gold_cap = 0;
		int64_t walls_needed = 0, towers_needed = 0, roll_start = 0;
		int64_t pending = 0, guard_pending = 0, recovered = 0;
		bool guard_used = false, has_target = false;
		double speed = 0, guard_margin = 0, guard_offset = 0, guard_lateral = 0;
		godot::Vector2 target;
		godot::Rect2 well_clear;
		std::array<godot::Vector2,2> muster_points;
		std::array<CastleEventTroop,3> troops;
		std::vector<godot::Vector2> route;
		std::vector<int64_t> breaches, hit_towers, cavalry, guards, watch_walls;
		std::vector<std::pair<int64_t,int64_t>> watch_towers;
	} events;
};

} // namespace blackday
