#pragma once
#include <cstdint>

namespace blackday {
// Shared immutable timings. Per-squad clocks and active effects live only in BattleState.
struct BattleMagic {
	enum Kind : int64_t { NONE, FIRE, FROST, LIFE, CURSE, PATRIARCH, HUNTER, FAITH, ARROWS };
	int64_t heal_amount = 0, heal_period = 0, heal_targets = 0, patriarch_period = 0;
	int64_t surge_min = 0, surge_max = 0, window = 0;
	double heal_range = 0, aura_range = 0, crowd_pull = 1;
	bool active = false;
};
} // namespace blackday
