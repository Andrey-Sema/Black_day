#include "battle_defense.hpp"
#include <cmath>
#include <cstring>

namespace blackday {
namespace {
int64_t scalar(double value) {
	int64_t bits;
	std::memcpy(&bits,&value,sizeof(bits));
	return bits;
}
}

bool NativeDefense::load(const godot::PackedFloat64Array &p) {
	if (p.size() == 1 && p[0] == 0) return true;
	if (p.size() < 28 || p[0] != 1 || !rules.load(p)) return false;
	for (int j = 1; j < 28; ++j) {
		if (!(std::abs(p[j]) <= 1000000)) return false;
		if (j >= 7 && j <= 9) continue;
		if (p[j] < 0 || p[j] != std::floor(p[j])) return false;
	}
	for (const auto j : {4,13,14,16,23,24,25,27}) if (p[j]) return false;
	if (p[1] < 1 || p[2] > 2 || p[5] < 1 || p[5] != p[6] || p[9] <= 0 ||
			p[10] < 1 || p[10] > p[11] || p[12] > p[11] || p[15] != 1 ||
			p[17] < 1 || p[17] > 6 || p[18] > 40 || p[19] > 10 ||
			p[20] < 1 || p[20] > 1000 || p[21] > 6) return false;
	day = int64_t(p[1]);
	difficulty = int64_t(p[2]);
	oaths = int64_t(p[3]);
	deadline = int64_t(p[5]);
	needed = int64_t(p[6]);
	point = {real_t(p[7]),real_t(p[8])};
	radius = p[9];
	budget = int64_t(p[10]);
	ceiling = int64_t(p[11]);
	west_budget = int64_t(p[12]);
	next = int64_t(p[15]);
	wave_count = int64_t(p[17]);
	extra = int64_t(p[18]);
	ladders = int64_t(p[19]);
	hp_percent = int64_t(p[20]);
	reserves = int64_t(p[21]);
	mana = int64_t(p[22]);
	gold = int64_t(p[26]);
	active = true;
	return true;
}

void NativeDefense::record(std::vector<int64_t> &out) const {
	if (!active) return;
	out.insert(out.end(),{deadline,complete,0,day,difficulty,oaths,raid,needed,held,blocked,
		scalar(point.x),scalar(point.y),scalar(radius),budget,ceiling,spent,west_budget,west_spent,
		waves,next,wave_count,extra,ladders,hp_percent,reserves,mana,gold});
}
} // namespace blackday
