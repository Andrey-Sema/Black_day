#include "battle_defense.hpp"
#include "battle_defense_profile.hpp"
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
	using defense_profile::Feature;
	using defense_profile::Mode;
	if (header.size() == 1 && header[0] == 0) return true;
	// Bit 64 of the mode: a day-one courtyard (SiegeSession.Defense.Town) on
	// top of the ordinary mode; the rest of the header is unchanged.
	godot::PackedFloat64Array p = header;
	if (p.size() >= 28 && p[0] >= HUNGRY_RAID_MODE) {
		const auto mode = p[0] - HUNGRY_RAID_MODE;
		if ((mode != int(Mode::ReserveOrRaid) && mode != int(Mode::ReserveOrRaid)+YARD_MODE) || p[1] != 1 || p[4] != 1) return BD_NO;
		hungry_raid = true;
		p.set(0, mode);
	}
	town = p.size() >= 28 && p[0] > YARD_MODE && p[0] <= YARD_MODE + defense_profile::LAST_MODE;
	if (town) p.set(0, p[0] - YARD_MODE);
	rules.yard = town;
	// Normalize the historical mode into feature facts once, after validating
	// the same wire range/shape. Later guards still check the actual packet.
	if (p.size() < 28 || !(p[0] >= 1 && p[0] <= defense_profile::LAST_MODE && p[0] == std::floor(p[0])) || !rules.load(p)) return BD_NO;
	const auto profile = defense_profile::lookup(int(p[0]));
	const Mode mode = profile.mode;
	hard_story = profile.has(Feature::HardStory);
	single_officer_templates = profile.has(Feature::SingleOfficerTemplates);
	ordered_faction_ruses = profile.has(Feature::OrderedFactionRuses);
	if (hard_story && (!town || p[1] < 1 || (p[2] != 1 && p[2] != 2) || !(p[3] >= 0 && p[3] <= 7) || p[4])) return BD_NO;
	veteran.enabled = profile.has(Feature::Veteran);
	crossroads = profile.has(Feature::Crossroads);
	sunken = profile.has(Feature::Sunken);
	sortie.enabled = profile.has(Feature::Sortie);
	lock_ford = profile.has(Feature::LockFord);
	baron_boss = profile.has(Feature::BaronBoss);
	if (baron_boss && (p[1] != 1 || p[2] != 1 || p[3] || p[4] || p[17] != 3)) return BD_NO;
	marshal.enabled = profile.has(Feature::Marshal);
	evacuation.beasts = profile.has(Feature::Beasts);
	ferry = profile.has(Feature::Ferry);
	reed = profile.has(Feature::Reed);
	snowbound = profile.has(Feature::Snowbound);
	evacuation.enabled = profile.has(Feature::Evacuation);
	dark_ford = profile.has(Feature::DarkFord);
	bridge = profile.has(Feature::Bridge);
	cargo = profile.has(Feature::Cargo);
	bell = profile.has(Feature::Bell);
	burnt = profile.has(Feature::Burnt);
	gates = profile.has(Feature::Gates);
	beacon = profile.has(Feature::Beacon);
	sluice = profile.has(Feature::Sluice);
	fen = profile.has(Feature::Fen);
	crown = profile.has(Feature::Crown);
	hollow = profile.has(Feature::Hollow);
	hearth = profile.has(Feature::Hearth);
	well.inland = profile.has(Feature::InlandWell);
	well.enabled = profile.has(Feature::Well);
	ashwatch = profile.has(Feature::Ashwatch);
	bank = profile.has(Feature::Bank);
	if (bank && (p[2] != 1 || p[3] || p[17] != 3)) return BD_NO;
	ram_objective = profile.has(Feature::RamObjective);
	horde = profile.has(Feature::Horde);
	company.enabled = profile.has(Feature::Company);
	if (company.enabled && (p[2] != 2 || p[3] != 5 || p[17] != 3)) return BD_NO;
	raid = p[4] == 1;
	// A courtyard stands with any ordinary or faction mode (Town.fits).
	if (town && p[1] < 1) return BD_NO;
	reserve_task = (mode == Mode::ReserveOrRaid && !raid) || (hard_story && p[5] > 0);
	if (p[4] != int(raid) || (raid && mode != Mode::ReserveOrRaid)) return BD_NO;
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
		const bool recruit_two = mode == Mode::Recruit && p[2] == 0 && (p[3] == 1 || p[3] == 3);
		// A plain recruit day (mode 2) also stands on every later morning.
		// NIGHT_RAIDS only schedules nights; it does not change this daylight wave.
		// A plain veteran (mode 4) stands on later mornings too, with intel.
		if ((p[1] != 1 && !(p[1] >= 2 && (mode == Mode::Recruit || hard_story || (mode == Mode::Veteran && !hard)))) || (!hard && !hard_story && p[2] != int(faction_wave() || veteran.enabled)) ||
				(p[3] && !hard && !hard_story && !recruit_two && !(veteran.enabled && p[3] == 1) && !((mode == Mode::Recruit || veteran.enabled) && p[3] == 2)) || p[5] || p[6] || p[7] || p[8] || p[9]) return BD_NO;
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
