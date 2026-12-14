#pragma once
#include <cstdint>

namespace blackday {
struct BattleRiders {
	static constexpr int64_t WIDTH = 13;
	double rate = 0, minimum = 0, distance = 0, avoid = 1;
	int64_t after = 0, duration = 0;
};
} // namespace blackday
