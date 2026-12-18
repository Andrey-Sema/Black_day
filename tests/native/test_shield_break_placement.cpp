#include "shield_break_placement.hpp"

#include <cassert>

using blackday::shield_break::Placement;

int main() {
	const std::array<double, Placement::INPUT_COUNT> east{
		-210, 0, 1744, 800, -20, -20, 30, 32, 60, 900, 400, 85, 195, 65, 300, 114
	};
	std::array<float, Placement::OUTPUT_COUNT> out;
	assert(Placement::make(east, false, false, out));
	const std::array<float, Placement::OUTPUT_COUNT> east_expected{
		1116, 30, 312, 1116, 30, 377, 1116, 30, 442, 126, 30
	};
	assert(out == east_expected);

	auto west = east;
	west[Placement::FACE_X] = -150;
	assert(Placement::make(west, true, true, out));
	const std::array<float, Placement::OUTPUT_COUNT> west_expected{
		-60, 280, -482, 5, 280, -547, 70, 280, -612, -125, 280
	};
	assert(out == west_expected);
	assert(Placement::make(west, true, false, out));
	assert(out[1] == 85 && out[Placement::LEAD+1] == 85);
	west[Placement::WEST_WING] = 700;
	assert(!Placement::make(west, true, true, out));
}
