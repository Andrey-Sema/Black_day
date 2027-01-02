#include "native_siege_session.h"
#include "battle_events.hpp"
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <cstring>

namespace blackday {
namespace {
using godot::Dictionary;
using godot::PackedFloat64Array;

int64_t raw(double v) {
	int64_t result;
	std::memcpy(&result,&v,sizeof(result));
	return result;
}

// Separate, versioned presentation rows. Never serialize bit-exact replay
// diagnostics here; entity ids and visual timers all fit exactly in 53 bits.
// Gathered in plain memory and copied once: a packed array checks its owner on every push.
struct Rows {
	std::vector<double> values;
	bool is_empty() const { return values.empty(); }
	PackedFloat64Array packed() const {
		PackedFloat64Array out;
		out.resize(int64_t(values.size()));
		if (!values.empty()) std::memcpy(out.ptrw(),values.data(),values.size() * sizeof(double));
		return out;
	}
};
template<class... T>
void row(Rows &buffer, T... values) {
	buffer.values.insert(buffer.values.end(),{static_cast<double>(values)...});
}
constexpr size_t ACTOR = 23, SQUAD = 26;

template<class Out, class T>
Out packed(const std::vector<T> &values) {
	Out out;
	out.resize(int64_t(values.size()));
	if (!values.empty()) std::memcpy(out.ptrw(),values.data(),values.size() * sizeof(T));
	return out;
}

bool differs(const double *a, const double *b, std::initializer_list<int> columns) {
	for (const int i : columns) if (a[i] != b[i]) return true;
	return false;
}

// What a reader holding the previous state must touch. Both lists of rows go up by id.
void actor_changes(Dictionary &out, const std::vector<double> &before, const std::vector<double> &now) {
	static const std::vector<double> nobody(ACTOR,-1.0);
	std::vector<int32_t> gone, facts, moves, steps, guards;
	std::vector<godot::Vector2> places;
	size_t old = 0;
	for (size_t at=0;at<now.size();at+=ACTOR) {
		const double *r = &now[at];
		while (old < before.size() && before[old] < r[0]) {
			gone.push_back(int32_t(before[old]));
			old += ACTOR;
		}
		const bool known = old < before.size() && before[old] == r[0];
		const double *b = known ? &before[old] : nobody.data();
		if (known) old += ACTOR;
		const auto index = int32_t(at / ACTOR);
		if (!known || differs(r,b,{1,2,3,4,5,8,11,12,14,15,16,17})) facts.push_back(index);
		if (!known || differs(r,b,{6,7,9,10,21,22})) {
			moves.push_back(index);
			places.push_back({float(r[6]),float(r[7])});
			places.push_back({float(r[21]),float(r[22])});
			places.push_back({float(r[9]),float(r[10])});
		}
		if (!known || differs(r,b,{18,19})) steps.insert(steps.end(),{index,int32_t(r[18]),int32_t(r[19])});
		if (!known || differs(r,b,{13,20})) guards.insert(guards.end(),{index,int32_t(r[13]),int32_t(r[20])});
	}
	for (;old < before.size();old+=ACTOR) gone.push_back(int32_t(before[old]));
	using Ints = godot::PackedInt32Array;
	out["actor_gone"] = packed<Ints>(gone);
	out["actor_facts"] = packed<Ints>(facts);
	out["actor_moves"] = packed<Ints>(moves);
	out["actor_places"] = packed<godot::PackedVector2Array>(places);
	out["actor_steps"] = packed<Ints>(steps);
	out["actor_guards"] = packed<Ints>(guards);
}

godot::PackedInt32Array squad_changes(const std::vector<double> &before, const std::vector<double> &now) {
	std::vector<int32_t> rows;
	size_t old = 0;
	for (size_t at=0;at<now.size();at+=SQUAD) {
		while (old < before.size() && before[old] < now[at]) old += SQUAD;
		const bool same = old < before.size() && std::equal(&now[at],&now[at]+SQUAD,&before[old]);
		if (!same) rows.push_back(int32_t(at / SQUAD));
	}
	return packed<godot::PackedInt32Array>(rows);
}
} // namespace

bool NativeSiegeSession::connected(int64_t generation) const {
	const auto &w = core_.w;
	return w.publish && w.mode == BattleState::Mode::AUTHORITATIVE && !w.aborted &&
			generation > 0 && uint64_t(generation) == w.generation;
}

int64_t NativeSiegeSession::published_winner(int64_t generation) const {
	return connected(generation) ? core_.winner : -2;
}

bool NativeSiegeSession::accepts(int64_t generation,int64_t tick,const I &commands) {
	const auto &w = core_.w;
	if (!connected(generation) || tick != w.tick+1 || core_.winner >= 0 ||
			messages_.size() >= DISPLAY_HIGH_WATER || commands.is_empty()) return BD_NO;
	if (core_.defense.active)
		return core_.defense.ready && core_.defense_order(commands) && core_.validate_orders(commands);
	return core_.expedition.imported && core_.validate_orders(commands);
}

bool NativeSiegeSession::display_open(int64_t generation) {
	auto &w = core_.w;
	if (w.mode != BattleState::Mode::AUTHORITATIVE || w.aborted || w.publish ||
			w.tick != 0 || generation <= 0 || uint64_t(generation) != w.generation) return BD_NO;
	w.publish = true;
	return true;
}

// Both kinds share one monotonic cursor. Even a notice evicted from the
// six-line HUD log before the tick ends must reach a slow reader.
void NativeSiegeSession::publish_events() {
	auto &w = core_.w;
	auto it = w.pending_notices.begin();
	int64_t next = acknowledged_ + int64_t(messages_.size());
	for (size_t i=0; i<=w.events.size(); ++i) {
		while (it != w.pending_notices.end() && it->offset == i) {
			messages_.push_back({++next,w.tick,1,it->value.kind,it->value.section});
			++it;
		}
		if (i == w.events.size()) break;
		const auto &e = w.events[i];
		messages_.push_back({++next,w.tick,0,e.kind,e.source.id,e.source_team,e.target.id,e.amount,
				raw(e.origin.x),raw(e.origin.y),raw(e.position.x),raw(e.position.y),raw(e.source_z),raw(e.target_z),
				e.ranged,e.critical,e.projectile_kind,e.text_id,e.plain_id,e.priority,e.wink});
	}
	w.pending_notices.clear();
}

Dictionary NativeSiegeSession::display_events(int64_t generation) {
	Dictionary out;
	if (!connected(generation)) return out;
	static_assert(sizeof(DisplayEvent) == 21 * sizeof(int64_t));
	I rows;
	if (!messages_.empty()) {
		const auto bytes = messages_.size() * sizeof(DisplayEvent);
		rows.resize(int64_t(bytes / sizeof(int64_t)));
		std::memcpy(rows.ptrw(),messages_.data(),bytes);
	}
	offered_ = acknowledged_ + int64_t(messages_.size());
	out["version"] = DISPLAY_VERSION;
	out["generation"] = generation;
	out["tick"] = core_.w.tick;
	out["through"] = offered_;
	out["after"] = acknowledged_;
	out["rows"] = rows;
	return out;
}

bool NativeSiegeSession::display_ack(int64_t generation, int64_t through) {
	if (!connected(generation) || through < acknowledged_ || through > offered_) return BD_NO;
	messages_.erase(messages_.begin(),messages_.begin() + (through - acknowledged_));
	acknowledged_ = through;
	return true;
}

Dictionary NativeSiegeSession::display_state(int64_t generation) {
	Dictionary out;
	if (!connected(generation)) return out;
	const auto &c = core_;
	const auto &w = c.w;
	out["version"] = DISPLAY_VERSION;
	out["generation"] = generation;
	out["tick"] = w.tick;
	out["through"] = acknowledged_ + int64_t(messages_.size());
	out["winner"] = c.winner;
	out["keep_hp"] = c.keep_hp;
	out["held"] = c.held;
	out["powder"] = w.supplies;
	out["warehouse"] = w.powder_hp;
	out["warehouse_lost"] = w.warehouse_lost;
	out["heat"] = w.powder_heat;
	out["powder_spent"] = w.powder_spent;
	out["kills"] = w.kills;
	out["bounty"] = w.bounty;
	out["crystals"] = w.crystals;
	out["shooter_gold"] = w.shooter_gold;
	out["defender_powder"] = w.defender_powder;
	if (c.trial.used) out["trial_purse"] = c.trial.purse;
	if (c.defense.active) {
		const auto &d = c.defense;
		if (d.town) {
			I hp, disabled;
			for (const auto &site : d.yard) hp.push_back(site.hp);
			for (auto id : d.sabotaged) disabled.push_back(id);
			out["yard_hp"] = hp;
			out["disabled_sites"] = disabled;
		}
		I caps;
		for (auto cap : d.engine_caps) caps.push_back(cap);
		out["engine_caps"] = caps;
		I gates;
		for (const auto &s : w.sections) if (s.flammable_gate) {
			const auto &pair = c.latches[size_t(s.key.id)];
			gates.push_back(s.key.id);
			gates.push_back(pair.leaves);
			gates.push_back(pair.raised);
		}
		out["gates"] = gates;
		out["general_fell"] = d.general_fell;
		out["waves"] = d.waves;
		if (d.raid) out["raid_hires_v1"] = c.raid_ledger();
		out["next_wave"] = d.next;
		out["budget"] = d.budget;
		out["spent"] = d.spent;
		out["west_spent"] = d.west_spent;
		out["main_section"] = d.wave.main;
		out["reserves"] = d.reserves;
		out["mana"] = d.mana;
		out["found_gold"] = w.find.amount;
		out["smoke"] = w.combat.smoke;
		out["smoke_until"] = w.combat.smoke_until;
		out["smoke_squad"] = d.smoke_id;
		const auto &convoy = c.convoy;
		out["opening_complete"] = convoy.enabled ? convoy.complete : d.complete;
		out["opening_blocked"] = convoy.enabled ? convoy.blocked : d.blocked;
		out["opening_held"] = convoy.enabled ? 0 : d.held;
		out["opening_escorted"] = convoy.enabled ? convoy.escorted : d.escorted;
		if (convoy.enabled) out["opening_point"] = convoy.point;
		out["king_arrived"] = d.incident.arrived;
		out["king_at"] = d.incident.king_at;
		if (d.barn.gold) out["barn_taken"] = d.barn.taken;
		if (d.horde) {
			godot::PackedInt32Array tunnels;
			for (size_t i=0;i<w.squads.size();++i) {
				const auto &s = w.squads[i];
				if (s.members.empty()) continue;
				const auto &a = w.actors[size_t(s.members.front().id-1)];
				if (!(w.definitions[size_t(a.def_id)].tags & BattleEvents::BURROWER)) continue;
				const auto &o = c.orders[i];
				tunnels.append(int32_t(s.key.id));
				tunnels.append(int32_t(o.wave.lane));
				tunnels.append(int32_t(o.tunnel_ready));
				tunnels.append(o.tunnel_open ? 1 : 0);
			}
			out["tunnels"] = tunnels;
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
		if (d.ram_objective) out["boss_engine"] = d.boss_engine;
		if (d.marshal.enabled) {
			out["boss_squad"] = d.marshal.squad;
			out["boss_enraged"] = d.marshal.enraged;
		}
		if (d.veteran.reserve_delay) {
			out["ruse_gold"] = w.tick ? d.wave.reserve_gold : 0;
			out["ruse_at"] = d.veteran.last_release_at;
			out["reserve_ruse"] = w.tick > 0 && d.wave.reserve_at > 0;
			if (d.waves && (((d.oaths & 1 || d.ordered_ruses()) && d.wave.split_lane >= 0) || (d.ordered_ruses() && d.wave.reserve_at))) {
				if (d.ordered_ruses()) out["ruse_wheel"] = d.wave.wheel;
				// The pending target is cleared on turn; the planned lane
				// remains part of the ruse until the next wave.
				out["split_target"] = d.wave.split_lane;
				out["split_turned"] = d.split.target < 0;
				godot::PackedInt32Array groups, engines;
				for (auto i : d.split.soldiers) groups.append(int32_t(w.squads[i].key.id));
				for (auto i : d.split.machines) engines.append(int32_t(w.machines[i].key.id));
				out["split_squads"] = groups;
				out["split_engines"] = engines;
			}
		}
		if (d.company.enabled) {
			godot::PackedInt32Array officers, cooldowns;
			if (d.waves) for (int i=0;i<d.company.count;++i) {
				const auto &a = d.company.slots[size_t(i)];
				officers.append(d.company.picks[size_t(i)]);
				officers.append(int32_t(a.captain));
				officers.append(int32_t(a.escort));
				if (d.evacuation.beasts || d.hollow || d.horde) cooldowns.append(int32_t(a.cry_ready));
			}
			out["company"] = officers;
			if (d.evacuation.beasts || d.hollow || d.horde) out["company_cooldowns"] = cooldowns;
		}
		if (d.oathbound()) {
			out["war_first"] = d.war_first;
			out["war_id"] = d.war.captain;
			out["war_escort"] = d.war.escort;
			out["war_cry_ready"] = d.war.cry_ready;
		}
		if (d.typed_barn_officer() || d.hard_story || d.single_officer_templates) out["single_captain_kind"] = d.single_officer_kind();
		if (!d.barn.armed || d.drill.cry_ticks || d.ordered_ruses()) {
			if (d.drill.cry_ticks) out["war_cry_ready"] = d.drill.cry_ready;
			out["drill_planned"] = d.drill.kind >= 0 && !d.drill.bulwark_rallies && !d.drill.cry_ticks;
			out["shield_planned"] = d.drill.bulwark_rallies > 0;
			out["captain_id"] = d.drill.captain;
			out["escort_id"] = d.drill.escort;
		}
		out["fallen"] = d.incident.fallen;
		out["lost"] = d.incident.lost;
		out["gate_broken"] = d.incident.broken;
	}
	if (c.expedition.enabled) {
		const auto &e = c.expedition;
		out["gold"] = e.gold - e.spent;
		out["spent"] = e.spent;
		out["room"] = e.room - int64_t(e.hired.size());
		out["camp_stock"] = c.camp_works.stock;
		out["camp_spent"] = c.camp_works.spent;
		out["purchases"] = e.bought;
		I camp_ids;
		for (auto id : c.camp_works.ids) camp_ids.push_back(id);
		out["camp_ids"] = camp_ids;
	}
	Rows actors,squads,sections,machines,towers,traps,shots,salvos,corpses,roster,modules,path,intents,stances,postures,pending,frontages,wall_walks;
	// These row counts are bounded by the already-admitted world. Use the
	// existing schema widths to avoid repeated reallocations on every poll.
	actors.values.reserve(w.actors.size() * ACTOR);
	squads.values.reserve(w.squads.size() * SQUAD);
	roster.values.reserve(w.squads.size() * 4);
	sections.values.reserve(w.sections.size() * 5);
	machines.values.reserve(w.machines.size() * 17);
	towers.values.reserve(w.towers.size() * 10);
	traps.values.reserve(w.traps.size() * 4);
	shots.values.reserve(w.projectiles.size() * 14);
	salvos.values.reserve(w.salvos.size() * 22);
	corpses.values.reserve(w.corpses.size() * 5);
	for (size_t i=0;i<w.actors.size();++i) {
		const auto &a = w.actors[i];
		if (i==0 || w.actors[i-1].squad_id != a.squad_id) {
			size_t until = i+1;
			while (until<w.actors.size() && w.actors[until].squad_id == a.squad_id) ++until;
			row(roster,a.squad_id,a.team,a.def_id,until-i);
		}
		if (!a.alive) continue;
		const auto &m = c.motion[i];
		const auto pose = m.withdrawal ? m.withdrawal : (m.attacking ? 2 : (m.moving ? 1 : (m.bracing ? 3 : 0)));
		row(actors,a.key.id,a.squad_id,a.def_id,a.team,a.hp,a.max_hp,a.position.x,a.position.y,a.z,
				a.velocity.x,a.velocity.y,pose,a.target_id,a.cooldown_ticks,a.cursed_until,a.withdrawing,
				a.slow_until,a.slow_factor,a.run_ticks,a.still_ticks,a.engaged_ticks,m.previous.x,m.previous.y);
	}
	for (size_t i=0;i<w.squads.size();++i) {
		const auto &s = w.squads[i];
		if (s.members.empty()) continue;
		const auto &o = c.orders[i];
		if ((c.expedition.imported && s.team == 1) || (c.defense.active && s.team == 0))
			row(postures,s.key.id,o.stance,o.hold_point);
		if (o.frontage) row(frontages,s.key.id,0,o.frontage);
		for (size_t k=0;k<o.next.size();++k) {
			const auto &next = o.next[k];
			row(pending,s.key.id,next.focus > 0 ? 2 : (next.seeking ? 3 : (next.retreat ? 4 : 1)),
					next.point.x,next.point.y,next.facing.x,next.facing.y,next.focus,next.keep_priority);
			if (next.frontage) row(frontages,s.key.id,k+1,next.frontage);
		}
		if (o.layout || o.focus > 0) row(stances,s.key.id,o.layout,o.focus);
		if (o.focus > 0) {
			row(intents,s.key.id,2,o.destination.x,o.destination.y,o.facing.x,o.facing.y,0);
		} else if (o.direct && (o.marching || o.seeking)) {
			row(intents,s.key.id,o.seeking ? 3 : (o.retreat ? 4 : 1),o.destination.x,o.destination.y,
					o.facing.x,o.facing.y,o.keep_priority && o.seeking);
		}
		row(squads,s.key.id,s.anchor.x,s.anchor.y,s.previous.x,s.previous.y,s.facing.x,s.facing.y,
				c.public_section(s.wall_section),o.mode,o.target,o.hold_fire ? 2 : (o.volley ? 1 : 0),s.routed,s.spirit.resolve,
				s.shock,s.guard_until,s.support_ready,s.surge_until,s.melee_ticks,s.recharge_until,s.climb_machine,
				s.climb_at,s.wall_since,s.engine_ready,s.spirit.rallies,s.spirit.rally_until,o.wall_place);
		for (const auto part : s.wall_modules) {
			const auto id = c.public_section(part);
			row(modules,s.key.id,s.shared_wall_slots ? -id-1 : id);
		}
		for (const auto id : s.wall_walk_path) row(path,s.key.id,c.public_section(id));
		if (!s.wall_walk_path.empty())
			row(wall_walks,s.key.id,c.public_section(s.wall_walk_target),s.wall_walk_end.x,s.wall_walk_end.y);
	}
	for (const auto &s : w.sections) if (!s.field)
		row(sections,s.key.id,s.hp,s.heat_until,s.captured,s.open_gate);
	for (const auto &m : w.machines)
		row(machines,m.key.id,m.look,m.target_section,m.position.x,m.position.y,m.phase,m.hp,m.ready_at,
				m.heat_until,m.shots,m.slow_until,m.marked_until,m.ordered,m.bearers,m.moved_at,
				m.aim.generation ? m.aim.id : 1 << 30,m.aim_moves);
	for (const auto &t : w.towers)
		row(towers,t.key.id,t.section,t.hp,t.ready_at,t.heat_until,t.struck_until,t.aim,t.masked,t.facing.x,t.facing.y);
	for (const auto &t : w.traps) row(traps,t.key.id,t.hp,t.ready_at,t.heat_until);
	for (const auto &p : w.projectiles)
		row(shots,p.key.id,p.source.id,p.team,p.kind,p.launch_tick,p.arrive_tick,p.origin.x,p.origin.y,
				p.target.x,p.target.y,p.origin_height,p.target_height,p.arc_height,p.def_id);
	for (const auto &p : w.salvos)
		row(salvos,p.kind,p.team,p.origin.x,p.origin.y,p.point.x,p.point.y,p.start,p.due,p.section.id,
				p.target.id,p.radius,p.lob,p.arrow,p.effect,p.elevation,p.look,p.weapon_side,p.damage,p.bounces,p.skewer,p.skewer_from.x,p.skewer_from.y);
	for (const auto &b : w.corpses) row(corpses,b.def_id,b.team,b.tick,b.position.x,b.position.y);
	out["actors"] = actors.packed();
	out["roster"] = roster.packed();
	out["squads"] = squads.packed();
	out["intents"] = intents.packed();
	out["stances"] = stances.packed();
	out["postures"] = postures.packed();
	out["pending"] = pending.packed();
	out["frontages"] = frontages.packed();
	out["modules"] = modules.packed();
	out["path"] = path.packed();
	if (!wall_walks.is_empty()) out["wall_walks"] = wall_walks.packed();
	out["sections"] = sections.packed();
	if (!c.ramparts.walls.empty()) {
		Rows field;
		field.values.reserve(c.ramparts.walls.size() * 2);
		for (const auto &wall : c.ramparts.walls) row(field,wall.id,w.sections[wall.section].hp);
		out["field_walls"] = field.packed();
	}
	out["towers"] = towers.packed();
	out["machines"] = machines.packed();
	out["traps"] = traps.packed();
	out["projectiles"] = shots.packed();
	out["salvos"] = salvos.packed();
	out["corpses"] = corpses.packed();
	out["base"] = shown_serial_;
	out["serial"] = ++shown_serial_;
	actor_changes(out,shown_actors_,actors.values);
	out["squad_changes"] = squad_changes(shown_squads_,squads.values);
	// An initializer_list has const elements: std::move in the list still
	// copies each row buffer when the outer vector is constructed.
	std::vector<std::vector<double>> orders;
	orders.reserve(8);
	for (auto *part : {&postures,&pending,&intents,&stances,&frontages,&modules,&path,&wall_walks})
		orders.push_back(std::move(part->values));
	out["orders_same"] = orders == shown_orders_;
	shown_orders_ = std::move(orders);
	shown_actors_ = std::move(actors.values);
	shown_squads_ = std::move(squads.values);
	return out;
}

} // namespace blackday
