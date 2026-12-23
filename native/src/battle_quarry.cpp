#include "battle_ring.hpp"
#include "battle_structures.hpp"
#include "native_siege_session.h"

namespace blackday {
namespace {
bool whole(double v, double lo, double hi) { return v >= lo && v <= hi && v == std::floor(v); }
constexpr int64_t PERIOD = 60; // SiegeQuarry.PERIOD: a worker's minute of work is spread evenly
} // namespace

// [quarry workers, ticks between fires, a worker's share of stone, of a building, the gates
// wait for the smithy, percent of a mercenary squad's losses it leaves at]; per building of
// the yard [full health, the gates' repair needs it]; then per squad of note [its id,
// a mercenary company, does not fear the undead, percent more against engines].
bool NativeSiegeSession::town_work(int64_t generation, const F &data) {
	auto &c = core_;
	auto &t = c.defense.work;
	const auto sites = c.defense.yard.size();
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || t.enabled || size_t(data.size()) < 6 + 2 * sites ||
			!whole(data[0],0,60) || !whole(data[1],1,100000) || !whole(data[2],1,1e6) || !whole(data[3],1,1e6) ||
			!whole(data[4],0,1) || !whole(data[5],1,100)) return false;
	std::vector<NativeDefense::Work::Site> plots;
	int64_t at = 6;
	for (size_t i = 0; i < sites; ++i, at += 2) {
		if (!whole(data[at],1,1e9) || data[at] < c.defense.yard[i].hp || !whole(data[at + 1],0,1)) return false;
		plots.push_back({int64_t(data[at]),data[at + 1] != 0});
	}
	std::vector<uint8_t> hired(c.w.squads.size()), fearless(c.w.squads.size());
	if ((data.size() - at) % 4) return false;
	for (int64_t i = at; i < data.size(); i += 4) {
		if (!whole(data[i],1,double(hired.size())) || c.w.squads[size_t(data[i] - 1)].team != 0 ||
				!whole(data[i + 1],0,1) || !whole(data[i + 2],0,1) || !whole(data[i + 3],0,1000)) return false;
	}
	for (; at < data.size(); at += 4) {
		const auto squad = size_t(data[at] - 1);
		hired[squad] = data[at + 1] != 0;
		fearless[squad] = data[at + 2] != 0;
		c.w.squads[squad].drill.engine_percent = int64_t(data[at + 3]);
	}
	t = {true,int64_t(data[0]),int64_t(data[1]),int64_t(data[2]),int64_t(data[3]),int64_t(data[5]),
			data[4] != 0,std::move(plots),std::move(hired),std::move(fearless)};
	return true;
}

// SiegeQuarry.update: every worker puts out one fire when it is time for that, and otherwise
// mends the most damaged tower or wall, or a building of the yard when the walls are whole.
void NativeSiegeSession::Core::quarry() {
	const auto &t = defense.work;
	if (!t.enabled || t.workers <= 0 || w.tick % PERIOD) return;
	int64_t left = t.workers;
	if (w.tick % t.fire_ticks < PERIOD) left -= douse(left);
	while (left-- > 0) mend();
}

int64_t NativeSiegeSession::Core::douse(int64_t workers) {
	int64_t used = 0;
	const auto out = [&](int64_t &heat) {
		if (used >= workers || heat <= w.tick) return;
		heat = w.tick;
		++used;
	};
	for (auto &tower : w.towers) if (tower.hp > 0 && !tower.on_field) out(tower.heat_until);
	for (auto &s : w.sections) if (s.flammable_gate && s.hp > 0) out(s.heat_until);
	if (w.powder_hp > 0) out(w.powder_heat);
	if (used) {
		BattleEvents events(w);
		BattleStructures(events).quarry_fires(used);
	}
	return used;
}

void NativeSiegeSession::Core::mend() {
	const auto &t = defense.work;
	BattleTower *tower = nullptr;
	int64_t tower_gap = 0;
	const auto fixed = w.towers.size() - size_t(turrets.count);
	for (size_t i = 0; i < fixed; ++i) {
		auto &one = w.towers[i];
		const auto gap = one.max_hp - one.hp;
		if (one.on_field || one.hp <= 0 || gap <= tower_gap || one.struck_until > w.tick || one.heat_until > w.tick ||
				w.sections[size_t(one.section)].captured) continue;
		tower = &one;
		tower_gap = gap;
	}
	bool shut = t.smithy_idle;
	for (size_t i = 0; i < t.sites.size(); ++i) shut = shut || (t.sites[i].forge && defense.yard[i].hp <= 0);
	BattleSection *wall = nullptr;
	int64_t wall_gap = 0;
	for (auto &s : w.sections) {
		const auto gap = s.max_hp - s.hp;
		if (s.field || s.hp <= 0 || gap <= wall_gap || s.captured || s.heat_until > w.tick ||
				(s.flammable_gate && shut)) continue;
		wall = &s;
		wall_gap = gap;
	}
	if (tower && tower_gap >= wall_gap) {
		tower->hp = std::min(tower->max_hp,tower->hp + t.stone);
		return;
	}
	if (wall) {
		wall->hp = std::min(wall->max_hp,wall->hp + t.stone);
		return;
	}
	for (size_t i = 0; i < t.sites.size(); ++i) {
		auto &site = defense.yard[i];
		if (site.hp <= 0 || site.hp >= t.sites[i].full) continue;
		site.hp = std::min(t.sites[i].full,site.hp + t.timber);
		return;
	}
}

// TownDrill.mercenaries_quit: paid to fight, not to die.
bool NativeSiegeSession::Core::mercenaries_quit(size_t squad, int64_t initial) const {
	const auto &t = defense.work;
	if (!t.enabled || squad >= t.hired.size() || !t.hired[squad] || initial <= 0) return false;
	return (initial - int64_t(w.squads[squad].members.size())) * 100 > initial * t.flee_percent;
}
} // namespace blackday
