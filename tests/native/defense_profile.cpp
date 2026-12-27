// Standalone ABI90 compatibility oracle for legacy profiles and the Baron extension.
#include "battle_defense_profile.hpp"
#include <iostream>
#include <limits>

namespace {
using namespace blackday::defense_profile;

// Historical NativeDefense::load formula from main 31a80b2. Keep this test
// independent of the production lookup table so feature drift fails at compile time.
constexpr uint64_t legacy(int mode) {
	const bool hard_story = mode == 39;
	const bool veteran = mode == 4 || hard_story;
	const bool crossroads = mode == 17;
	const bool sunken = mode == 27;
	const bool sortie = mode == 3 || mode == 10 || crossroads || sunken;
	const bool breakwater = mode == 18;
	const bool lock_ford = mode == 19;
	const bool baron_boss = mode == 38;
	const bool marshal = baron_boss || mode == 5 || breakwater || lock_ford;
	const bool beasts = mode == 8 || mode == 9 || mode == 10;
	const bool ferry = mode == 15;
	const bool reed = mode == 28;
	const bool snowbound = mode == 32;
	const bool evacuation = snowbound || reed || ferry || mode == 6 || mode == 12 || (beasts && !sortie);
	const bool dark_ford = mode == 14;
	const bool bridge = mode == 13 || dark_ford;
	const bool cargo = mode == 16;
	const bool bell = mode == 26;
	const bool burnt = mode == 33;
	const bool gates = burnt || mode == 11 || bridge || cargo || bell;
	const bool beacon = mode == 20;
	const bool sluice = mode == 25;
	const bool fen = reed || sunken || bell || sluice || mode == 24;
	const bool crown = mode == 29;
	const bool hollow = crown || fen || mode == 23;
	const bool hearth = mode == 34;
	const bool inland = hearth || mode == 23 || mode == 22;
	const bool well = inland || mode == 21;
	const bool ashwatch = mode == 31;
	const bool bank = mode == 36;
	const bool ram = bank || mode == 35;
	const bool horde = ram || hearth || burnt || snowbound || ashwatch || mode == 30;
	const bool company = (horde && !bank) || hollow || well || beacon || lock_ford || breakwater || crossroads || ferry || gates || mode == 12 || mode == 7 || mode == 9 || mode == 10;
	return (hard_story ? uint64_t(HardStory) : 0) | (veteran ? uint64_t(Veteran) : 0) |
		(crossroads ? uint64_t(Crossroads) : 0) | (sunken ? uint64_t(Sunken) : 0) |
		(sortie ? uint64_t(Sortie) : 0) | (marshal ? uint64_t(Marshal) : 0) |
		(lock_ford ? uint64_t(LockFord) : 0) | (baron_boss ? uint64_t(BaronBoss) : 0) |
		(beasts ? uint64_t(Beasts) : 0) | (ferry ? uint64_t(Ferry) : 0) |
		(reed ? uint64_t(Reed) : 0) | (snowbound ? uint64_t(Snowbound) : 0) |
		(evacuation ? uint64_t(Evacuation) : 0) | (dark_ford ? uint64_t(DarkFord) : 0) |
		(bridge ? uint64_t(Bridge) : 0) | (cargo ? uint64_t(Cargo) : 0) |
		(bell ? uint64_t(Bell) : 0) | (burnt ? uint64_t(Burnt) : 0) |
		(gates ? uint64_t(Gates) : 0) | (beacon ? uint64_t(Beacon) : 0) |
		(sluice ? uint64_t(Sluice) : 0) | (fen ? uint64_t(Fen) : 0) |
		(crown ? uint64_t(Crown) : 0) | (hollow ? uint64_t(Hollow) : 0) |
		(hearth ? uint64_t(Hearth) : 0) | (inland ? uint64_t(InlandWell) : 0) |
		(well ? uint64_t(Well) : 0) | (ashwatch ? uint64_t(Ashwatch) : 0) |
		(bank ? uint64_t(Bank) : 0) | (ram ? uint64_t(RamObjective) : 0) |
		(horde ? uint64_t(Horde) : 0) | (company ? uint64_t(Company) : 0);
}

constexpr bool equivalent() {
	for (int id = 1; id <= 39; ++id) {
		const auto profile = lookup(id);
		if (int(profile.mode) != id || profile.features != legacy(id)) return false;
	}
	return true;
}
static_assert(LAST_MODE == 40 && equivalent(), "Legacy defense profile or ABI90 extension changed");
static_assert(lookup(40).features == (Marshal | BaronBoss | SingleOfficerTemplates | OrderedFactionRuses));
static_assert(!lookup(40).has(Veteran) && !lookup(38).has(SingleOfficerTemplates));
static_assert(!lookup(38).has(OrderedFactionRuses));
static_assert(lookup(37).mode == Mode::Legacy37 && lookup(37).features == 0);
static_assert(lookup(36).has(RamObjective) && !lookup(36).has(Company));
static_assert(lookup(10).has(Beasts) && lookup(10).has(Sortie) && !lookup(10).has(Evacuation));

// lookup accepts the normalized word only. Yard and hungry raid offsets are
// separately validated and removed by the unchanged NativeDefense::load guards.
constexpr int invalid[] = {-100, -1, 0, 41, 63, 64, 65, 103, 128, 129, 193,
	std::numeric_limits<int>::min(), std::numeric_limits<int>::max()};
constexpr bool excludes_invalid() {
	for (int id : invalid) {
		const auto profile = lookup(id);
		if (profile.mode != Mode::Invalid || profile.features != 0) return false;
	}
	return true;
}
static_assert(excludes_invalid());
} // namespace

int main() {
	std::cout << "39 legacy defense profiles / 1248 feature facts and 13 invalid ids matched; separate mode40 officer capability\n";
}
