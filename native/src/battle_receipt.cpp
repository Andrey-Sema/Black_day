#include "native_siege_session.h"

namespace blackday {
// One immutable boundary result after finish_assault_tick. No repeated scene
// updates, no dependency on the diagnostic snapshot's field layout. A read
// alone does not consume the result: failed eligibility checks can be retried.
godot::Dictionary NativeSiegeSession::receipt(int64_t generation, int64_t tick) const {
	godot::Dictionary out;
	const auto &c = core_;
	const auto &w = c.w;
	if (!c.expedition.imported || generation <= 0 || uint64_t(generation) != w.generation ||
			w.mode != BattleState::Mode::AUTHORITATIVE || w.aborted ||
			tick != w.tick || c.winner < 0) return out;
	out["version"] = 1;
	out["generation"] = generation;
	out["tick"] = tick;
	out["winner"] = c.winner;
	out["events"] = event_count_;
	out["powder"] = w.supplies;
	out["defender_powder"] = w.defender_powder;
	out["kills"] = w.kills;
	out["powder_spent"] = w.powder_spent;
	out["warehouse_lost"] = w.warehouse_lost;
	out["bounty"] = w.bounty;
	out["crystals"] = w.crystals;
	out["shooter_gold"] = w.shooter_gold;
	out["spent"] = c.expedition.spent;
	out["camp_spent"] = c.camp_works.spent;
	out["engines"] = c.expedition.bought;
	out["keep_hp"] = c.keep_hp;
	out["warehouse"] = w.powder_hp;
	I walls, towers, traps, squads, troops;
	for (const auto &s : w.sections) walls.append(s.hp);
	for (const auto &t : w.towers) {
		towers.append(t.key.id);
		towers.append(t.hp);
		towers.append(t.aim);
	}
	for (const auto &t : w.traps) {
		traps.append(t.key.id);
		traps.append(t.hp);
	}
	for (size_t i = 0; i < w.squads.size(); ++i) {
		const auto &s = w.squads[i];
		squads.append(s.team);
		squads.append(s.spirit.initial);
		squads.append(s.routed);
		squads.append(s.spirit.escaped);
		squads.append(c.talk.active() ? c.talk.speakers[i].awareness : 0);
	}
	// The immutable actor arena retains each original slot even after deaths.
	for (const auto &a : w.actors) {
		troops.append(a.squad_id);
		troops.append(a.def_id);
		troops.append(a.alive ? a.hp : 0);
		troops.append(a.max_hp);
	}
	out["walls"] = walls;
	out["towers"] = towers;
	out["traps"] = traps;
	out["squads"] = squads;
	out["troops"] = troops;
	return out;
}

} // namespace blackday
