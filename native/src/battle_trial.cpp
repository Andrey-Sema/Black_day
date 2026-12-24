#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include "battle_structures.hpp"

#include <algorithm>

// The author's test mode (docs/TEST_MODE.md): gold, columns, repairs and outcomes on demand.
// TestCommand is refused outside a battle marked as a trial, and such a campaign is never
// verified, so none of this can touch an honest game. Every effect is an ordinary order of
// the journal: a saved battle replays it at the same tick.
namespace blackday {
namespace {
constexpr int64_t MOST_GOLD = 1000000;
constexpr int64_t DETACHMENT_TICKS = 100;
constexpr size_t MOST_STRIKES = 64;
} // namespace

bool NativeSiegeSession::Core::trial_allowed(const I &commands) const {
	if (winner >= 0 || commands.is_empty() || commands.size() % 4 || commands.size() > 256) return BD_NO;
	const bool defender = defense.active;
	auto strikes = trial.strikes.size();
	auto purse = trial.purse;
	for (int64_t i = 0; i < commands.size(); i += 4) {
		const auto kind = commands[i+1], amount = commands[i+2], side = commands[i+3];
		if (commands[i] != TRIAL || kind < 0 || kind >= TRIAL_KINDS || amount < 0 || amount > MOST_GOLD) return BD_NO;
		if (kind != TRY_STRIKE && side) return BD_NO;
		switch (kind) {
			case TRY_STRIKE:
				if (!defender || !amount || side < curtain::EAST || side > curtain::SOUTH ||
						curtain::row(map,curtain::Run(side)).empty() || ++strikes > MOST_STRIKES) return BD_NO;
				break;
			case TRY_ENEMY_GOLD:
				if (!defender || !amount || ++strikes > MOST_STRIKES) return BD_NO;
				break;
			case TRY_PURSE:
				if ((purse += amount) > MOST_GOLD) return BD_NO;
				break;
			case TRY_POWDER:
				if (w.supplies < 0) return BD_NO;
				break;
			case TRY_REPAIR:
				if (!defender) return BD_NO;
				break;
			case TRY_GUARD:
				if (amount > 1) return BD_NO;
				break;
			case TRY_WIN:
				if (defender && !defense.waves) return BD_NO;
				break;
			default:
				break;
		}
	}
	return true;
}

int64_t NativeSiegeSession::Core::trial_gift(const I &commands) {
	int64_t sum = 0;
	if (commands.is_empty() || commands[0] != TRIAL) return sum;
	for (int64_t i = 0; i < commands.size(); i += 4) if (commands[i+1] == TRY_ENEMY_GOLD) sum += commands[i+2];
	return sum;
}

// Gold of the enemy's purse that marches in now, from the east.
void NativeSiegeSession::Core::trial_march(int64_t gold) {
	if (gold <= 0) return;
	defense.budget -= gold;
	defense.ceiling -= gold;
	trial.strikes.push_back({gold,curtain::EAST,w.tick});
}

// A wave buys a fixed order of battle, however rich it is. What it could not spend of its share
// of the author's gift marches in behind it. [spent] is the purse spent before this wave.
void NativeSiegeSession::Core::trial_wave(int64_t spent) {
	if (trial.gift <= 0) return;
	auto &d = defense;
	const auto left = std::max<int64_t>(1,d.wave_count-d.waves+1); // this wave is counted already
	const auto share = trial.gift/left;
	trial.gift -= share;
	const auto idle = spent+(d.budget-spent)/left-d.spent-d.wave.reserve_gold;
	trial_march(std::clamp<int64_t>(idle,0,share));
}

void NativeSiegeSession::Core::trial_orders(const I &commands) {
	trial.used = true;
	for (int64_t i = 0; i < commands.size(); i += 4) {
		const auto kind = commands[i+1], amount = commands[i+2], side = commands[i+3];
		switch (kind) {
			case TRY_ENEMY_GOLD:
				// step() has already added it to the purse the next waves are bought from. The wave
				// on the field gets its share too: it marches at once, all of it with no wave left.
				trial.gift += amount;
				if (defense.waves && defense.next != w.tick) {
					const auto now = amount/(defense.wave_count-defense.waves+1);
					trial.gift -= now;
					trial_march(now);
				}
				break;
			case TRY_STRIKE:
				trial.strikes.push_back({amount,side,w.tick});
				break;
			case TRY_PURSE:
				trial.purse += amount;
				if (raid_hire_state.enabled) raid_hire_state.budget += amount;
				if (expedition.enabled) expedition.gold += amount;
				break;
			case TRY_POWDER:
				w.supplies += amount;
				break;
			case TRY_REPAIR:
				for (auto &s : w.sections) {
					if (s.field) continue;
					const bool rebuild = s.hp == 0;
					if (rebuild && occupied(s)) continue;
					s.hp = s.max_hp;
					s.heat_until = 0;
					if (!rebuild) continue;
					++w.passage_revision;
					set_standing(s,true);
				}
				for (auto &t : w.towers) if (t.hp > 0) t.hp = t.max_hp;
				keep_hp = keep_max_hp;
				break;
			case TRY_HEAL:
				for (auto &a : w.actors) if (a.alive && a.team == w.combat.player_team) a.hp = a.max_hp;
				break;
			case TRY_GUARD:
				w.combat.guarded = amount != 0;
				break;
			case TRY_SLAY:
				trial.slay = true;
				break;
			case TRY_WIN:
				trial.win = true;
				break;
			case TRY_LOSE:
				trial.lose = true;
				break;
			default:
				break;
		}
	}
}

// Any sum marches in: twelve squads and their engines at a time, five seconds apart, while the
// battle still has room for men. The rest of a purse that buys nobody is lost.
bool NativeSiegeSession::Core::trial_strikes() {
	auto &d = defense;
	if (trial.strikes.empty() || !d.waves) return true;
	for (auto &s : trial.strikes) {
		if (s.due > w.tick) continue;
		if (curtain::across(curtain::Run(s.side))) map.sides = true;
		DefensePlan plan;
		const auto paid = plan.strike(d,w,map,int(s.side),s.gold);
		trial_trim(d,roster,plan,MAX_ACTORS-TRIAL_ROOM-int64_t(w.actors.size()));
		if (plan.entries.empty()) {
			s.gold = 0;
			continue;
		}
		if (curtain::across(curtain::Run(s.side))) {
			BattleEvents events(w);
			BattleStructures(events).side_assault(plan.entries.front().lane);
		}
		if (!deploy_groups(plan.entries,false,false)) return BD_NO;
		s.gold -= paid;
		s.due = w.tick+DETACHMENT_TICKS;
	}
	auto &all = trial.strikes;
	all.erase(std::remove_if(all.begin(),all.end(),[](const auto &s) { return s.gold <= 0; }),all.end());
	return true;
}

// The end of the tick, before the dead leave the field and the outcome is read.
bool NativeSiegeSession::Core::trial_wonders() {
	if (!trial.slay && !trial.win && !trial.lose) return true;
	const auto enemy = 1-w.combat.player_team;
	if (trial.lose) {
		trial.lose = trial.win = false;
		if (defense.active) keep_hp = 0;
		else end = w.tick;
		return true;
	}
	if (trial.win && defense.active) {
		defense.waves = defense.wave_count;
		defense.wave.reserve_gold = 0;
		trial.strikes.clear();
		auto &evac = defense.evacuation;
		if (evac.enabled) evac.escaped = std::max(evac.escaped,evac.required);
		if (defense.gates) for (auto &s : w.sections) {
			if (s.field || !curtain::segment(map,size_t(s.key.id)).gate || s.hp > 0) continue;
			s.hp = s.max_hp;
			++w.passage_revision;
			set_standing(s,true);
		}
	} else if (trial.win) {
		keep_hp = 0;
	}
	if (trial.slay || defense.active) {
		BattleEvents events(w);
		for (auto &a : w.actors) {
			if (!a.alive || a.team != enemy) continue;
			auto &squad = w.squads[size_t(a.squad_id-1)];
			// Wards, guards and armor only take a share of a blow.
			for (int blow = 0; a.alive && blow < 8; ++blow) events.fell(a,squad);
			if (a.alive) return BD_NO;
		}
		for (auto &m : w.machines) {
			if (!defense.active || m.phase >= BattleMachine::SPENT) continue;
			m.hp = 0;
			m.phase = BattleMachine::DESTROYED;
		}
	}
	trial.slay = false;
	// A won siege goes on being cleared until the rules themselves declare it over.
	if (!defense.active) trial.win = false;
	return true;
}

void NativeSiegeSession::Core::trial_trim(const NativeDefense &d, const std::vector<Definition> &roster, DefensePlan &plan, int64_t room) {
	auto size = [&](const DefensePlan::Entry &e) {
		const auto type = e.engine ? -1 : d.troops[size_t(e.kind)].type;
		return type < 0 ? 0 : roster[size_t(type)].size;
	};
	int64_t total = 0;
	for (const auto &e : plan.entries) total += size(e);
	while (total > room && !plan.entries.empty()) {
		const auto last = plan.entries.back();
		total -= size(last);
		plan.entries.pop_back();
		// A ladder goes with its crew.
		if (!last.engine && last.kind == DefensePlan::CREW && !plan.entries.empty()) plan.entries.pop_back();
	}
	plan.east = std::min(plan.east,plan.entries.size());
}
} // namespace blackday
