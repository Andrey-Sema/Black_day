#include "battle_defense.hpp"
#include <godot_cpp/variant/rect2.hpp>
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

bool NativeDefense::load(const godot::PackedFloat64Array &header) {
	if (header.size() == 1 && header[0] == 0) return true;
	// Bit 64 of the mode: a day-one courtyard (SiegeSession.Defense.Town) on
	// top of the ordinary mode; the rest of the header is unchanged.
	godot::PackedFloat64Array p = header;
	if (p.size() >= 28 && p[0] >= HUNGRY_RAID_MODE) {
		const auto mode = p[0] - HUNGRY_RAID_MODE;
		if ((mode != 1 && mode != 1+YARD_MODE) || p[1] != 1 || p[4] != 1) return BD_NO;
		hungry_raid = true;
		p.set(0, mode);
	}
	town = p.size() >= 28 && p[0] > YARD_MODE && p[0] <= YARD_MODE + 39;
	if (town) p.set(0, p[0] - YARD_MODE);
	rules.yard = town;
	// 1 = reserve or raid; 2 = a day-one recruit defense without an opening task.
	// 3 = day-one Empire veteran sortie (independent objective camp).
	// 4 = plain veteran, independent adaptation and medic recruitment.
	// 5 = campaign ford with a rain front and a living imperial commander.
	// 6 = Baron pass with an evacuation and an unguarded barn.
	// 7 = Oathbound imperial field company; 8 = Wild Host port evacuation.
	// 9 / 10 = Oathbound Wild Host ford evacuation / sortie respectively.
	if (p.size() < 28 || !(p[0] >= 1 && p[0] <= 39 && p[0] == std::floor(p[0])) || !rules.load(p)) return BD_NO;
	hard_story = p[0] == 39;
	if (hard_story && (!town || p[1] < 1 || (p[2] != 1 && p[2] != 2) || !(p[3] >= 0 && p[3] <= 7) || p[4])) return BD_NO;
	veteran.enabled = p[0] == 4 || hard_story;
	crossroads = p[0] == 17; // dry palisade with a field camp, no barn or water
	sunken = p[0] == 27; // Fogged river, field camp, two independent shield escorts.
	sortie.enabled = p[0] == 3 || p[0] == 10 || crossroads || sunken;
	const bool breakwater = p[0] == 18; // coastal Oathbound marshal and two officers
	lock_ford = p[0] == 19; // dry weather, two shield officers, no barn
	baron_boss = p[0] == 38;
	if (baron_boss && (p[1] != 1 || p[2] != 1 || p[3] || p[4] || p[17] != 3)) return BD_NO;
	marshal.enabled = baron_boss || p[0] == 5 || breakwater || lock_ford;
	evacuation.beasts = p[0] == 8 || p[0] == 9 || p[0] == 10; // fogbound shore or sworn ford
	ferry = p[0] == 15; // fogbound river ford with a barn and a refugee column
	reed = p[0] == 28; // A civilian column and summonable undead share a night ford.
	snowbound = p[0] == 32; // Winter pass with a civilian crossing, not the Iron Pass sortie.
	evacuation.enabled = snowbound || reed || ferry || p[0] == 6 || p[0] == 12 || (evacuation.beasts && !sortie.enabled);
	dark_ford = p[0] == 14; // dedicated night weather, not a raid
	bridge = p[0] == 13 || dark_ford; // river ford without a barn
	cargo = p[0] == 16; // coastal palisade with wind and a mixed escort
	bell = p[0] == 26; // Hollow Host, wet outer palisade, two eastern gates.
	burnt = p[0] == 33; // Wind on a dry double perimeter with two shield captains.
	gates = burnt || p[0] == 11 || bridge || cargo || bell;
	beacon = p[0] == 20; // windy hill/pass, hold, two drill officers
	sluice = p[0] == 25; // Rain, an inland barn and a shield/war company.
	fen = reed || sunken || bell || sluice || p[0] == 24; // Hollow Host: a company on the ford.
	crown = p[0] == 29; // Night on the dry double perimeter, without a sortie.
	hollow = crown || fen || p[0] == 23;
	hearth = p[0] == 34; // A winter well can coexist with the barn on this dry perimeter.
	well.inland = hearth || p[0] == 23 || p[0] == 22;
	well.enabled = well.inland || p[0] == 21;
	ashwatch = p[0] == 31; // Fog, a barn and a mixed escort pair.
	bank = p[0] == 36;
	if (bank && (p[2] != 1 || p[3] || p[17] != 3)) return BD_NO;
	ram_objective = bank || p[0] == 35;
	horde = ram_objective || hearth || burnt || snowbound || ashwatch || p[0] == 30;
	company.enabled = (horde && !bank) || hollow || well.enabled || beacon || lock_ford || breakwater || crossroads || ferry || gates || p[0] == 12 || p[0] == 7 || p[0] == 9 || p[0] == 10; // Oathbound officer roster
	if (company.enabled && (p[2] != 2 || p[3] != 5 || p[17] != 3)) return BD_NO;
	raid = p[4] == 1;
	// A courtyard stands with any ordinary or faction mode (Town.fits).
	if (town && p[1] < 1) return BD_NO;
	reserve_task = (p[0] == 1 && !raid) || (hard_story && p[5] > 0);
	if (p[4] != int(raid) || (raid && p[0] != 1)) return BD_NO;
	for (int j = 1; j < 28; ++j) {
		if (!(std::abs(p[j]) <= 1000000)) return BD_NO;
		if (j >= 7 && j <= 9) continue;
		if (raid && j == 21 && p[j] == -1) continue;
		if (p[j] < 0 || p[j] != std::floor(p[j])) return BD_NO;
	}
	for (const auto j : {13,14,16,23,24,25,27}) if (p[j]) return BD_NO;
	if (raid) {
		if (p[5] || p[6] || p[7] || p[8] || p[9] || p[12] || p[17] != 1 || p[18] || p[19] || p[21] != -1) return BD_NO;
	} else if (reserve_task) {
		if (p[5] < 1 || p[5] != p[6] || p[9] <= 0) return BD_NO;
	} else {
		// Dread needs a distinct reserve roster and two officers.
		const bool hard = ((veteran.enabled && !hard_story) || company.enabled) && p[2] == 2 && p[3] == 5;
		const bool recruit_two = p[0] == 2 && p[2] == 0 && (p[3] == 1 || p[3] == 3);
		// A plain recruit day (mode 2) also stands on every later morning.
		// NIGHT_RAIDS only schedules nights; it does not change this daylight wave.
		// A plain veteran (mode 4) stands on later mornings too, with intel.
		if ((p[1] != 1 && !(p[1] >= 2 && (p[0] == 2 || hard_story || (p[0] == 4 && !hard)))) || (!hard && !hard_story && p[2] != int(faction_wave() || veteran.enabled)) ||
				(p[3] && !hard && !hard_story && !recruit_two && !(veteran.enabled && p[3] == 1) && !((p[0] == 2 || veteran.enabled) && p[3] == 2)) || p[5] || p[6] || p[7] || p[8] || p[9]) return BD_NO;
	}
	if (p[1] < 1 || p[2] > 2 ||
			p[10] < 1 || p[10] > p[11] || p[12] > p[11] || p[15] != 1 ||
			p[17] < 1 || p[17] > 6 || p[18] > 40 || p[19] > 10 ||
			p[20] < 1 || p[20] > 1000 || p[21] > 6) return BD_NO;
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
	commanded = true;
	return true;
}

// Outbuildings keep a landing clear, not a movement path. A destroyed
// one is no longer an obstacle, but remains present for settlement.
bool NativeDefense::clear(godot::Vector2 landing, double margin) const {
	for (const auto &b : yard) {
		const godot::Rect2 footprint(b.point - half_size,half_size * 2.0f);
		if (b.hp > 0 && footprint.grow(real_t(margin)).has_point(landing)) return BD_NO;
	}
	return true;
}

void NativeDefense::record(std::vector<int64_t> &out) const {
	if (!active) return;
	if (raid) {
		out.insert(out.end(),{day,difficulty,oaths,raid,budget,ceiling,spent,waves,next,extra,mana,gold,smoke_id});
		return;
	}
	if (reserve_task) out.insert(out.end(),{deadline,complete,0});
	else out.push_back(-1);
	out.insert(out.end(),{day,difficulty,oaths,raid});
	if (reserve_task) out.insert(out.end(),{needed,held,blocked,scalar(point.x),scalar(point.y),scalar(radius)});
	out.insert(out.end(),{budget,ceiling,spent,west_budget,west_spent,
		waves,next,wave_count,extra,ladders,hp_percent,reserves,mana,gold});
}
} // namespace blackday
