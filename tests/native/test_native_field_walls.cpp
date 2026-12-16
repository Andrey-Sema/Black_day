#include "native_field_walls.hpp"

#include <cassert>
#include <limits>

using namespace blackday;

int main() {
	NativeFieldWalls walls;
	std::vector<double> packet{
		4, 50, 0, 30, -60, 40, 120, 500, 500, 1, 0,
		8, 50, 136, 18, 76, 64, 120, 700, 800, 2, 0,
	};
	assert(walls.load(packet, 5));
	assert(walls.snapshot() == packet);
	assert(walls.revision() == 5);
	const auto joined = [](const NativeFieldWalls &state) {
		return shield_break::first_pair(state.scout_rows(), true, false, false,
				1, 0.0, 0.0, false, 16.0);
	};
	assert(joined(walls) == 1);
	assert(walls.damage(8, 31) == NativeFieldWalls::Hit::WOUNDED);
	assert(walls.walls().back().hp == 669);
	assert(walls.revision() == 5);
	assert(walls.damage(4, 0) == NativeFieldWalls::Hit::IGNORED);
	assert(walls.damage(4, std::numeric_limits<int64_t>::max()) == NativeFieldWalls::Hit::REMOVED);
	assert(walls.revision() == 6);
	assert(walls.damage(4, 40) == NativeFieldWalls::Hit::IGNORED);
	assert(walls.revision() == 6);
	assert(joined(walls) == shield_break::NONE);
	const auto checkpoint = walls.snapshot();
	NativeFieldWalls resumed;
	assert(resumed.load(checkpoint, walls.revision()));
	assert(resumed.walls().front().rect.w == 64.0f && resumed.snapshot() == checkpoint);
	assert(resumed.revision() == 6);
	auto malformed = checkpoint;
	malformed.insert(malformed.end(), checkpoint.begin(), checkpoint.end());
	assert(!resumed.load(malformed, 16)); // duplicate ID
	assert(resumed.snapshot() == checkpoint && resumed.revision() == 6);
	malformed = checkpoint;
	malformed[NativeFieldWalls::HP] = 999;
	assert(!resumed.load(malformed, 7));
	assert(resumed.snapshot() == checkpoint);
}
