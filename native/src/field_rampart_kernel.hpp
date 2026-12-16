#pragma once

#include <cmath>
#include <cstdint>

namespace blackday::field_rampart {
constexpr int64_t BASE = 100000;
constexpr int64_t MODULES = 2;
constexpr int64_t INPUT = 8;
constexpr int64_t OUTPUT = 5;
constexpr int64_t MAX_WALLS = 1024;

inline bool valid(double value) {
	return std::isfinite(value) && std::abs(value) <= 1000000.0;
}

// Rows: stable runtime ID, center XY, authored rect XYWH, crosswise bit.
// Output: two sparse public IDs, each with its along-band and outward normal.
// The caller never commits a partial packet.
template <typename Rows, typename Emit>
bool modules(const Rows &rows, double keep_x, double keep_y, Emit emit) {
	const auto size = int64_t(rows.size());
	if (size % INPUT || size / INPUT > MAX_WALLS || !valid(keep_x) || !valid(keep_y)) return false;
	int64_t last = 0;
	for (int64_t i = 0; i < size; i += INPUT) {
		for (int64_t j = 0; j < INPUT; ++j)
			if (!valid(rows[i + j])) return false;
		const auto id = int64_t(rows[i]);
		if (id <= last || double(id) != rows[i] || rows[i+5] <= 0 || rows[i+6] <= 0 ||
				(rows[i+7] != 0 && rows[i+7] != 1)) return false;
		last = id;
	}
	for (int64_t i = 0; i < size; i += INPUT) {
		const auto id = int64_t(rows[i]);
		const bool across = rows[i+7] != 0;
		const double start = rows[i+(across ? 3 : 4)], length = rows[i+(across ? 5 : 6)];
		const double away = across ? rows[i+2] - keep_y : rows[i+1] - keep_x;
		const double sign = away < 0 ? -1.0 : 1.0;
		for (int64_t k = 0; k < MODULES; ++k) {
			const double lo = start + length * double(k) / MODULES;
			emit(BASE + id*MODULES + k, lo, lo + length / MODULES,
					across ? 0.0 : sign, across ? sign : 0.0);
		}
	}
	return true;
}

} // namespace blackday::field_rampart
