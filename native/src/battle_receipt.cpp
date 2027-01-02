#include "native_siege_session.h"
#include "battle_ring.hpp"
#include <godot_cpp/variant/packed_vector2_array.hpp>

namespace blackday {
// One immutable boundary result after finish_assault_tick. No repeated scene
// updates, no dependency on the diagnostic snapshot's field layout. A read
// alone does not consume the result: failed eligibility checks can be retried.
godot::Dictionary NativeSiegeSession::receipt(int64_t generation, int64_t tick) const {
	godot::Dictionary out;
	const auto &c = core_;
	const auto &w = c.w;
	if ((!c.expedition.imported && !c.defense.active) || generation <= 0 || uint64_t(generation) != w.generation ||
			w.mode != BattleState::Mode::AUTHORITATIVE || w.aborted ||
			tick != w.tick || c.winner < 0) return out;
	out["version"] = 2;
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
	if (c.trial.used) out["trial_purse"] = c.trial.purse;
	out["spent"] = c.expedition.spent;
	out["camp_spent"] = c.camp_works.spent;
	out["engines"] = c.expedition.bought;
	out["keep_hp"] = c.keep_hp;
	out["keep_max_hp"] = c.keep_max_hp;
	out["warehouse"] = w.powder_hp;
	I camp_hp;
	godot::PackedVector2Array camp_sites;
	for (auto id : c.camp_works.ids) {
		if (id < 0 || size_t(id) > w.machines.size()) return {};
		const auto *work = id ? &w.machines[size_t(id - 1)] : nullptr;
		camp_hp.append(work ? work->hp : -1);
		camp_sites.append(work ? work->position : godot::Vector2());
	}
	out["camp_hp"] = camp_hp;
	out["camp_sites"] = camp_sites;
	out["camp_stock"] = c.camp_works.stock;
	I walls, towers, traps, squads, troops;
	for (const auto &s : w.sections) if (!s.field) walls.append(s.hp);
	if (!c.ramparts.walls.empty()) {
		I field;
		for (const auto &wall : c.ramparts.walls) {
			field.append(wall.id);
			field.append(w.sections[wall.section].hp);
		}
		out["field_walls"] = field;
	}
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
	// Whoever got away from a castle given up lives on; whoever stayed behind does not.
	std::vector<bool> away(w.actors.size());
	for (const auto id : c.script.left) away[size_t(id-1)] = true;
	const bool given_up = c.script.outcome == Core::Script::AWAY;
	const auto lives_in_receipt = [&](const auto &a) {
		return away[size_t(a.key.id-1)] || (a.alive && !(given_up && a.team == 0));
	};
	for (const auto &a : w.actors) {
		troops.append(a.squad_id);
		troops.append(a.def_id);
		troops.append(lives_in_receipt(a) ? a.hp : 0);
		troops.append(a.max_hp);
	}
	if (c.defense.active) {
		const auto &d = c.defense;
		if (!d.ready || !d.waves) return {};
		out["raid"] = d.raid;
		if (d.raid) out["raid_hires_v1"] = c.raid_ledger();
		out["king_arrived"] = d.incident.arrived;
		I yard, disabled;
		for (const auto &b : d.yard) {
			yard.append(b.name);
			yard.append(b.hp);
		}
		for (const auto name : d.sabotaged) disabled.append(name);
		out["yard"] = yard;
		out["sabotage"] = disabled;
		out["king_at"] = d.incident.king_at;
		if (d.barn.gold) out["barn_taken"] = d.barn.taken;
		out["lost_squads"] = d.incident.lost;
		I stations, fallen, buildings, tents, camp_health;
		godot::PackedVector2Array anchors, graves;
		for (const auto &s : w.squads) {
			anchors.append(s.anchor);
			stations.append(c.public_section(s.wall_section));
		}
		for (const auto &corpse : w.corpses) {
			graves.append(corpse.position);
			fallen.append(corpse.def_id);
			fallen.append(corpse.team);
			fallen.append(corpse.tick);
		}
		for (const auto value : d.wave.buildings) buildings.append(value);
		for (const auto &t : d.wave.tents) {
			tents.append(t.branch);
			tents.append(t.level);
			tents.append(t.cost);
		}
		for (const auto &m : w.machines) {
			if (d.sortie.enabled && m.key.id == 1) out["sortie_hp"] = m.hp;
			else if (m.action == BattleMachine::CAMP) camp_health.append(m.hp);
		}
		if (d.hollow) out["raised"] = c.front_abilities.raised;
		if (c.castle.enabled) out["castle"] = c.castle_record();
		if (c.script.enabled) out["script"] = c.script_record();
		if (c.script.exact) out["script_plan_v1"] = c.script_plan_record();
		if (d.well.enabled) {
			out["well_taint"] = d.well.taint;
			out["well_lost"] = d.well.lost();
		}
		if (d.evacuation.enabled) out["evacuated"] = d.evacuation.escaped;
		if (d.ram_objective) {
			if (d.boss_engine <= 0 || size_t(d.boss_engine) > w.machines.size()) return {};
			const auto &ram = w.machines[size_t(d.boss_engine - 1)];
			if (ram.action != BattleMachine::RAM || ram.key.id != d.boss_engine) return {};
			I boss;
			for (int64_t value : {ram.key.id, ram.look, ram.target_section, ram.hp, int64_t(ram.phase)}) boss.append(value);
			out["boss_engine"] = boss;
			out["boss_position"] = ram.position;
		}
		if (d.marshal.enabled) {
			out["boss_squad"] = d.marshal.squad;
			out["boss_fell"] = d.marshal.squad > 0 && w.squads[size_t(d.marshal.squad-1)].members.empty();
		}
		out["anchors"] = anchors;
		out["stations"] = stations;
		I post_seats;
		if (c.shared_posts) {
			for (const auto &actor : w.actors) {
				// A company left behind during a successful evacuation is lost in
				// the terminal army even if the arena still has it manning a post.
				// Evacuated actors are no longer on the wall, either.
				if (!actor.alive || actor.team || actor.squad_id < 1 || !lives_in_receipt(actor)) continue;
				const auto &s = w.squads[size_t(actor.squad_id - 1)];
				if (!s.shared_wall_slots) continue;
				int64_t seat = -1;
				for (auto id : s.wall_modules) {
					for (int local = 0; local < 4; ++local) {
						if (actor.position == curtain::slot(c.map,w.sections[size_t(id)],local))
							seat = c.public_section(id) * 4 + local;
					}
				}
				if (seat < 0) return {};
				post_seats.append(actor.key.id);
				post_seats.append(seat);
			}
		}
		out["shared_post_seats"] = post_seats;
		out["graves"] = graves;
		out["fallen"] = fallen;
		out["buildings"] = buildings;
		out["tents"] = tents;
		out["camp_health"] = camp_health;
		out["stakes"] = d.wave.stakes;
		out["camp_day"] = d.day;
		out["gate_broken"] = d.incident.broken;
		out["fallen_count"] = d.incident.fallen;
		if (d.reserve_task) out["opening_complete"] = d.complete;
		if (c.convoy.enabled) out["opening_complete"] = c.convoy.complete;
		out["mana"] = d.mana;
		out["found_gold"] = w.find.amount;
		out["rng"] = int64_t(w.rng_state);
	}
	out["walls"] = walls;
	out["towers"] = towers;
	out["traps"] = traps;
	out["squads"] = squads;
	out["troops"] = troops;
	return out;
}

} // namespace blackday
