#include "battle_structures.hpp"
#include "native_siege_session.h"
#include "battle_fire.hpp"
#include "battle_ring.hpp"

namespace blackday {
namespace {
using Vec = godot::Vector2;
using Role = BattleSpirit;
constexpr uint64_t SPECIALIST = BattleEvents::SPECIALIST;
}

bool NativeSiegeSession::Core::configure_morale(const F &data) {
	if (data.size() == 1 && data[0] == 0) return true;
	if (data.size() < 46 || data[0] != 1 || data.size() > 1000000) return BD_NO;
	for (int64_t i = 0; i < data.size(); ++i) if (!(std::abs(data[i]) <= 100000)) return BD_NO;
	auto &r = morale;
	r.check_ticks = int64_t(data[1]);
	r.base = int64_t(data[2]);
	r.support_range = data[3];
	r.wound_percent = int64_t(data[4]);
	r.loss_weight = int64_t(data[5]);
	r.wound_penalty = int64_t(data[6]);
	r.pressure_cap = int64_t(data[7]);
	r.support_cap = int64_t(data[8]);
	r.shock_decay = int64_t(data[9]);
	r.rout_resolve = int64_t(data[10]);
	r.rally_support = int64_t(data[11]);
	r.hero_support = int64_t(data[12]);
	r.banner_support = int64_t(data[13]);
	r.drum_support = int64_t(data[14]);
	r.drum_range = data[15];
	r.flank_range = data[16];
	r.flank_pressure = int64_t(data[17]);
	r.attacker_resolve_percent = int64_t(data[18]);
	r.rally_ticks = int64_t(data[19]);
	r.rally_distance = data[20];
	r.rally_support_pace = int64_t(data[21]);
	r.rally_grace_ticks = int64_t(data[22]);
	r.rally_limit = int64_t(data[23]);
	r.rally_attackers = int64_t(data[24]);
	r.attacker_rally_percent = int64_t(data[25]);
	r.broken_resolve = int64_t(data[26]);
	r.medic_interval_ticks = int64_t(data[27]);
	r.medic_range = data[28];
	r.medic_heal = int64_t(data[29]);
	r.leader_loss_range = data[30];
	r.leader_loss_shock = int64_t(data[31]);
	r.leader_kill_relief = int64_t(data[32]);
	r.legend_aura_range = data[33];
	r.command_damage_percent = int64_t(data[34]);
	r.command_resolve = int64_t(data[35]);
	r.barons_pay_ticks = int64_t(data[36]);
	r.barons_pay_resolve = int64_t(data[37]);
	r.weakened_pull = data[38];
	r.routed_push = data[39];
	r.guard_reach = data[40];
	r.guard_threat = data[41];
	r.wild_pace = data[42];
	r.rout_victory = int64_t(data[43]);
	r.barons = data[44] == 1;
	if (r.check_ticks <= 0 || r.medic_interval_ticks <= 0 || r.medic_range <= 0 ||
			r.support_range <= 0 || r.rout_victory <= 0 || r.rally_ticks <= 0 ||
			r.medic_heal <= 0 || r.command_damage_percent < 0 || r.command_damage_percent > 1000 ||
			r.wound_percent < 0 || r.wound_percent > 100 || r.wild_pace <= 0 ||
			(data[44] != 0 && data[44] != 1) || data[45] != double(w.squads.size())) return BD_NO;
	for (int64_t k = 1; k <= 43; ++k) {
		if (k >= 38 && k <= 42) continue;
		if (k == 3 || k == 15 || k == 16 || k == 20 || k == 28 || k == 30 || k == 33) continue;
		if (data[k] != std::floor(data[k])) return BD_NO;
	}
	int64_t at = 46;
	if (data.size() <= at + int64_t(w.squads.size()) * 2) return BD_NO;
	for (auto &s : w.squads) {
		auto &m = s.spirit;
		m.initial = int64_t(s.members.size());
		if (data[at] < 0 || data[at] > Role::CAPTAIN || data[at] != std::floor(data[at])) return BD_NO;
		m.role = int64_t(data[at++]);
		if (data[at] != std::floor(data[at])) return BD_NO;
		m.baseline = int64_t(data[at++]);
		auto &d = w.definitions[size_t(w.actors[size_t(s.members.front().id - 1)].def_id)];
		if (m.role == Role::CAPTAIN) d.tags |= BattleEvents::LEADER;
		else if (m.role != Role::ORDINARY) d.tags |= SPECIALIST;
		if (m.role == Role::MEDIC) d.tags |= BattleEvents::VITAL;
	}
	r.types = roster.size() - (map.west ? 1 : 0);
	if (data[at++] != double(r.types) ||
			data.size() < at + int64_t(r.types * (r.types + 1))) return BD_NO;
	for (size_t i = 0; i < r.types; ++i) {
		const double mult = data[at++];
		if (mult < 1 || mult > 10) return BD_NO;
		if (mult > 1) w.definitions[i].bonus_vs.push_back({SPECIALIST, mult});
		for (size_t j = 0; j < r.types; ++j) {
			const double factor = data[at++];
			if (factor <= 0 || factor > 100) return BD_NO;
			r.fit.push_back(factor);
		}
	}
	const bool chain = defense.company.enabled || defense.oathbound() || defense.hard_story;
	if (data.size() < at + 11 + int(chain) || (data.size() - at - int(chain)) % 2 != 1) return BD_NO;
	for (int offset : {0,1,2,4}) if (data[at+offset] != std::floor(data[at+offset])) return BD_NO;
	auto &hero = w.combat;
	hero.hero_ward = int64_t(data[at++]);
	hero.hero_targets = int64_t(data[at++]);
	hero.hero_cleave = int64_t(data[at++]);
	hero.hero_reach = data[at++];
	hero.hero_targets_taught = int64_t(data[at++]);
	if (hero.hero_ward <= 0 || hero.hero_ward > 100 || hero.hero_targets < 0 || hero.hero_targets > 128 ||
			hero.hero_targets_taught < 0 || hero.hero_targets_taught > 16 ||
			hero.hero_cleave < 0 || hero.hero_cleave > 100 || hero.hero_reach < 0) return BD_NO;
	r.omen_chance = data[at++];
	if (r.omen_chance < 0 || r.omen_chance > 1 || data[at] < 0 || std::floor(data[at]) != data[at]) return BD_NO;
	r.omen_shock = int64_t(data[at++]);
	for (int offset : {0,1,2,3}) if (data[at+offset] != std::floor(data[at+offset]) || data[at+offset] < 0) return BD_NO;
	r.volley_shock = int64_t(data[at++]);
	r.volley_cap = int64_t(data[at++]);
	r.undead_fear_pressure = int64_t(data[at++]);
	r.fear_pressure = int64_t(data[at++]);
	if (chain) {
		if (at >= data.size() || data[at] < 0 || data[at] > 1) return BD_NO;
		r.chain_share = data[at++];
	}
	if (r.barons) {
		if (data.size() < at + 6 || data[at+1] <= 0 || data[at+3] > 200 ||
				(data[at+4] != 0 && data[at+4] != 1)) return BD_NO;
		for (int j : {0,2,3,4,5}) if (data[at+j] != std::floor(data[at+j]) || data[at+j]<0) return BD_NO;
		front_abilities.tunnel_ticks = int64_t(data[at++]);
		front_abilities.reach = data[at++];
		front_abilities.cooldown = int64_t(data[at++]);
		front_abilities.limit = int64_t(data[at++]);
		front_abilities.summoning = data[at++] != 0;
		front_abilities.baseline = int64_t(data[at++]);
		if (front_abilities.summoning && (w.definitions.empty() || !map.back.empty() ||
				w.actors.size() + size_t(front_abilities.limit) > MAX_ACTORS || roster.back().team != 1 ||
				w.definitions.back().tags != (BattleEvents::INFANTRY|BattleEvents::UNDEAD))) return BD_NO;
	}
	for (; at < data.size(); at += 2) {
		if (data[at] < 1 || data[at] > double(w.actors.size()) || data[at] != std::floor(data[at])) return BD_NO;
		auto &a = w.actors[size_t(data[at]) - 1];
		const double hp = data[at+1];
		if (hp < 1 || hp >= double(a.max_hp) || hp != std::floor(hp) || a.hp != a.max_hp) return BD_NO;
		a.hp = int64_t(hp);
	}
	w.combat.morale = true;
	return true;
}

// Matchups are packed after raid_hires has assigned its stable type IDs, but
// before any combat tick. Preserve the original square bit for bit.
bool NativeSiegeSession::raid_matchups(int64_t generation, const F &factors) {
	auto &c = core_;
	auto &rules = c.morale;
	const auto &offers = c.raid_hire_state.offers;
	const auto base = rules.types;
	const auto total = c.roster.size();
	// The reserved corner archer sits between battle templates and raid hires; a rank-2
	// castle's three types (battle_castle.cpp) follow the hires, then the two of a written battle
	// (battle_script.cpp).
	const auto first = base + 1;
	const size_t castle = (c.castle.enabled ? 3 : 0) + (c.script.enabled ? 2 : 0);
	if (generation <= 0 || uint64_t(generation) != c.w.generation ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.publish ||
			c.w.tick != 0 || !c.w.combat.morale || !c.map.west ||
			(!c.raid_hire_state.enabled && !castle) || (c.raid_hire_state.enabled && offers.empty()) ||
			base == 0 || base > 128 || offers.size() > 64 ||
			total != first + offers.size() + castle || total != c.w.definitions.size() ||
			rules.fit.size() != base * base || factors.size() != int64_t(total * total - base * base)) return BD_NO;
	// The original offer/type slots remain contiguous. A new typed medic quote
	// comes after Castle/Written's pre-existing slots; never shift their IDs.
	const auto specialists = c.raid_hire_state.specialists;
	if (specialists > 1 || specialists > offers.size()) return BD_NO;
	const auto ordinary = offers.size() - specialists;
	for (size_t i = 0; i < offers.size(); ++i) {
		const bool specialist = i >= ordinary;
		if (offers[i].type != int64_t(first + i + (specialist ? castle : 0)) ||
				offers[i].role != (specialist ? Role::MEDIC : Role::ORDINARY)) return BD_NO;
	}
	for (int64_t i = 0; i < factors.size(); ++i)
		if (!(factors[i] > 0 && factors[i] <= 100)) return BD_NO;
	std::vector<double> expanded;
	expanded.reserve(total * total);
	int64_t at = 0;
	for (size_t i = 0; i < total; ++i) {
		for (size_t j = 0; j < total; ++j)
			expanded.push_back(i < base && j < base ? rules.fit[i * base + j] : factors[at++]);
	}
	rules.fit = std::move(expanded);
	rules.types = total;
	return true;
}

bool NativeSiegeSession::Core::assess_morale() {
	if (!w.combat.morale) return true;
	const auto &r = morale;
	if (w.tick == 1) {
		BattleEvents events(w);
		BattleStructures structures(events);
		BattleFire(structures).omen(r.omen_chance, r.omen_shock);
	}
	double widest_aura = r.legend_aura_range;
	for (const auto &s : w.squads)
		widest_aura = std::max(widest_aura, r.legend_aura_range * double(s.hero_aura_reach) / 100.0);
	for (size_t i = 0; i < w.squads.size(); ++i) {
		auto &s = w.squads[i];
		if (s.members.empty() || (w.tick + s.key.id) % r.check_ticks) continue;
		auto &m = s.spirit;
		m.led = false;
		const size_t self_type = size_t(w.actors[size_t(s.members.front().id - 1)].def_id);
		const auto reach = std::max({r.support_range, r.drum_range, widest_aura, defense.marshal.reach, spells.active ? spells.aura_range : 0.0});
		int64_t blessing = 0, imperial_command = 0, aura = 0;
		int64_t support = s.veteran_support + (m.rally_until > w.tick ? r.rally_support : 0);
		int64_t pressure = 0;
		for (auto j : anchors.query(s.anchor, reach + 1)) {
			const auto &other = w.squads[j];
			if (other.routed || other.members.empty()) continue;
			const auto delta = other.anchor - s.anchor;
			const double d = delta.length_squared();
			if (s.team != other.team) {
				if (d > r.support_range * r.support_range) continue;
				const auto tags = w.definitions[size_t(w.actors[size_t(other.members.front().id - 1)].def_id)].tags;
				// FactionDoctrine replaces fear for all threatening attackers,
				// including undead hired at the Wild Host's monster tents.
				const auto enemy_aura = other.team == 1 && defense.evacuation.beasts ? defense.evacuation.terror : r.fear_pressure;
				const bool calm = i < defense.work.fearless.size() && defense.work.fearless[i];
				if ((tags & BattleEvents::UNDEAD) && !roster[self_type].steadfast && !calm) {
					const auto fear = tags & BattleEvents::FEAR ? enemy_aura : r.undead_fear_pressure;
					pressure += fear - fear * s.drill.undead_ward / 100;
				} else if ((tags & BattleEvents::FEAR) && !(tags & BattleEvents::UNDEAD)) {
					pressure += enemy_aura;
				}
				if (d < r.flank_range * r.flank_range &&
						s.facing.dot(delta.normalized()) < 0.25) pressure += r.flank_pressure;
				continue;
			}
			if (j != i && spells.aura_range > 0) {
				const auto &source = roster[size_t(w.actors[size_t(other.members.front().id-1)].def_id)];
				if (source.aura_range > 0 && d <= source.aura_range*source.aura_range) blessing += source.aura_percent;
			}
			const auto role = other.spirit.role;
			const bool chief = other.key.id == defense.marshal.squad;
			if (chief && i != j && d <= defense.marshal.reach*defense.marshal.reach)
				imperial_command = defense.marshal.resolve;
			const auto command = r.legend_aura_range * double(other.hero_aura_reach) / 100.0;
			if ((role == Role::CAPTAIN || chief) && d <= command * command) {
				m.led = true;
				aura = std::max(aura, other.hero_aura); // the strongest level aura in reach
			}
			if (d <= r.support_range * r.support_range) {
				if (role == Role::CAPTAIN || chief) support += r.hero_support;
				if (const auto *leader = defense.captain(other.key.id)) support += leader->support;
				if (role == Role::STANDARD) support += r.banner_support;
				if (role == Role::DRUMMER) support += r.drum_support;
			} else if (role == Role::DRUMMER && d <= r.drum_range * r.drum_range) support += r.drum_support;
		}
		m.command = m.led ? r.command_damage_percent : 0;
		if ((w.definitions[self_type].tags & BattleEvents::UNDEAD) || s.spirit.immune) continue;
		if (s.routed) {
			if (!recover(i)) return BD_NO;
			continue;
		}
		int64_t wounds = 0;
		for (const auto &key : s.members) {
			auto &a = w.actors[size_t(key.id - 1)];
			if (orders[i].wave.grace_until <= w.tick && a.hp * 100 <= a.max_hp * r.wound_percent) {
				if (!a.withdrawing) talk.note(i,NativeTalk::WOUNDED);
				a.withdrawing = true;
			}
			wounds += a.withdrawing;
		}
		const auto losses = (m.initial - int64_t(s.members.size())) * r.loss_weight / m.initial;
		auto steady = r.base + m.baseline;
		if (s.team == 1) steady = steady * r.attacker_resolve_percent / 100;
		auto bonus = s.veteran_resolve + imperial_command + (m.led ? r.command_resolve + aura : 0);
		if (orders[i].layout == 1) bonus -= loose_penalty;
		if (s.team == 1 && r.barons && w.tick <= r.barons_pay_ticks) bonus += r.barons_pay_resolve;
		if (orders[i].wave.grace_until > w.tick) bonus += defense.incident.boost;
		bonus += steady*blessing/100;
		if (talk.active()) {
			auto &speaker = talk.speakers[i];
			bonus += speaker.heart;
			speaker.heart = std::max<int64_t>(0,speaker.heart-talk.rules.decay);
		}
		auto blows = losses + wounds * r.wound_penalty + std::min(pressure,r.pressure_cap) + s.shock;
		if (s.drill.steady > 0) blows -= blows * s.drill.steady / 100; // a book of the art of war
		m.resolve = steady - blows + std::min(support,r.support_cap) + bonus;
		s.shock = std::max<int64_t>(0, s.shock - r.shock_decay);
		const bool quits = mercenaries_quit(i,m.initial);
		if ((m.resolve > r.rout_resolve && !quits) || roster[size_t(w.actors[size_t(s.members.front().id-1)].def_id)].steadfast) continue;
		s.routed = true;
		m.alarm = m.routed_at = w.tick;
		m.broken = quits || m.resolve <= r.broken_resolve;
		if (quits) {
			BattleEvents events(w);
			BattleStructures(events).mercenaries_left();
		}
		m.calm = 0;
		m.returning = false;
		m.post = s.wall_section;
		m.post_point = s.anchor;
		s.facing = -front_of(s);
		auto &o = orders[i];
		o.next.clear();
		o.turn = {};
		o.mount = o.task = o.target = o.focus = -1;
		o.detour = 0;
		o.marching = o.direct = o.seeking = o.retreat = o.every_tick = false;
		o.progress = {};
		o.mode = 4;
		s.think_now = true;
		if (s.wall_section >= 0 && !dismount(s, w.sections[size_t(s.wall_section)])) return BD_NO;
		// EnemyCaptains.war_cry runs before the next squad is assessed,
		// not once after the entire morale pass. A routed officer cannot cry.
		if (defense.company.enabled) defense.company.war_cry(w,s);
		else (defense.oathbound() ? defense.war : defense.drill).war_cry(w,s);
		if (talk.active()) {
			talk.note(i,NativeTalk::PANIC);
			if (TalkTurn(talk,w,bodies).strange(i) && !recover(i,true)) return BD_NO;
		}
	}
	int living = 0, standing = 0;
	for (const auto &s : w.squads) {
		if (s.members.empty()) continue;
		if (defense.evacuation.enabled && w.actors[size_t(s.members.front().id-1)].def_id == defense.evacuation.type) continue;
		living |= 1 << s.team;
		if (!s.routed) standing |= 1 << s.team;
	}
	for (int team = 0; team < 2; ++team) {
		auto &since = morale.routed_since[team];
		if (living & ~standing & (1 << team)) {
			if (since < 0) since = w.tick;
		} else since = -1;
	}
	return true;
}

Vec NativeSiegeSession::Core::front_of(const BattleSquad &s) const {
	if (s.team == 1) {
		// A column that comes at the rear wall faces east, and runs back west.
		const auto lane = orders[size_t(&s - w.squads.data())].wave.lane;
		const auto side = defense.active ? curtain::lane_run(map,lane) : curtain::EAST;
		return curtain::across(side) ? -curtain::outward(map,side) : Vec(real_t(side == curtain::WEST ? 1 : -1),0);
	}
	const auto id = s.spirit.post >= 0 ? s.spirit.post : s.wall_section;
	if (map.west && (!curtain::on_ring(map,id) ? s.anchor.x < keep.x : curtain::run(map,size_t(id)) == curtain::WEST)) return Vec(-1,0);
	return Vec(1,0);
}

bool NativeSiegeSession::Core::recover(size_t i, bool forced) {
	auto &s = w.squads[i];
	auto &m = s.spirit;
	const auto &r = morale;
	if (m.broken || (s.team == 1 && r.routed_since[1] >= 0)) return true;
	const auto base = s.team == 1 && !r.rally_attackers ? 0 : r.rally_limit + (s.team == 0 ? defense.extra_rallies : 0);
	const auto &officer = defense.drill;
	const bool extension = m.rallies >= base;
	if (extension && !defense.company.enabled && (s.team != 1 || officer.captain <= 0 ||
			m.rallies >= base + officer.bulwark_rallies)) return true;
	Vec centre;
	for (const auto &key : s.members) centre += w.actors[size_t(key.id-1)].position;
	centre /= real_t(s.members.size());
	if (extension && defense.company.enabled) {
		if (s.team != 1) return true;
		bool found = false;
		for (const auto &a : defense.company.slots) {
			if (a.captain <= 0 || m.rallies >= base+a.bulwark_rallies) continue;
			const auto &shield = w.squads[size_t(a.captain-1)];
			if (!shield.routed && !shield.members.empty() && shield.anchor.distance_squared_to(centre) <= a.reach*a.reach) found = true;
		}
		if (!found) return true;
	} else if (extension) {
		const auto &shield = w.squads[size_t(officer.captain-1)];
		if (shield.routed || shield.anchor.distance_squared_to(centre) > officer.reach*officer.reach) return true;
	}
	bool supported = false;
	for (auto j : anchors.query(centre, std::max({r.rally_distance,r.drum_range,r.support_range}) + 1)) {
		const auto &b = w.squads[j];
		if (b.routed || b.members.empty()) continue;
		const double d = b.anchor.distance_squared_to(centre);
		if (s.team != b.team) {
			if (d <= r.rally_distance*r.rally_distance*(forced ? 0.25 : 1.0)) {
				m.calm = 0;
				return true;
			}
		} else if (b.spirit.role >= Role::STANDARD) {
			const auto reach = b.spirit.role == Role::DRUMMER ? std::max(r.drum_range, r.support_range) : r.support_range;
			if (d <= reach * reach) supported = true;
		}
	}
	auto pace = r.check_ticks * (supported ? r.rally_support_pace : 1);
	if (s.team == 1) pace = pace * r.attacker_rally_percent / 100;
	m.calm += pace;
	if (!forced && m.calm < r.rally_ticks) return true;
	if (forced) talk.stats |= 4;
	return rally(i, centre);
}

// The king's intervention skips the ordinary proximity, calm and rally
// count tests, but actually rallying (including the old post) is identical.
bool NativeSiegeSession::Core::rally(size_t i, Vec centre) {
	auto &s = w.squads[i];
	auto &m = s.spirit;
	const auto &r = morale;
	talk.note(i,NativeTalk::RALLY);
	s.routed = false;
	++m.rallies;
	m.calm = s.shock = 0;
	m.rally_until = std::max(m.rally_until,w.tick + r.rally_grace_ticks);
	const auto old = s.anchor;
	s.anchor = s.previous = centre.clamp(w.combat.field_min,w.combat.field_max);
	anchors.move(old,s.anchor,i);
	s.facing = front_of(s);
	auto &o = orders[i];
	o.turn = {};
	o.hold_point = !s.team;
	o.mode = s.team == 0 ? 2 : 0;
	for (const auto &key : s.members) {
		auto &pose = motion[size_t(key.id - 1)];
		if (pose.withdrawal == 6) pose.withdrawal = pose.attacking = pose.moving = pose.bracing = 0; // they stand
	}
	if (s.team != 0) return true;
	if (m.post >= 0 && w.sections[size_t(m.post)].hp > 0) {
		m.returning = true;
		return true;
	}
	if (m.post_point.distance_to(s.anchor) > w.actors[size_t(s.members.front().id - 1)].radius) {
		o.marching = o.direct = true;
		o.progress = {};
		o.destination = m.post_point;
		o.facing = s.facing;
		s.think_now = true;
	}
	return true;
}

// Call exactly once, after an entire volley made at least two shots.
bool NativeSiegeSession::Core::volley_shock(size_t target_squad) {
	if (target_squad >= w.squads.size()) return BD_NO;
	auto &shock = w.squads[target_squad].shock;
	if (w.combat.morale && shock < morale.volley_cap)
		shock = std::min(morale.volley_cap,shock + morale.volley_shock);
	return true;
}

void NativeSiegeSession::Core::leader_losses() {
	if (!w.combat.morale && !defense.active) return;
	const auto &r = morale;
	for (const auto &event : w.events) {
		if (event.kind != BattleEvents::DIED || event.target.id < 1 || size_t(event.target.id) > w.actors.size()) continue;
		const auto &fallen = w.actors[size_t(event.target.id - 1)];
		if (fallen.squad_id != defense.marshal.squad && !defense.captain(fallen.squad_id) && w.squads[size_t(fallen.squad_id - 1)].spirit.role != Role::CAPTAIN) continue;
		// Only a General's actual death ends a defense. Leaving the
		// battlefield alive while routed does not generate this event.
		if (defense.active && fallen.team == 0) defense.general_fell = true;
		if (!w.combat.morale) continue;
		size_t mourner = w.squads.size();
		for (auto j : anchors.query(event.position, r.leader_loss_range + 1)) {
			auto &s = w.squads[j];
			if (s.routed || s.key.id == fallen.squad_id || s.members.empty() ||
					s.anchor.distance_squared_to(event.position) > r.leader_loss_range * r.leader_loss_range) continue;
			if ((w.definitions[size_t(w.actors[size_t(s.members.front().id - 1)].def_id)].tags & BattleEvents::UNDEAD) ||
					s.spirit.immune) continue;
			s.spirit.alarm = w.tick;
			if (s.team != fallen.team) s.shock = std::max<int64_t>(0,s.shock - r.leader_kill_relief);
			else {
				const auto &d = w.definitions[size_t(w.actors[size_t(s.members.front().id - 1)].def_id)];
				mourner = std::min(mourner,j);
				// Steadier for veterans and elites (BattleMorale.leader_loss).
				double share = 1.0 - 0.15 * double(s.veteran_grade);
				if (d.tags & BattleEvents::ELITE) share *= 0.7;
				double blow = std::round(double(r.leader_loss_shock)*std::max(0.25,share));
				if (r.chain_share < 1 && defense.other_captain_near(w,s,fallen.squad_id))
					blow = std::round(blow*r.chain_share);
				s.shock = std::min<int64_t>(55,s.shock + int64_t(blow));
			}
		}
		talk.note(mourner,NativeTalk::LEADER_DOWN);
	}
}
} // namespace blackday
