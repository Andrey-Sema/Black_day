#pragma once

#include <godot_cpp/variant/rect2.hpp>
#include <cstdint>

namespace blackday {

// Turrets are the suffix of the same BattleState::towers as paid emplacements.
// Independent metadata only; no duplicate health, clocks or shot queues.
struct NativeTurrets {
	int64_t count = 0, archer = -1, retry = 0;
	double elevation = 0, distance = 0, spread = 0, step = 0;
	godot::Rect2 court;
};
} // namespace blackday
