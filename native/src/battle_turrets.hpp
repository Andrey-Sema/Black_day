#pragma once

#include <vector>
#include <godot_cpp/variant/rect2.hpp>
#include <cstdint>

namespace blackday {

// Turrets are the suffix of the same BattleState::towers as paid emplacements.
// Independent metadata only; no duplicate health, clocks or shot queues.
// One of the castle's towers that is part of its wall: no health of its own, it shoots while
// the wall stands and is not captured.
struct NativeFlank {
	size_t section = 0;
	godot::Vector2 position, facing;
	bool great = false;
	int64_t ready_at = 0;
};

// A tower at the end of a wall within the court: it shoots all round at the enemies inside,
// while a wall it touches stands.
struct NativeGuard {
	godot::Vector2 position;
	bool great = false;
	int64_t ready_at = 0;
};

struct NativeTurrets {
	// The archer of the keep; the next two types stand at the windows of the great and of the
	// small towers.
	int64_t count = 0, archer = -1, retry = 0;
	double elevation = 0, distance = 0, spread = 0, step = 0;
	godot::Rect2 court;
	std::vector<bool> great;
	std::vector<NativeFlank> flanks;
	std::vector<NativeGuard> guards;
};
} // namespace blackday
