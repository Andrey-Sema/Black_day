#pragma once

#include <cmath>
#include <cstdint>
#include <limits>

namespace blackday::shield_break {

constexpr int64_t ROW = 7;
constexpr int64_t MAX_WALLS = 1024;
constexpr int64_t INVALID = -2;
constexpr int64_t NONE = -1;
constexpr int64_t DIVISOR = MAX_WALLS + 1;

enum Column { CENTER_X, CENTER_Y, X, Y, WIDTH, HEIGHT, HP };

struct Rectangle {
	float x, y, w, h;

	Rectangle grown(float gap) const {
		Rectangle out = *this;
		out.x -= gap;
		out.y -= gap;
		out.w += gap * 2.0f;
		out.h += gap * 2.0f;
		return out;
	}
	bool touches(const Rectangle &other) const {
		return !(x > other.x + other.w || x + w < other.x ||
				y > other.y + other.h || y + h < other.y);
	}
};

inline bool representable(double value) {
	return std::isfinite(value) && std::abs(value) <= double(std::numeric_limits<float>::max()) / 8.0;
}

// Packed rows are in construction order. Pair encoding uses a fixed positive divisor so the
// caller need not change its decoding when walls disappear. 0 means the first slot, not NONE.
template <typename Rows>
int64_t first_pair(const Rows &walls, bool enabled, bool fired, bool raid, int64_t waves,
		double front, double rear, bool west_enabled, double gap) {
	const int64_t size = int64_t(walls.size());
	if (size % ROW != 0 || size / ROW > MAX_WALLS || !representable(front) ||
			(west_enabled && (!representable(rear) || rear > front)) ||
			!representable(gap) || gap < 0.0 || waves < 0) return INVALID;
	if (!enabled || fired || raid || waves == 0) return NONE;
	for (int64_t i = 0; i < size; i += ROW) {
		for (int64_t k = 0; k < ROW; ++k) {
			if (!representable(walls[i+k])) return INVALID;
		}
		if (walls[i+WIDTH] <= 0.0 || walls[i+HEIGHT] <= 0.0 ||
				walls[i+HP] < 0.0 || std::floor(walls[i+HP]) != walls[i+HP]) return INVALID;
	}
	const auto visible = [&](int64_t row) {
		const double x = walls[row+CENTER_X];
		return walls[row+HP] > 0 && (x >= front || (west_enabled && x <= rear));
	};
	const auto area = [&](int64_t row) {
		return Rectangle{float(walls[row+X]), float(walls[row+Y]),
				float(walls[row+WIDTH]), float(walls[row+HEIGHT])};
	};
	for (int64_t i = 0; i < size; i += ROW) {
		if (!visible(i)) continue;
		const bool west = walls[i+CENTER_X] < front;
		const auto hit = area(i).grown(float(gap));
		for (int64_t j = i + ROW; j < size; j += ROW) {
			if (visible(j) && (walls[j+CENTER_X] < front) == west && hit.touches(area(j))) {
				return (i / ROW) * DIVISOR + j / ROW;
			}
		}
	}
	return NONE;
}

} // namespace blackday::shield_break
