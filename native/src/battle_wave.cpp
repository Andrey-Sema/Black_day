#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"

namespace blackday {
using siege_shadow::vec;
using siege_shadow::dist;
using P = DefensePlan;
using M = BattleMachine;

bool NativeSiegeSession::Core::wave_setup(const F &p) {
	auto &d = defense;
	auto &q = d.rules;
	const auto n = q.types;
	if (p.size() != 90 + 14 + 13 + n*4 + 17*5) return false;
	bool ok = true;
	int64_t at = 90;
	auto read = [&](double high = 1000, double low = 0) {
		const auto v = p[at++];
		if (v >= low && v <= high) return v;
		ok = false;
		return 0.0;
	};
	auto count = [&](int64_t high = 1000,int64_t low = 0) {
		const auto v = read(double(high),double(low));
		if (v != std::floor(v)) ok = false;
		return int64_t(v);
	};
	d.bonus_hp = count(1000,1);
	d.march = read(10,0.001); d.formation = read(1000,0.001);
	d.side = read(10,0.001); d.wait = read();
	d.vigor_damage = count(); d.vigor_guard = count();
	d.tent_damage = count(); d.tent_guard = count(); d.extra_level = count();
	d.armor = count(); d.guild = count(); d.rallies = count(); d.spacing = read();
	auto &incident = d.incident;
	incident.period = count(100000,1); incident.percent = count(1000);
	incident.base = count(10000); incident.cap = count(10000); incident.bonus = count(10000);
	incident.weight = count(10000); incident.sabotage_period = count(100000,1);
	incident.sabotage = count(10000); incident.low = count(100000); incident.high = count(100000);
	incident.silence = count(100000);
	w.combat.bearer_armor = count();
	w.combat.bearer_health = read();
	if (!ok || incident.low > incident.high) return false;
	for (int64_t k = 0; k < n; ++k) {
		auto &t = d.troops.emplace_back();
		t.type = count(int64_t(roster.size())-2,-1);
		t.morale = count();
		t.branch = count(5,-1);
		t.pace = read(10);
		if (!ok || (t.type >= 0 && (roster[size_t(t.type)].team != 1 || t.pace <= 0))) return false;
	}
	const M::Action actions[] = {M::RAM,M::ACCESS_WORK,M::LOB};
	for (int k = 0; k < 5; ++k) {
		auto &m = d.machines[size_t(k)];
		const auto *v = p.ptr()+at;
		at += 17;
		if (k < 3) {
			if (!decode_machine(m,v) || m.action != actions[k] || int64_t(v[4]) != q.hp[size_t(k)]) return false;
		} else {
			for (int j = 0; j < 17; ++j) if (!(std::abs(v[j]) <= (j == 7 ? 4294967295.0 : 100000.0))) return false;
			if (v[8] != -1 || v[7] < 0 || v[5] < 0 || v[5] > 10) return false;
			m.look = int64_t(v[7]);
			m.cover = v[5];
			m.wood = v[6] != 0;
		}
	}
	if (!d.wave.make(d,w,map)) return true; // inspection only for an unsupported strategy
	size_t population = w.actors.size();
	for (const auto &e : d.wave.entries) {
		if (e.engine) continue;
		const auto type = d.troops[size_t(e.kind)].type;
		if (type < 0) return true;
		population += size_t(roster[size_t(type)].size);
	}
	d.ready = population <= 2400;
	return true;
}

bool NativeSiegeSession::Core::deploy_opening() {
	auto &d = defense;
	const auto &plan = d.wave;
	d.budget = plan.budget;
	d.spent = plan.spent;
	d.west_spent = plan.western;
	d.waves = 1;
	d.next = plan.next_wave;
	w.siege_rules.engine_rate += plan.rate;
	const auto &buildings = plan.buildings;
	const auto smith = std::find(buildings.begin(),buildings.end(),1) != buildings.end();
	const auto guild = std::find(buildings.begin(),buildings.end(),4) != buildings.end();
	for (const auto &e : plan.entries) {
		if (e.engine) {
			auto &m = w.machines.emplace_back(d.machines[size_t(e.kind)]);
			m.key = {int64_t(w.machines.size()),w.generation};
			m.target_section = e.lane;
			m.position = e.point;
			m.hp = e.hp;
			m.bearers = e.crew;
			m.march_x = e.rally;
			m.march_speed = m.action == M::CAMP ? 1.0 : d.march;
			continue;
		}
		const auto &type = d.troops[size_t(e.kind)];
		const auto &stats = roster[size_t(type.type)];
		if (!enlist(size_t(type.type),e.point,stats.size) || !talk.enlist(w,size_t(type.type))) return false;
		auto &s = w.squads.back();
		s.spirit.initial = stats.size;
		s.spirit.baseline = type.morale;
		auto &march = orders.back().wave;
		march.lane = e.lane;
		march.rally = e.rally;
		march.pace = type.pace;
		if (e.kind == P::CREW) {
			if (w.machines.empty() || w.machines.back().bearers != s.key.id) return false;
			s.carried_engine = w.machines.back().key.id;
			march.pace = d.march;
			continue;
		}
		if (e.formed) {
			march.formed = true;
			march.marker = vec(map.x+340.0+(e.rally-map.x-map.half-140.0),e.point.y);
			march.pace = d.formation*d.side/(stats.speed*stats.pace);
		}
		auto &drill = s.drill;
		drill.damage_percent += d.vigor_damage;
		drill.guard_percent += d.vigor_guard;
		if (smith) drill.armor += d.armor;
		if (guild && (w.definitions[size_t(type.type)].tags & BattleEvents::MAGE)) drill.damage_percent += d.guild;
		for (const auto &tent : plan.tents) if (tent.branch == type.branch) {
			drill.damage_percent += d.tent_damage+(tent.level-1)*d.extra_level;
			drill.guard_percent += d.tent_guard+(tent.level-1)*d.extra_level;
		}
		for (const auto &key : s.members) {
			auto &a = w.actors[size_t(key.id-1)];
			a.hp = a.max_hp = a.max_hp*d.bonus_hp/100;
		}
	}
	return true;
}

void NativeSiegeSession::Core::move_column(size_t i, bool decide) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	auto &march = o.wave;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto &d = w.definitions[size_t(a.def_id)];
	const bool rear = curtain::run(map,size_t(march.lane)) == curtain::WEST;
	const bool far = rear ? s.anchor.x < march.rally : s.anchor.x > march.rally;
	if (!march.formed && !far) march.pace = 1;
	const auto previous = s.thought_tick;
	const auto pass = s.thought_pass;
	if (decide) {
		s.think_now = false;
		s.thought_pass = s.thought_tick = w.tick;
		o.mode = 0;
		o.every_tick = true;
	}
	if (rear && s.carried_engine < 0) {
		const bool mounted = s.wall_section >= 0;
		const bool outside = s.anchor.x < map.rear;
		const bool entry = outside && entrance(i,vec(keep.x,s.anchor.y));
		if ((mounted || entry) && decide && step_access(i)) return;
		if (!outside && !mounted && decide && storm_keep(i)) return;
		if (mounted || entry || !outside) {
			o.every_tick = false;
			if (decide) {
				const auto offset = (w.tick+s.key.id)%10;
				const bool lost = o.target != -1 && !first(o.target);
				if (lost || (think == 1 ? offset == 0 : w.tick-offset > previous))
					o.target = target_squad(i,lost);
			}
			if (o.target > 0) {
				s.thought_pass = pass;
				fight(i,decide);
				return;
			}
			s.think_now = s.wall_section >= 0 && s.wall_since == w.tick;
			if (s.wall_section < 0) move_anchor(i,keep,0);
			return;
		}
	}
	if (march.formed) {
		move_anchor(i,march.marker,3);
	} else if (s.carried_engine > 0) {
		const auto &m = w.machines[size_t(s.carried_engine-1)];
		const auto &lane = w.sections[size_t(m.target_section)];
		s.facing = vec(rear ? 1 : -1,0);
		move_anchor(i,lane.center-s.facing*real_t(map.half+m.reach),4);
	} else if (rear) {
		auto point = w.sections[size_t(march.lane)].center-vec(map.half+a.radius+3,0);
		if (std::abs(point.y-s.anchor.y) < map.span) point.y = s.anchor.y;
		if (d.tags & BattleEvents::RANGED) point.x -= real_t(d.reach*0.60);
		else if (d.tags & BattleEvents::CAVALRY) point.x -= 160;
		move_anchor(i,point,2.5);
	} else if (d.tags & BattleEvents::RANGED) {
		o.every_tick = false;
		move_anchor(i,keep,0);
	} else {
		double best = siege_shadow::inf;
		auto goal = vec(map.x+defense.wait,s.anchor.y);
		for (const auto &m : w.machines) {
			if ((m.action != M::RAM && m.action != M::ACCESS_WORK) || m.phase >= M::SPENT ||
					w.sections[size_t(m.target_section)].hp <= 0) continue;
			if (curtain::run(map,size_t(m.target_section)) != curtain::EAST) continue;
			double gap = std::abs(double(m.position.y)-s.anchor.y);
			if (m.target_section == march.lane) gap = std::max(0.0,gap-defense.spacing*0.5);
			if (gap >= best) continue;
			best = gap;
			if (m.action == M::ACCESS_WORK) {
				const auto &shape = roster[size_t(a.def_id)];
				const auto ranks = (s.members.size()-1)/o.files;
				goal = m.position + vec(30+double(ranks)*shape.spacing,0);
				continue;
			}
			double edge = map.x+defense.wait;
			for (const auto &t : w.towers) {
				if (t.damage <= 0 || t.hp <= 0) continue;
				const auto rise = std::abs(double(t.position.y)-m.position.y);
				const auto range = t.reach + 30;
				if (rise < range) edge = std::max(edge,t.position.x+std::sqrt(range*range-rise*rise));
			}
			goal = vec(std::min({edge,map.x+1000,m.position.x-30.0-a.radius}),m.position.y);
		}
		move_anchor(i,goal,2.5);
	}
}

bool NativeSiegeSession::Core::carried(BattleMachine &m) {
	if (m.phase >= M::SPENT) return true;
	auto &crew = w.squads[size_t(m.bearers-1)];
	if (crew.members.empty()) {
		m.phase = M::DESTROYED;
		m.hp = 0;
		m.moved_at = w.tick;
		return true;
	}
	const auto &section = w.sections[size_t(m.target_section)];
	if (section.hp == 0) {
		crew.carried_engine = -1;
		m.phase = M::SPENT;
		m.moved_at = w.tick;
		return true;
	}
	if (m.phase != M::APPROACH) {
		if (m.phase == M::WORK && w.tick >= m.ready_at) {
			m.ready_at = w.tick + std::max<int64_t>(1,m.period*100/(100+w.siege_rules.engine_rate));
			m.phase = M::ACCESS;
		}
		m.moved_at = w.tick;
		return true;
	}
	const auto before = m.position;
	m.position = crew.anchor;
	const auto outward = curtain::outward(curtain::run(map,size_t(m.target_section)));
	const auto landing = section.center + outward*real_t(map.half + m.reach);
	if (dist(crew.anchor,landing) <= 26) {
		m.position = landing;
		m.ready_at = w.tick + m.period;
		m.phase = M::WORK;
		m.moved_at = w.tick;
		crew.carried_engine = -1;
	}
	if (before.distance_squared_to(m.position) > 0.01) m.moved_at = w.tick;
	return true;
}

void NativeSiegeSession::Core::escort() {
	auto &d = defense;
	if (d.complete) return;
	if (w.tick%4 == 0) {
		d.escorted = d.blocked = false;
		const auto radius_sq = d.radius*d.radius;
		for (const auto &s : w.squads) {
			if (s.team != 0 || s.routed || s.wall_section >= 0 || s.members.empty() ||
					int64_t(s.members.size())*2 < s.spirit.initial || s.anchor.distance_squared_to(d.point)>radius_sq) continue;
			const auto &a = w.actors[size_t(s.members.front().id-1)];
			if (!airborne(a)) d.escorted = true;
		}
		for (auto i : bodies.query(d.point,d.radius+1)) {
			const auto &a = w.actors[i];
			if (a.team && a.alive && a.position.distance_squared_to(d.point) <= radius_sq) d.blocked = true;
		}
	}
	d.held = d.escorted && !d.blocked ? d.held+1 : 0;
	d.complete = d.held >= d.needed;
}
void NativeSiegeSession::Core::incidents() {
	auto &d = defense;
	auto &q = d.incident;
	BattleEvents dice(w);
	const auto roll = [&](int64_t chance) { return chance > 0 && dice.surge_wait(0,9999) < chance; };
	for (const auto &event : w.events) {
		if (event.kind == BattleEvents::DIED && event.source_team == 0) ++q.fallen;
	}
	// SiegeIncidents, after towers, hazards and the quarry. The two dice
	// share combat's PCG, unlike speech and the commander's stratagem.
	const auto chance = std::min(q.cap,q.base+q.bonus+q.fallen*q.weight)*q.percent/100;
	if (!q.broken && w.tick%q.period == 0 && roll(chance) && w.sections[size_t(gate)].hp > 0) {
		q.broken = true;
		operate_gate(gate,true,true);
		operate_gate(gate,false,true);
	}
	if (w.tick%q.sabotage_period || !roll(q.sabotage)) return;
	// This admission disallows field works and named building targets.
	// Ring turrets are never on the sabotage list.
	const auto fixed = w.towers.size()-size_t(turrets.count);
	int64_t standing = 0;
	for (size_t i = 0; i < fixed; ++i) if (w.towers[i].hp > 0) ++standing;
	auto picked = dice.surge_wait(0,standing);
	const bool blast = dice.surge_wait(0,1) == 0;
	for (size_t i = 0; i < fixed; ++i) {
		auto &t = w.towers[i];
		if (t.hp <= 0 || picked-- > 0) continue;
		if (blast) t.hp = std::max<int64_t>(0,t.hp-dice.surge_wait(q.low,q.high));
		else t.ready_at = std::max(t.ready_at,w.tick+q.silence);
		return;
	}
	keep_hp = std::max<int64_t>(0,keep_hp-dice.surge_wait(q.low,q.high));
}
} // namespace blackday
