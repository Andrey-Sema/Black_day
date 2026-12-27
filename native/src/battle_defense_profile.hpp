#pragma once
#include <cstdint>

namespace blackday::defense_profile {

// ABI90 mode word: legacy ABI89 modes plus explicit Baron composition.
// These are historical *profiles*, not individual feature bits. Some mode IDs
// are tied to old authored fronts; keep this adapter at the wire boundary.
enum class Mode : int {
	Invalid = 0,
	ReserveOrRaid = 1,
	Recruit = 2,
	EmpireSortie = 3,
	Veteran = 4,
	RainFordCommander = 5,
	BaronEvacuation = 6,
	EmpireCompany = 7,
	BeastsCoastEvacuation = 8,
	BeastsFordEvacuation = 9,
	BeastsFordSortie = 10,
	EmpireRiverGates = 11,
	EmpireRiverEvacuation = 12,
	EmpireFordGates = 13,
	DarkFordGates = 14,
	FerryEvacuation = 15,
	CargoGates = 16,
	CrossroadsSortie = 17,
	BreakwaterCommander = 18,
	LockFordCommander = 19,
	BeaconHold = 20,
	Well = 21,
	InlandWell = 22,
	HollowInlandWell = 23,
	FenCompany = 24,
	SluiceCompany = 25,
	BellGates = 26,
	SunkenSortie = 27,
	ReedEvacuation = 28,
	CrownCompany = 29,
	HordeCompany = 30,
	AshwatchCompany = 31,
	SnowboundEvacuation = 32,
	BurntGates = 33,
	HearthWell = 34,
	HordeRam = 35,
	BankRam = 36,
	Legacy37 = 37, // no current host encoder; preserve the historical decoder range
	BaronBoss = 38,
	HardStory = 39,
	BaronRoster = 40,
};

// Independent feature facts consumed by the existing native loaders and systems.
// Existing legal combinations remain exactly as specified by the legacy profile.
enum Feature : uint64_t {
	HardStory = uint64_t{1} << 0,
	Veteran = uint64_t{1} << 1,
	Crossroads = uint64_t{1} << 2,
	Sunken = uint64_t{1} << 3,
	Sortie = uint64_t{1} << 4,
	Marshal = uint64_t{1} << 5,
	LockFord = uint64_t{1} << 6,
	BaronBoss = uint64_t{1} << 7,
	Beasts = uint64_t{1} << 8,
	Ferry = uint64_t{1} << 9,
	Reed = uint64_t{1} << 10,
	Snowbound = uint64_t{1} << 11,
	Evacuation = uint64_t{1} << 12,
	DarkFord = uint64_t{1} << 13,
	Bridge = uint64_t{1} << 14,
	Cargo = uint64_t{1} << 15,
	Bell = uint64_t{1} << 16,
	Burnt = uint64_t{1} << 17,
	Gates = uint64_t{1} << 18,
	Beacon = uint64_t{1} << 19,
	Sluice = uint64_t{1} << 20,
	Fen = uint64_t{1} << 21,
	Crown = uint64_t{1} << 22,
	Hollow = uint64_t{1} << 23,
	Hearth = uint64_t{1} << 24,
	InlandWell = uint64_t{1} << 25,
	Well = uint64_t{1} << 26,
	Ashwatch = uint64_t{1} << 27,
	Bank = uint64_t{1} << 28,
	RamObjective = uint64_t{1} << 29,
	Horde = uint64_t{1} << 30,
	Company = uint64_t{1} << 31,
	SingleOfficerTemplates = uint64_t{1} << 32,
	OrderedFactionRuses = uint64_t{1} << 33,
};

struct Profile {
	Mode mode;
	uint64_t features;
	constexpr bool has(Feature feature) const { return (features & feature) != 0; }
};

// Explicit compatibility table. Do not widen admission by composing arbitrary flags
// at this boundary: NativeDefense::load still validates the actual packet.
inline constexpr Profile LEGACY_PROFILES[] = {
	{Mode::Invalid, 0},
	{Mode::ReserveOrRaid, 0},
	{Mode::Recruit, 0},
	{Mode::EmpireSortie, Sortie},
	{Mode::Veteran, Veteran},
	{Mode::RainFordCommander, Marshal},
	{Mode::BaronEvacuation, Evacuation},
	{Mode::EmpireCompany, Company},
	{Mode::BeastsCoastEvacuation, Beasts | Evacuation},
	{Mode::BeastsFordEvacuation, Beasts | Evacuation | Company},
	{Mode::BeastsFordSortie, Sortie | Beasts | Company},
	{Mode::EmpireRiverGates, Gates | Company},
	{Mode::EmpireRiverEvacuation, Evacuation | Company},
	{Mode::EmpireFordGates, Bridge | Gates | Company},
	{Mode::DarkFordGates, DarkFord | Bridge | Gates | Company},
	{Mode::FerryEvacuation, Ferry | Evacuation | Company},
	{Mode::CargoGates, Cargo | Gates | Company},
	{Mode::CrossroadsSortie, Crossroads | Sortie | Company},
	{Mode::BreakwaterCommander, Marshal | Company},
	{Mode::LockFordCommander, Marshal | LockFord | Company},
	{Mode::BeaconHold, Beacon | Company},
	{Mode::Well, Well | Company},
	{Mode::InlandWell, InlandWell | Well | Company},
	{Mode::HollowInlandWell, Hollow | InlandWell | Well | Company},
	{Mode::FenCompany, Fen | Hollow | Company},
	{Mode::SluiceCompany, Sluice | Fen | Hollow | Company},
	{Mode::BellGates, Bell | Gates | Fen | Hollow | Company},
	{Mode::SunkenSortie, Sunken | Sortie | Fen | Hollow | Company},
	{Mode::ReedEvacuation, Reed | Evacuation | Fen | Hollow | Company},
	{Mode::CrownCompany, Crown | Hollow | Company},
	{Mode::HordeCompany, Horde | Company},
	{Mode::AshwatchCompany, Ashwatch | Horde | Company},
	{Mode::SnowboundEvacuation, Snowbound | Evacuation | Horde | Company},
	{Mode::BurntGates, Burnt | Gates | Horde | Company},
	{Mode::HearthWell, Hearth | InlandWell | Well | Horde | Company},
	{Mode::HordeRam, RamObjective | Horde | Company},
	{Mode::BankRam, Bank | RamObjective | Horde},
	{Mode::Legacy37, 0},
	{Mode::BaronBoss, Marshal | BaronBoss},
	{Mode::HardStory, HardStory | Veteran},
	{Mode::BaronRoster, Marshal | BaronBoss | SingleOfficerTemplates | OrderedFactionRuses},
};

inline constexpr int LAST_MODE = int(Mode::BaronRoster);
static_assert(sizeof(LEGACY_PROFILES) / sizeof(Profile) == LAST_MODE + 1);

constexpr Profile lookup(int mode) {
	return mode >= 1 && mode <= LAST_MODE ? LEGACY_PROFILES[mode] : LEGACY_PROFILES[0];
}

// Guard against inserting or reordering a legacy row by accident.
constexpr bool ordered() {
	for (int id = 1; id <= LAST_MODE; ++id) {
		if (int(lookup(id).mode) != id) return false;
	}
	return true;
}
static_assert(ordered());
} // namespace blackday::defense_profile
