#pragma once

#include "shield_break_kernel.hpp"

#include <algorithm>
#include <array>

namespace blackday::shield_break {

struct Placement {
	enum Input { LEFT, TOP, RIGHT, BOTTOM, WALL_X, FACE_X, LANE_Y, HALF,
		EAST_MARGIN, SPAWN_DEPTH, APPROACH, WEST_MARGIN, WEST_WING, SPACING,
		BREAKER, SAPPER_LEAD, INPUT_COUNT };
	enum Output { ENGINE_COUNT = 3, ENGINE_WIDTH = 3, LEAD = ENGINE_COUNT * ENGINE_WIDTH,
		OUTPUT_COUNT = LEAD + 2 };

	static bool make(const std::array<double, INPUT_COUNT> &in, bool west, bool wide,
			std::array<float, OUTPUT_COUNT> &out) {
		for (auto value : in) if (!representable(value)) return false;
		if (in[LEFT] >= in[RIGHT] || in[TOP] >= in[BOTTOM] || in[HALF] <= 0 ||
				in[EAST_MARGIN] < 0 || in[SPAWN_DEPTH] < 0 || in[APPROACH] < 0 ||
				in[WEST_MARGIN] < 0 || in[WEST_WING] < 0 || in[SPACING] <= 0 ||
				in[BREAKER] < 0 || in[SAPPER_LEAD] < 0) return false;
		const auto side = west ? -1.0 : 1.0;
		const auto land_face = [&](double padding) {
			// Godot converts the component to real_t before adding it to the wall's center.
			return float(in[FACE_X]) + float(side * (in[HALF] + padding));
		};

		if (west) {
			const auto first = in[TOP] + in[WEST_MARGIN];
			const auto last = in[BOTTOM] - in[WEST_MARGIN];
			if (first > last || (wide && first + in[WEST_WING] > last - in[WEST_WING])) return false;
			const auto center = wide
					? std::clamp(in[LANE_Y], first + in[WEST_WING], last - in[WEST_WING])
					: in[LANE_Y];
			const auto y = float(std::clamp(center, first, last));
			const auto lead_x = in[LEFT] + in[WEST_MARGIN];
			for (int row = 0; row < ENGINE_COUNT; ++row) {
				const int slot = row * ENGINE_WIDTH;
				out[slot] = float(lead_x + double(row + 1) * in[SPACING]);
				out[slot+1] = y;
				out[slot+2] = land_face(in[BREAKER] + double(row) * in[SPACING]);
			}
			out[LEAD] = float(lead_x);
			out[LEAD+1] = y;
			return true;
		}

		const auto edge = in[RIGHT] - in[EAST_MARGIN];
		const auto shift = std::max(in[APPROACH], edge - in[WALL_X] - in[SPAWN_DEPTH]);
		const auto y = float(in[LANE_Y]);
		for (int row = 0; row < ENGINE_COUNT; ++row) {
			const int slot = row * ENGINE_WIDTH;
			const auto march = land_face(in[BREAKER] + double(row) * in[SPACING]);
			const auto entry = std::clamp(float(std::min(double(march) + shift, edge)),
					float(in[LEFT]), float(in[RIGHT]));
			out[slot] = float(std::max(in[WALL_X] + in[HALF], double(entry) - double(row) * in[SPACING]));
			out[slot+1] = std::clamp(y, float(in[TOP]), float(in[BOTTOM]));
			out[slot+2] = march;
		}
		out[LEAD] = land_face(in[SAPPER_LEAD]);
		out[LEAD+1] = y;
		return true;
	}
};

} // namespace blackday::shield_break
