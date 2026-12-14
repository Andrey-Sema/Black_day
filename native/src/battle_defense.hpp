#pragma once
#include "battle_defense_plan.hpp"
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <cstdint>
#include <vector>

namespace blackday {

// The two treasuries and the reserve opening belong to the director, not
// the player-expedition purse. These are inputs at the first tick boundary.
struct NativeDefense {
	DefenseRules rules;
	bool active = false;
	int64_t day = 0, difficulty = 0, oaths = 0, deadline = 0, needed = 0, held = 0;
	int64_t budget = 0, ceiling = 0, spent = 0, west_budget = 0, west_spent = 0;
	int64_t waves = 0, next = 0, wave_count = 0, extra = 0, ladders = 0;
	int64_t hp_percent = 0, reserves = 0, mana = 0, gold = 0, deployment = 0;
	bool complete = false, blocked = false, raid = false;
	godot::Vector2 point;
	double radius = 0;
	bool load(const godot::PackedFloat64Array &packet);
	void record(std::vector<int64_t> &out) const;
};
} // namespace blackday
