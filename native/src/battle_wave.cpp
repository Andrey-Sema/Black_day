#include "native_siege_session.h"
#include "battle_structures.hpp"
#include "battle_tactics.hpp"
#include "battle_ring.hpp"
#include "battle_queue.hpp"
#include <limits>

namespace blackday {
using siege_shadow::vec;
using siege_shadow::dist;
using P = DefensePlan;
using M = BattleMachine;

bool NativeSiegeSession::Core::wave_setup(const F &p) {
	w.pressure.enabled = true;
	w.pressure.front = map.x;
	auto &d = defense;
	auto &q = d.rules;
	const auto n = q.types;
	if (p.size() < 92 + 14 + 27 + n*5 + 4 + 7 + (d.wave_count-1)*2 + 17*6) return BD_NO;
	bool ok = true;
	int64_t at = 92;
	auto read = [&](double high = 1000, double low = 0) {
		if (at>=p.size()) { ok=false; return 0.0; }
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
	d.lie_damage = count(100); d.lie_guard = count(100); d.lie_aim = count(100); d.lie_morale = count(100);
	d.extra_spacing = read(1000,1);
	auto &incident = d.incident;
	incident.period = count(100000,1); incident.percent = count(1000);
	incident.base = count(10000); incident.cap = count(10000); incident.bonus = count(10000);
	incident.weight = count(10000); incident.sabotage_period = count(100000,1);
	incident.sabotage = count(10000); incident.low = count(100000); incident.high = count(100000);
	incident.silence = count(100000);
	incident.threshold = count(10000);
	incident.interval = count(100000,1);
	incident.chance = count(10000);
	incident.extra = count(10000);
	incident.ceiling = count(10000);
	incident.grace = count(100000);
	incident.boost = count(1000);
	incident.pace = read(10,0.001);
	incident.broken = count(1) != 0;
	w.combat.bearer_armor = count();
	w.combat.bearer_health = read();
	w.combat.wall_guard = count(90); // SiegeBattle.wall_guard: keep works, boons, doctrine
	auto &find = w.find;
	find.chance = count(10000);
	find.low = count(100000);
	find.high = count(100000);
	find.cap = count(1000000);
	find.cooldown = count(100000);
	if (!ok || incident.low > incident.high || find.low > find.high) return BD_NO;
	for (int64_t k = 0; k < n; ++k) {
		auto &t = d.troops.emplace_back();
		t.type = count(int64_t(roster.size())-2,-1);
		t.morale = count();
		t.branch = count(5,-1);
		t.pace = read(10);
		const bool lucky = count(1) != 0;
		if (!ok || (t.type >= 0 && (roster[size_t(t.type)].team != 1 || t.pace <= 0))) return BD_NO;
		if (t.type >= 0) w.definitions[size_t(t.type)].lucky = lucky;
	}
	for (auto &unit : incident.relief) {
		unit.type = count(int64_t(roster.size()) - 2);
		unit.morale = count();
		if (!ok || roster[size_t(unit.type)].team != 0) return BD_NO;
	}
	if (d.evacuation.enabled) {
		auto &evac = d.evacuation;
		evac.type = count(int64_t(roster.size())-1);
		evac.morale = count();
		// The optional summon template is between the civilians and the ring emitter.
		const int64_t tail = d.civilian_tail();
		if (!ok || int64_t(roster.size()) < tail || evac.type != int64_t(roster.size())-tail || roster[size_t(evac.type)].team ||
				roster[size_t(evac.type)].size != 8 || w.definitions[size_t(evac.type)].tags) return BD_NO;
		w.definitions[size_t(evac.type)].tags |= BattleEvents::CIVILIAN;
	}
	q.cost[P::BALLISTA] = count(100000,1);
	q.hp[P::BALLISTA] = count(100000,1);
	q.battery_max = count(100);
	q.per_battery = count(100,1);
	q.turn = read(10000,1);
	q.lane_span = read(10000,1);
	d.melee_factor = read(10);
	for (size_t j=1;j<size_t(d.wave_count);++j) {
		q.dice[j] = uint64_t(count(4294967295LL));
		q.dice[j] |= uint64_t(count(4294967295LL))<<32;
	}
	if (!ok) return BD_NO;
	const M::Action actions[] = {M::RAM,M::ACCESS_WORK,M::LOB,M::CAMP,M::CAMP,M::BOLT};
	for (int k = 0; k < 6; ++k) {
		auto &m = d.machines[size_t(k)];
		const auto *v = p.ptr()+at;
		at += 17;
		if (k < 3 || k == P::BALLISTA) {
			if (!decode_machine(m,v) || m.action != actions[k] || int64_t(v[4]) != q.hp[size_t(k)]) return BD_NO;
		} else {
			for (int j = 0; j < 17; ++j) if (!(std::abs(v[j]) <= (j == 7 ? 4294967295.0 : 100000.0))) return BD_NO;
			if (v[8] != -1 || v[7] < 0 || v[5] < 0 || v[5] > 10) return BD_NO;
			m.look = int64_t(v[7]);
			m.cover = v[5];
			m.wood = v[6] != 0;
		}
	}
	for (auto &aid : d.aid) {
		aid.period = count(1000000,1);
		aid.chance = read(1);
		const auto groups = count(n);
		if (!ok || end / aid.period > 512) return BD_NO;
		for (int64_t j=0;j<groups;++j) {
			const auto k = count(n-1);
			const auto total = count(10);
			if (!ok || d.troops[size_t(k)].type < 0 || k==P::CREW) return BD_NO;
			aid.roster.emplace_back(k,total);
		}
		for (int64_t t=aid.period;t<=end;t+=aid.period) {
			const auto low = uint64_t(count(4294967295LL));
			aid.dice.push_back(low | (uint64_t(count(4294967295LL))<<32));
		}
	}
	if (d.day >= 2 && !d.raid) {
		if (!q.intel) return BD_NO;
		d.dressing_period = count(10000,1);
		d.inherited_stakes = count(12);
		const auto buildings = count(6);
		for (int64_t j = 0; j < buildings; ++j) {
			const auto kind = count(5);
			const auto &b = d.inherited_buildings;
			if (std::find(b.begin(),b.end(),kind) != b.end()) return BD_NO;
			d.inherited_buildings.push_back(kind);
		}
		const auto tents = count(6);
		for (int64_t j = 0; j < tents; ++j) {
			const auto branch = count(5);
			const auto &t = d.inherited_tents;
			if (std::any_of(t.begin(),t.end(),[&](auto &v){ return v.branch == branch; })) return BD_NO;
			d.inherited_tents.push_back({branch,count(3,1),count(6000)});
		}
		for (size_t j = 0; j < map.front.size(); ++j) d.intel.push_back(count(120,-210));
		d.seen_ranged = count(30);
		d.seen_riders = count(30);
		d.pavise = count(n-1,7);
		d.pavise_cost = count(100000,1);
		d.pike = count(n-1,7);
		d.pike_cost = count(100000,1);
		if (!ok || d.troops[size_t(d.pavise)].type < 0 || d.troops[size_t(d.pike)].type < 0) return BD_NO;
	}
	if (d.town || (!d.raid && d.day >= 2)) {
		int64_t rallies = 0, heal = 0, threshold = 0;
		if (d.town) {
			constexpr int64_t keep_armor_tag = 32, full_forge = 16, bonus_mask = 15;
			const auto armor = count(keep_armor_tag | full_forge | 10);
			if (armor <= 2) {
				w.combat.supply_armor = armor; // byte-compatible legacy inputs
			} else {
				const auto keep_bonus = armor & bonus_mask;
				const bool forge = armor & full_forge;
				constexpr int64_t forge_sites = (int64_t{1} << 1) | (int64_t{1} << 3);
				// Daylight's camp mask has the defender's purchases. Raids do
				// not import that mask; the signed host verifies the two sites
				// and their crew on both paths.
				if (!(armor & keep_armor_tag) || keep_bonus < 1 || keep_bonus > 10 ||
						(forge && !d.raid && (q.keep & forge_sites) != forge_sites)) return BD_NO;
				w.combat.supply_armor = keep_bonus + (forge ? 2 : 0);
			}
			rallies = count(10);
			// Zero without the barracks or the infirmary among the battle's buildings.
			heal = count(1000);
			threshold = count(100);
			auto &ability = d.hero;
			ability.hero = count(int64_t(w.squads.size()));
			ability.cooldown = count(100000);
			ability.duration = count(10000);
			ability.reach = read(10000,0);
			if (ability.hero) {
				const auto &leader = w.squads[size_t(ability.hero-1)];
				if (!ability.cooldown || !ability.duration || !ability.reach || leader.team != 0 ||
						leader.members.size()!=1 || leader.spirit.role!=BattleSpirit::CAPTAIN) return BD_NO;
			} else if (ability.cooldown || ability.duration || ability.reach) return BD_NO;
		}
		const auto sites = count(d.town ? MAX_YARD_SITES : 3);
		if (sites || d.town) {
			if (d.town) {
				// Named sabotage targets are SiegeIncidents.buildings, sent in full.
				d.named_sites = count(8);
				// The store keeps the health it carried in: whole, damaged in an earlier
				// battle, or blown up. A second morning without the structure may
				// still have ordinary powder in reserve but must not list a warehouse.
				constexpr int64_t warehouse = int64_t{1} << 5; // EnemyCamp.BUILDINGS
				if (w.powder_hp > 135 || (w.powder_hp == 0 && !d.raid &&
						(d.day < 2 || (d.day == 2 && (q.keep & warehouse)))) ||
						(heal && !threshold)) return BD_NO;
				d.extra_rallies = rallies;
				d.infirmary_heal = heal;
				d.infirmary_return = threshold;
			} else {
				if (sites != 3 || w.powder_hp || q.keep != ((1 << 1) | (1 << 3))) return BD_NO;
				d.named_sites = 2;
			}
			int seen = 0;
			const double half_width = read(200,1), half_height = read(200,1);
			if (d.town && (half_width != 46 || half_height != 35)) return BD_NO;
			d.half_size = vec(half_width,half_height);
			for (int64_t j = 0; j < sites; ++j) {
				// The site's index among the named targets; houses and other
				// unnamed buildings are physical targets, never sabotage tickets. A trade
				// can hold several houses in the town: they share its one ticket.
				const auto name = d.town ? count(d.named_sites-1,-1) : count(1,-1);
				if (!ok || (!d.town && (seen & (1 << (name+1))))) return BD_NO;
				seen |= 1 << (name+1);
				const double x = read(100000,-100000), y = read(100000,-100000);
				const auto hp = count(100000,1);
				const auto point = vec(x,y);
				const godot::Rect2 rect(point-d.half_size,d.half_size*2.0f);
				if (!ok || !map.holds(rect)) return BD_NO;
				for (const auto &other : d.yard) {
					if (rect.intersects({other.point-d.half_size,d.half_size*2.0f})) return BD_NO;
				}
				d.yard.push_back({point,hp,name});
			}
		}
		if (d.town && d.faction_wave()) {
			// SiegeSession.Defense.Town.append_answer, same order.
			auto &a = d.answer;
			a.enabled = true;
			for (auto [kind,cost] : {std::pair{&a.screen,&a.screen_cost},{&a.brace,&a.brace_cost},
					{&a.crossbow,&a.crossbow_cost},{&a.pavise,&a.pavise_cost},{&a.pike,&a.pike_cost}}) {
				*kind = count(n-1,kind == &a.pavise ? -2 : -1);
				*cost = count(100000,1);
				if (*kind == -2) {
					// Town.counter_template: a troop row like the roster's.
					auto &t = a.counter;
					t.type = count(int64_t(roster.size())-2);
					t.morale = count();
					t.branch = count(5,-1);
					t.pace = read(10);
					a.counter_lucky = count(1) != 0;
					a.extra = true;
					if (!ok || roster[size_t(t.type)].team != 1 || t.pace <= 0) return BD_NO;
					continue;
				}
				if (!ok || (*kind >= 0 && d.troops[size_t(*kind)].type < 0)) return BD_NO;
			}
			a.ranged = count(1000,1);
			a.riders = count(1000,1);
			a.weight = count(10);
			if (!ok) return BD_NO;
		}
	}
	if (d.raid) {
		d.saboteur = count(n-1,7);
		d.raid_cost = count(100000,1);
		d.raid_extra = count(40);
		w.combat.smoke_radius = read(1000,1);
		w.combat.smoke_spread = read(1000);
		d.adapt_ranged = count(1000,1);
		d.adapt_riders = count(1000,1);
		d.pavise = count(n-1,7);
		d.pavise_cost = count(100000,1);
		d.pike = count(n-1,7);
		d.pike_cost = count(100000,1);
		if (!ok || d.troops[size_t(d.pavise)].type < 0 || d.troops[size_t(d.pike)].type < 0) return BD_NO;
		d.petard_damage = count(100000,1);
		d.miner_damage = count(100000,1);
		// NightRaid._equipment: the charges, each with its price, health and template.
		for (const auto kind : {P::PETARDIER, P::MINER}) {
			q.cost[kind] = count(100000,-1);
			q.hp[kind] = count(100000,1);
			auto &m = d.machines[size_t(kind)];
			const auto *v = p.ptr()+at;
			if (!ok || at+17 > p.size() || !decode_machine(m,v) || int64_t(v[4]) != q.hp[kind] ||
					m.action != (kind == P::PETARDIER ? M::GATE_BLAST : M::DIG)) return BD_NO;
			at += 17;
		}
		const auto camp_count = count(12);
		if (!ok || d.troops[size_t(d.saboteur)].type < 0 ||
				!(w.definitions[size_t(d.troops[size_t(d.saboteur)].type)].tags & BattleEvents::SABOTEUR)) return BD_NO;
		for (int64_t j = 0; j < camp_count; ++j) {
			const auto kind = count(P::BUILDING,P::TENT);
			const auto slot = count(int64_t(map.front.size())-1);
			const double x = read(100000,-100000);
			const double y = read(100000,-100000);
			const auto health = count(100000,1);
			if (!ok || !map.bounds.has_point(vec(x,y))) return BD_NO;
			auto &m = w.machines.emplace_back(d.machines[size_t(kind)]);
			m.key = {j+1,w.generation};
			m.target_section = slot;
			m.position = vec(x,y);
			m.hp = health;
			d.engine_caps.push_back(health);
		}
		if (d.difficulty) {
			// A veteran raid's second front sends the faction's flank rider.
			d.raid_flank = count(n-1,7);
			d.raid_flank_cost = count(100000,1);
			if (!ok || d.troops[size_t(d.raid_flank)].type < 0) return BD_NO;
		}
		if (d.oaths & 4) {
			d.wight = count(n-1,P::ARCHER+1);
			d.wight_cost = count(10000,1);
			if (!ok || d.troops[size_t(d.wight)].type < 0 ||
					!(w.definitions[size_t(d.troops[size_t(d.wight)].type)].tags & BattleEvents::UNDEAD)) return BD_NO;
		}
	}
	d.decoy_ticks = count(100000,1);
	d.decoy_distance = read(10000); d.decoy_sweep = read(10000);
	// Read the same authored triplet for any single-officer contract. The
	// troop-kind indices and the definition indices belong to different tables.
	const auto import_single_officer = [&](int pick, int64_t first_slot = -1) {
		struct Role { int64_t kind, cost, type; };
		std::array<Role,3> roles{};
		for (auto &role : roles) {
			role.kind = count(n-1,P::ARCHER+1);
			role.cost = count(100000,1);
		}
		const double gap = read(1000,1), reach = read(1000,1);
		const auto support = count();
		const double pull = read(1,0.001);
		const auto shock = count(100,1), ticks = count(10000,1);
		const double charge = read(10,0);
		const auto rallies = count(100,1);
		const auto last_type = int64_t(roster.size())-2;
		for (auto &role : roles) role.type = count(last_type);
		if (!ok || pick < -1 || pick >= int(roles.size())) return false;
		for (size_t i = 0; i < roles.size(); ++i) {
			const auto &role = roles[i];
			const auto idx = size_t(role.type);
			const auto tags = w.definitions[idx].tags;
			if ((first_slot >= 0 && role.kind != first_slot+int64_t(i)) ||
					d.troops[size_t(role.kind)].type != role.type ||
					roster[idx].team != 1 || roster[idx].size != 1 || !(tags & BattleEvents::INFANTRY) ||
					(tags & (BattleEvents::CAVALRY | BattleEvents::RANGED)) ||
					std::count_if(d.troops.begin(),d.troops.end(),[&](const auto &t){ return t.type == role.type; }) != 1)
				return false;
			for (size_t j = 0; j < i; ++j)
				if (roles[j].kind == role.kind || roles[j].type == role.type) return false;
		}
		if (pick < 0) return true;
		const auto &role = roles[size_t(pick)];
		auto &officer = d.drill;
		officer.kind = role.kind;
		officer.cost = role.cost;
		officer.gap = gap;
		officer.reach = reach;
		officer.support = support;
		auto &unit = w.definitions[size_t(role.type)];
		unit.tags |= BattleEvents::DRILL;
		if (pick == 0) officer.pull = pull;
		else if (pick == 1) {
			officer.cry_shock = shock;
			officer.cry_ticks = ticks;
			unit.charge_bonus = charge;
			unit.tags |= BattleEvents::FEAR;
		} else officer.bulwark_rallies = rallies;
		return true;
	};
	// The veteran roster ends with the marshal. In a sworn company
	// he precedes both escort captains; none can alias a line troop.
	auto marshal = [&](int64_t expected) {
		auto &chief = d.marshal;
		chief.kind = count(n-1,P::ARCHER+1);
		chief.cost = count(10000,1);
		chief.reach = read(10000,1);
		chief.resolve = count(1000);
		chief.percent = count(100,1);
		chief.factor = read(1,0.01);
		chief.radius = read(10000,1);
		chief.shock = count(1000);
		if (!ok || chief.kind != expected || d.sortie.cost[size_t(chief.kind)] ||
				d.troops[size_t(chief.kind)].type < 0) return false;
		const auto type = size_t(d.troops[size_t(chief.kind)].type);
		if (roster[type].size != 1 || roster[type].team != 1) return false;
		w.definitions[type].tags |= BattleEvents::LEADER;
		if (d.baron_boss) w.definitions[type].tags |= BattleEvents::FEAR;
		return true;
	};
	auto field_camp = [&]() {
		if (q.gate < 0 || q.gate >= int64_t(map.front.size()) || !map.front[size_t(q.gate)].open) return false;
		auto &m = w.machines.emplace_back();
		m.key = {1,w.generation};
		m.target_section = q.gate;
		m.hp = count(100000,1);
		const double x = read(100000,-100000), y = read(100000,-100000);
		m.position = vec(x,y);
		m.look = count(4294967295LL);
		m.cover = read(10);
		m.wood = count(1) != 0;
		if (!ok || !map.bounds.has_point(m.position) ||
				m.position != vec(map.x+map.half+118,map.front[size_t(q.gate)].middle())) return false;
		d.engine_caps.push_back(m.hp);
		return true;
	};
	if (d.evacuation.enabled || d.company.enabled || d.bank) {
		const bool ford = d.company.enabled && d.evacuation.beasts;
		int company_tail = 6+12+6+2+17;
		if (d.horde) company_tail += d.bank ? 5 : d.burnt ? 8 : d.ram_objective ? 6 : (d.ashwatch || d.snowbound || d.hearth) ? 7 : 4; // wight, war officer, tunnel and frenzy replace six imperial fields
		else if (d.sworn_marshal()) company_tail += 8+(d.lock_ford ? 0 : 2); // leader rules, optional wind
		else if (d.crossroads) company_tail += 6+2; // camp, wind
		else if (d.reed) company_tail += 3+4+4-6; // crossing, two officer types and summons replace the six standard fields.
		else if (d.fen || d.crown) company_tail += 1+3+2+(d.sunken ? 6-5 : 0); // A six-field camp replaces the five war-captain fields.
		else if (d.well.enabled) company_tail += d.hollow ? 7 : 4; // weather + well, Hollow officer/summoning delta
		else if (d.bridge) company_tail += 1;        // sight or rain
		else if (d.gates || d.beacon) company_tail += 2;         // wind
		else if (d.company_evacuation()) company_tail += 3;
		const int tail = ford ? 7+8+15+(d.sortie.enabled ? 5 : 0) : ((d.company.enabled || d.bank) ? company_tail : (d.evacuation.beasts ? 7+8 : 14+8));
		if (d.evacuation.beasts) {
			if (water.primary_gate() != q.gate || !(ford ? water.plain_ford() : water.plain_port())) return BD_NO;
		} else if (d.bank) {
			if (!water.plain_ford() || water.primary_gate() != q.gate) return BD_NO;
		} else if (d.ram_objective) {
			if (!water.palisade_pass() || water.primary_gate() != q.gate) return BD_NO;
		} else if (d.crossroads || d.crown || d.burnt || d.hearth) {
			if (!water.palisade_plain() || water.primary_gate() != q.gate) return BD_NO;
		} else if (d.beacon || d.horde) {
			if (!water.hill_pass() || water.primary_gate() != q.gate) return BD_NO;
		} else if (d.lock_ford || d.bell) {
			if (!water.palisade_ford() || water.primary_gate() != q.gate) return BD_NO;
		} else if (d.fen) {
			if (!water.braided_ford() || water.primary_gate() != q.gate) return BD_NO;
		} else if (d.well.inland) {
			if (water.active()) return BD_NO;
		} else if (d.gates || d.well.enabled || d.sworn_marshal() || d.company_evacuation()) {
			const bool valid = (d.cargo || d.well.enabled || d.sworn_marshal()) ? water.palisade_port() :
					(d.bridge || d.ferry) ? water.braided_ford() : water.coastal_river();
			if (!valid || water.primary_gate() != q.gate) return BD_NO;
		} else if (water.active()) return BD_NO;
		// No barn packet on the bridges or at the dry sortie. Do not
		// mistake captain RNG or the real sortie objective for a purse.
		const bool has_barn = d.horde ? d.ashwatch || d.snowbound || d.hearth :
				!d.crown && !d.bridge && !d.crossroads && !d.lock_ford && !d.well.enabled && (!d.fen || d.rain_company());
		if (p.size()-at != (has_barn ? 5 : 0)+3+tail+d.wave_count) return BD_NO;
		if (has_barn) {
			auto &barn = d.barn;
			barn.gold = count(10000,1);
			const double x = read(100000,-100000), y = read(100000,-100000);
			barn.point = vec(x,y);
			barn.reach = read(1000,1);
			(void)count(4294967295LL); // No bandit ambush on this route.
			barn.armed = false;
			if (!ok || !map.bounds.has_point(barn.point) || x <= map.x+map.half+200) return BD_NO;
		}
	} else if (d.marshal.enabled) {
		// The Empire ford and the Baron hill have different barn and weather contracts.
		if (d.baron_boss) {
			// Orchard Camp: an unguarded purse and no ford.
			const int64_t roster_slots = d.single_officer_templates ? 3 : 0;
			const int64_t role_fields = d.single_officer_templates ? 17 : 0;
			if (water.active() || n != 24+roster_slots || p.size()-at != 5+3+8+8+4+d.wave_count+role_fields) return BD_NO;
		} else if (!water.plain_ford() || water.primary_gate() != q.gate ||
				d.troops[P::RONDASH].type < 0 || p.size()-at != 5+3+6+14+d.wave_count+17) return BD_NO;
		auto &barn = d.barn;
		barn.gold = count(10000,1);
		const double x = read(100000,-100000), y = read(100000,-100000);
		barn.point = vec(x,y);
		barn.reach = read(1000,1);
		const auto text = count(4294967295LL);
		if (!ok || !map.bounds.has_point(barn.point) || barn.point.x <= map.x+map.half+200) return BD_NO;
		barn.armed = !d.baron_boss;
		if (barn.armed && talk.active()) {
			barn.line = int64_t(talk.words.size());
			talk.words.push_back(text);
		}
	}
	bool shield = false, war = false;
	int story_officer = -1;
	if (d.faction_wave() || d.veteran.enabled) {
		// Roll from the independent captain stream; unsupported officer
		// composition must fail before the owner is allowed a first tick.
		if (p.size()-at < 3 || q.gate >= int64_t(map.front.size())) return BD_NO;
		uint64_t dice = uint64_t(count(4294967295LL));
		dice |= uint64_t(count(4294967295LL))<<32;
		const auto chance = count(100);
		uint32_t sample;
		do sample = BattleEvents::draw(dice,(1442695040888963407ULL << 1) | 1);
		while (sample < (0u-100u)%100u);
		if (d.company.enabled && d.evacuation.beasts) {
			// Only one kind in the faction list. The captain stream is
			// independent of combat; a different roll is not this slice.
			const bool extra = sample%100 < chance;
			if (extra == d.sortie.enabled) return BD_NO;
			d.company.count = extra ? 4 : 2;
			d.company.picks.fill(1);
		} else if (d.company.enabled) {
			auto &group = d.company;
			group.count = sample%100 < chance ? 4 : 2;
			for (int i = 0; i < group.count; ++i) {
				do sample = BattleEvents::draw(dice,(1442695040888963407ULL << 1) | 1);
				while (sample < (0u-3u)%3u);
				// Empire roster has *two* entries for drill captain.
				// The Hollow Host rolls shield, drill and war in that order.
				group.picks[size_t(i)] = d.hollow ? (sample%3 == 2 ? 1 : sample%3 ? 0 : 2) : (sample%3 == 2 ? 2 : d.horde ? 1 : 0);
			}
			if (d.hearth) {
				if (group.count != 4 || group.picks != std::array<int,4>{1,1,1,1}) return BD_NO;
			} else if (d.horde) {
				if (group.count != 2 || group.picks[0]!=((d.burnt || d.ram_objective) ? 2 : 1) ||
						group.picks[1]!=((d.ashwatch || d.burnt) ? 2 : 1)) return BD_NO;
			} else if (d.crown) {
				if (group.count != 4 || group.picks != std::array<int,4>{1,2,1,1}) return BD_NO;
			} else if (d.reed) {
				if (group.count != 4 || group.picks != std::array<int,4>{0,0,0,2}) return BD_NO;
			} else if (d.hollow) {
				const int first = d.sunken || d.rain_company() ? 2 : d.fen ? 0 : 1;
				if (group.count != 2 || group.picks[0] != first || group.picks[1] != (d.sunken ? 2 : 1)) return BD_NO;
			} else if (d.bridge || d.cargo || d.well.inland) {
				if (group.count != 2 || group.picks[0] != (d.dark_ford ? 0 : 2) || group.picks[1] != 0) return BD_NO;
			} else if (d.well.enabled || d.beacon || d.gates || d.crossroads || d.sworn_marshal()) {
				const int expect = d.lock_ford ? 2 : 0;
				if (group.count != 2 || group.picks[0] != expect || group.picks[1] != expect) return BD_NO;
			} else if (d.ferry) {
				if (group.count != 2 || group.picks[0] != 0 || group.picks[1] != 2) return BD_NO;
			} else if (d.company_evacuation()) {
				if (group.count != 2 || group.picks[0] != 2 || group.picks[1] != 2) return BD_NO;
			} else if (group.count != 4 || group.picks != std::array<int,4>{2,0,2,2}) return BD_NO;
		} else if (d.single_officer_templates) {
			// This is a single ordinary (non-oathbound) officer. Do not
			// enable veteran tactics merely to make a paid roster legal.
			if (sample%100 < chance) {
				do sample = BattleEvents::draw(dice,(1442695040888963407ULL << 1) | 1);
				while (sample < (0u-3u)%3u);
				story_officer = int(sample%3);
			}
		} else if (d.hard_story) {
			if (sample%100 < chance) {
				do sample = BattleEvents::draw(dice,(1442695040888963407ULL << 1) | 1);
				while (sample < (0u-3u)%3u);
				// As on the authored mornings, only the Hard level's officer goes out after day one.
				if (d.day == 1 || d.dread_line()) story_officer = int(sample%3);
			}
		} else if (d.oathbound()) {
			// The opening pair is guaranteed; any late reinforcements
			// or a different pair still require a different contract.
			if (sample%100 < chance) return BD_NO;
			auto pick = [&]() {
				do sample = BattleEvents::draw(dice,(1442695040888963407ULL << 1) | 1);
				while (sample < (0u-3u)%3u);
				return sample%3;
			};
			const auto first = pick();
			const auto second = pick();
			if (!((first==1 && second==0) || (first==0 && second==1))) return BD_NO;
			d.war_first = first==1;
			war = true;
		} else if (sample%100 < chance) {
			if (d.evacuation.beasts || (!d.veteran.enabled && !d.evacuation.enabled)) return BD_NO;
			do sample = BattleEvents::draw(dice,(1442695040888963407ULL << 1) | 1);
			while (sample < (0u-3u)%3u);
			war = sample%3 == 1;
			shield = sample%3 == 2;
			// A later veteran morning keeps any officer home (below), a drill captain too.
			if (!war && !shield && !(d.veteran.enabled && d.day >= 2)) return BD_NO;
		}
	}
	if (d.veteran.enabled) {
		if (d.town) {
			d.pavise = count(n-1,P::ARCHER+1);
			d.pavise_cost = count(100000,1);
			d.pike = count(n-1,P::ARCHER+1);
			d.pike_cost = count(100000,1);
			d.adapt_ranged = count(1000,1);
			d.adapt_riders = count(1000,1);
			d.veteran.counter_weight = count(10);
			if (!ok || d.pavise == d.pike || d.troops[size_t(d.pavise)].type < 0 ||
					d.troops[size_t(d.pike)].type < 0) return BD_NO;
		}
		const auto tail = p.size()-at-9-d.wave_count;
		// A later veteran morning adds the camp and intel block read above.
		if ((!d.hard_story && d.wave_count != 3) || (d.day != 1 && d.oathbound())) return BD_NO;
		// A later veteran morning carries no officer contract: a rolled officer stays home.
		if (d.day >= 2) war = shield = false;
		if (d.hard_story) {
			if (tail != 21 && tail != 27) return BD_NO;
		} else if (d.oathbound()) {
			if (tail != 13 && tail != 17) return BD_NO;
		} else {
			// The night-raid oath leaves the ordinary veteran's daylight contract unchanged.
			const auto day_oaths = d.oaths == 2 ? 0 : d.oaths;
			if (day_oaths && (day_oaths != 1 || !tail)) return BD_NO;
			if (war ? (tail != 9 || day_oaths) : shield ? tail != 11 : (tail != 0 && tail != 6)) return BD_NO;
		}
		auto &v = d.veteran;
		v.medic = count(n-1,P::ARCHER+1);
		v.care = count(10000,1);
		v.smoke = count(10000,1);
		d.saboteur = count(n-1,7);
		w.combat.smoke_radius = read(1000,1);
		w.combat.smoke_spread = read(1000);
		if (!ok || d.troops[size_t(d.saboteur)].type < 0 ||
				!(w.definitions[size_t(d.troops[size_t(d.saboteur)].type)].tags & BattleEvents::SABOTEUR)) return BD_NO;
		v.sappers = count(8);
		v.traps_per_sapper = count(100,1);
		for (int64_t i = 0; i < d.wave_count; ++i) v.flank_seed[size_t(i)] = count(4294967295LL);
		d.dressing_period = count(10000,1);
		if (!d.hard_story && ((tail && !war) || tail == 17)) {
			// Optional veteran extension. Do not accept an armed purse
			// or a reserve whose release overlaps the next wave.
			d.barn.gold = count(10000,1);
			const auto x = read(100000,-100000), y = read(100000,-100000);
			d.barn.point = vec(x,y);
			d.barn.reach = read(1000,1);
			d.barn.armed = false;
			if (!map.bounds.has_point(d.barn.point) || x <= map.x+map.half+200) return BD_NO;
		}
		if (d.hard_story && tail == 27) {
			auto &barn = d.barn;
			barn.gold = count(10000,1);
			const auto x = read(100000,-100000), y = read(100000,-100000);
			barn.point = vec(x,y);
			barn.reach = read(1000,1);
			const auto text = count(4294967295LL);
			barn.armed = count(1) != 0;
			if (!ok || d.reserve_task || !map.bounds.has_point(barn.point) ||
					x <= map.x+map.half+200 || d.troops[P::RONDASH].type < 0) return BD_NO;
			if (barn.armed && talk.active()) {
				barn.line = int64_t(talk.words.size());
				talk.words.push_back(text);
			}
		}
		if (tail) {
			// Reserve releases need not be paired with a barn incident.
			v.reserve_percent = count(80,1);
			v.reserve_delay = count(10000,1);
			if (v.reserve_delay >= q.interval*100/q.speed ||
					d.troops[P::SWORD].type < 0 || d.troops[P::CROSSBOW].type < 0) return BD_NO;
		}
		if (d.hard_story) {
			d.wight = count(n-1,P::ARCHER+1);
			d.wight_cost = count(10000,1);
			if (!ok || d.troops[size_t(d.wight)].type < 0 ||
					!(w.definitions[size_t(d.troops[size_t(d.wight)].type)].tags & BattleEvents::UNDEAD) ||
					!import_single_officer(story_officer)) return BD_NO;
		}
		if (shield || war) {
			auto &officer = d.oathbound() ? d.war : d.drill;
			officer.cost = count(100000,1);
			officer.gap = read(1000,1);
			officer.reach = read(1000,1);
			officer.support = count();
			if (war) {
				officer.cry_shock = count(100,1);
				officer.cry_ticks = count(10000,1);
			} else officer.bulwark_rallies = count(100,1);
			if (!ok || n <= P::ARCHER+2 || v.medic != n-(d.oathbound() ? 3 : 2) || d.troops[size_t(n-1)].type < 0) return BD_NO;
			officer.kind = n-1;
			auto &unit = w.definitions[size_t(d.troops[size_t(officer.kind)].type)];
			unit.tags |= BattleEvents::DRILL;
			if (war) {
				// Foot charge uses the standard run counter, without the
				// CAVALRY class or its charge-cycle tactic.
				if (!(unit.tags & BattleEvents::INFANTRY) || (unit.tags & (BattleEvents::CAVALRY | BattleEvents::RANGED))) return BD_NO;
				unit.charge_bonus = read(10,0);
				unit.tags |= BattleEvents::FEAR;
			}
		}
		if (d.oathbound()) {
			auto &other = d.drill;
			other.cost = count(100000,1);
			other.gap = d.war.gap;
			other.reach = d.war.reach;
			other.support = d.war.support;
			other.pull = read(1,0.001);
			other.kind = n-2;
			d.wight = count(v.medic-1,P::ARCHER+1);
			d.wight_cost = count(10000,1);
			if (!ok || d.troops[size_t(other.kind)].type < 0 || d.troops[size_t(d.wight)].type < 0) return BD_NO;
			auto &unit = w.definitions[size_t(d.troops[size_t(other.kind)].type)];
			unit.tags |= BattleEvents::DRILL;
			const auto &dead = w.definitions[size_t(d.troops[size_t(d.wight)].type)];
			if (!(dead.tags & BattleEvents::UNDEAD) || !(dead.tags & BattleEvents::FEAR)) return BD_NO;
		}
		if (!ok || d.troops[size_t(v.medic)].type < 0) return BD_NO;
		w.definitions[size_t(d.troops[size_t(v.medic)].type)].tags |= BattleEvents::SPECIALIST | BattleEvents::VITAL;
	} else if ((d.company.enabled || d.bank) && !d.evacuation.beasts) {
		auto &f = d.sortie;
		for (auto *kind : {&f.line,&f.special,&f.flank}) {
			*kind = count(n-((d.hollow || d.horde) ? 2 : 3));
			if (!ok || d.troops[size_t(*kind)].type < 0 || f.cost[size_t(*kind)]) return BD_NO;
			f.cost[size_t(*kind)] = count(10000,1);
		}
		if (d.rain_company()) {
			w.combat.rain_misfire = read(1);
		} else if (d.bank || d.ashwatch || d.dark_ford || d.crown || (d.fen && !d.reed)) {
			if (d.sunken && !field_camp()) return BD_NO;
			// Sight, not a wet weapon roll. No refugee packet on this map.
			d.visibility = read(1,0.01);
			if (d.visibility >= 1) return BD_NO;
		} else if (d.bridge || d.well.enabled) {
			if (d.hollow) {
				d.visibility = read(1,0.01);
				if (d.visibility >= 1) return BD_NO;
			} else if (!d.hearth) w.combat.rain_misfire = read(1);
			if (d.well.enabled) {
				auto &well = d.well;
				well.point = vec((line+map.x)*0.5, map.bounds.get_center().y);
				well.reach = read(1000,1);
				well.limit = count(100000,1);
				well.recover = count(well.limit,1);
				if (!ok || line <= map.rear || line >= map.x || !map.bounds.has_point(well.point) ||
						curtain::outside(map,well.point)) return BD_NO;
			}
		} else if (d.beacon || d.gates || d.crossroads || d.sworn_marshal()) {
			if (d.crossroads && !field_camp()) return BD_NO;
			if (d.sworn_marshal() && !marshal(n-3)) return BD_NO;
			if (!d.lock_ford) {
				w.combat.wind_max = read(200);
				w.combat.wind_share = read(1);
			}
		}
		if (d.company_evacuation()) {
			auto &evac = d.evacuation;
			evac.crossing = read(100000,1);
			evac.required = count(16,1);
			d.visibility = read(1,0.01);
			if (evac.crossing <= map.rear+map.half+100 || evac.crossing >= map.x-map.half-165 ||
					(d.snowbound ? d.visibility != 1.0 : d.visibility >= 1) || q.gate < 1 || q.gate+1 >= int64_t(map.front.size())) return BD_NO;
		}
		if (count(2) != 2 || count(2) != 2) return BD_NO;
		auto &drill = d.drill;
		drill.gap = read(1000,1);
		drill.reach = read(1000,1);
		drill.support = count();
		drill.pull = read(1,0.001);
		const auto rallies = count(100,1);
		auto &v = d.veteran;
		v.sappers = count(8);
		v.traps_per_sapper = count(100,1);
		v.reserve_percent = count(100,1);
		v.reserve_delay = count(10000,1);
		d.dressing_period = count(10000,1);
		if (d.horde) {
			if (n != ((d.ashwatch || d.burnt || (d.ram_objective && !d.bank)) ? 25 : 24) || f.line != 18 || f.special != 21 || f.flank != 22) return BD_NO;
			if (!(w.definitions[size_t(d.troops[21].type)].tags & BattleEvents::SABOTEUR) ||
					!(w.definitions[size_t(d.troops[22].type)].tags & BattleEvents::BURROWER)) return BD_NO;
			d.wight = count(n-1);
			d.wight_cost = count(10000,1);
			if (!ok || d.wight != 20 || d.troops[20].type < 0) return BD_NO;
			f.cost[20] = d.wight_cost;
			auto &leader = d.company.slots[0];
			leader = drill;
			leader.kind = count(n-1);
			leader.cost = count(10000,1);
			leader.cry_shock = count(100,1);
			leader.cry_ticks = count(10000,1);
			const auto charge = read(10);
			if (!ok || leader.kind != 23 || d.troops[23].type < 0) return BD_NO;
			auto &unit = w.definitions[size_t(d.troops[23].type)];
			if (!(unit.tags & BattleEvents::INFANTRY) || unit.tags & (BattleEvents::CAVALRY|BattleEvents::RANGED)) return BD_NO;
			unit.tags |= BattleEvents::DRILL|BattleEvents::FEAR;
			unit.charge_bonus = charge;
			if (d.ashwatch || d.burnt || (d.ram_objective && !d.bank)) {
				auto &guard = d.company.slots[1];
				guard = drill;
				guard.kind = count(n-1);
				guard.cost = count(10000,1);
				guard.bulwark_rallies = rallies;
				if (!ok || guard.kind != 24 || d.troops[24].type < 0) return BD_NO;
				auto &shield_unit = w.definitions[size_t(d.troops[24].type)];
				if (!(shield_unit.tags & BattleEvents::INFANTRY) ||
						(shield_unit.tags & (BattleEvents::CAVALRY|BattleEvents::RANGED))) return BD_NO;
				shield_unit.tags |= BattleEvents::DRILL;
				if (d.burnt) leader = guard;
				else if (d.ram_objective) std::swap(leader,guard);
			} else {
				for (int k = 1; k < d.company.count; ++k) d.company.slots[size_t(k)] = leader;
			}
			front_abilities.tunnel_ticks = count(10000,1);
			d.frenzy_percent = count(100,1);
			d.frenzy_speed = read(10,1);
		} else if (d.hollow) {
			// This doctrine reuses the flank troop in the formed DREAD reserve.
			// Roster indices are stable and distinct from the resurrection template.
			if (n != ((d.fen && !d.sunken) || d.crown ? 24 : 23) || f.line != 19 || f.flank != 20 || f.special != 21 ||
					roster.size() < 2 || roster[roster.size()-2].team != 1 ||
					w.definitions[roster.size()-2].tags != (BattleEvents::INFANTRY|BattleEvents::UNDEAD)) return BD_NO;
			const auto mage = BattleEvents::MAGE|BattleEvents::UNDEAD;
			if ((w.definitions[size_t(d.troops[size_t(f.special)].type)].tags & mage) != mage) return BD_NO;
			d.wight = f.flank;
			d.wight_cost = f.cost[size_t(f.flank)];
			if (d.fen || d.crown) {
				const auto kind = count(n-1), cost = count(10000,1);
				if (!ok || kind != 22 || d.troops[size_t(kind)].type < 0) return BD_NO;
				auto &guard = w.definitions[size_t(d.troops[size_t(kind)].type)];
				if (!(guard.tags & BattleEvents::INFANTRY) || guard.tags & (BattleEvents::CAVALRY|BattleEvents::RANGED)) return BD_NO;
				guard.tags |= BattleEvents::DRILL;
				auto &first = d.company.slots[0];
				first = drill;
				first.kind = kind;
				first.cost = cost;
				if (d.crown || d.sunken || d.rain_company()) first.bulwark_rallies = rallies;
			}
			if (d.reed) {
				// The first three positions use the same drill template, but
				// retain distinct payments, escort IDs and survival state.
				auto &slots = d.company.slots;
				slots[1] = slots[2] = slots[0];
				auto &shield_officer = slots[3];
				shield_officer = drill;
				shield_officer.kind = count(n-1);
				shield_officer.cost = count(10000,1);
				shield_officer.bulwark_rallies = rallies;
				if (!ok || shield_officer.kind != n-1 || d.troops.back().type < 0) return BD_NO;
				auto &unit = w.definitions[size_t(d.troops.back().type)];
				if (!(unit.tags & BattleEvents::INFANTRY) || unit.tags & (BattleEvents::CAVALRY|BattleEvents::RANGED)) return BD_NO;
				unit.tags |= BattleEvents::DRILL;
			} else if (d.sunken) {
				// Copy the template, not the identity assigned later on purchase.
				d.company.slots[1] = d.company.slots[0];
			} else {
				auto &captain = d.company.slots[1];
				captain = drill;
				captain.kind = count(n-1);
				captain.cost = count(10000,1);
				captain.cry_shock = count(100,1);
				captain.cry_ticks = count(10000,1);
				const auto charge = read(10);
				if (!ok || captain.kind != n-1 || d.troops[size_t(captain.kind)].type < 0) return BD_NO;
				auto &unit = w.definitions[size_t(d.troops[size_t(captain.kind)].type)];
				if (!(unit.tags & BattleEvents::INFANTRY) || unit.tags & (BattleEvents::CAVALRY|BattleEvents::RANGED)) return BD_NO;
				unit.tags |= BattleEvents::DRILL|BattleEvents::FEAR;
				unit.charge_bonus = charge;
				if (d.crown) {
					// The wire templates are shield, war. The paid roll is
					// war-shield, then two independent war officers.
					auto &slots = d.company.slots;
					std::swap(slots[0],slots[1]);
					slots[2] = slots[3] = slots[0];
				} else if (!d.fen) d.company.slots[0] = captain;
			}
			auto &rise = front_abilities;
			rise.reach = read(10000,1);
			rise.cooldown = count(10000,1);
			rise.limit = count(100,1);
			rise.baseline = count(1000);
			if (!ok || w.actors.size()+size_t(rise.limit) > MAX_ACTORS) return BD_NO;
			rise.summoning = true;
		} else {
			d.wight = count(n-3,P::ARCHER+1);
			d.wight_cost = count(10000,1);
			if (!ok || n < 12 || d.troops[size_t(d.wight)].type < 0 || f.cost[size_t(d.wight)] ||
					(d.sworn_marshal() && d.wight == d.marshal.kind)) return BD_NO;
			f.cost[size_t(d.wight)] = d.wight_cost;
			for (int kind=0; kind<=2; kind+=2) {
				const auto slot = count(n-1);
				const auto price = count(10000,1);
				if (!ok || slot != n-2+kind/2 || d.troops[size_t(slot)].type < 0) return BD_NO;
				auto &unit = w.definitions[size_t(d.troops[size_t(slot)].type)];
				if (!(unit.tags & BattleEvents::INFANTRY) || unit.tags & (BattleEvents::CAVALRY|BattleEvents::RANGED)) return BD_NO;
				unit.tags |= BattleEvents::DRILL;
				for (int i=0; i<d.company.count; ++i) if (d.company.picks[size_t(i)] == kind) {
					auto &officer = d.company.slots[size_t(i)];
					officer = drill;
					officer.kind = slot;
					officer.cost = price;
					if (kind) officer.bulwark_rallies = rallies;
				}
			}
		}
		for (int64_t i=0;i<d.wave_count;++i) v.flank_seed[size_t(i)] = count(4294967295LL);
		q.cost[P::BOMBARD] = count(100000,1);
		q.hp[P::BOMBARD] = count(100000,1);
		if (!ok || at+17 != p.size()) return BD_NO;
		auto &m = d.machines[P::BOMBARD];
		if (!decode_machine(m,p.ptr()+at) || m.action != (d.hollow ? M::ACCESS_WORK : d.horde ? M::RAM : M::BALL) || p[at+4] != double(q.hp[P::BOMBARD])) return BD_NO;
		at += 17;
	} else if (d.evacuation.beasts) {
		if (war || shield || n != (d.company.enabled ? 26 : 25) || d.wave_count != 3) return BD_NO;
		auto &evac = d.evacuation;
		if (d.sortie.enabled) {
			if (!field_camp()) return BD_NO;
			w.combat.rain_misfire = read(1);
		} else {
			evac.crossing = read(100000,1);
			evac.required = count(16,1);
			if (evac.crossing <= map.rear+map.half+100 || evac.crossing >= map.x-map.half-165) return BD_NO;
		}
		d.visibility = read(1,0.01);
		evac.terror = count(10000,1);
		if (q.gate < 1 || q.gate+1 >= int64_t(map.front.size())) return BD_NO;
		d.dressing_period = count(10000,1);
		d.veteran.sappers = count(8);
		d.veteran.traps_per_sapper = count(100,1);
		auto &front = d.sortie;
		int64_t index = 21;
		for (auto *kind : {&front.line,&front.special,&front.flank,&front.screen}) {
			*kind = count(n-1);
			if (!ok || *kind != index++ || d.troops[size_t(*kind)].type < 0) return BD_NO;
			const auto tags = w.definitions[size_t(d.troops[size_t(*kind)].type)].tags;
			const bool air = kind == &front.special || kind == &front.flank;
			if (!(tags & (air ? BattleEvents::FLYER : BattleEvents::ARMORED)) ||
					!(tags & (kind == &front.flank ? BattleEvents::FAST : BattleEvents::FEAR))) return BD_NO;
			front.cost[size_t(*kind)] = count(10000,1);
		}
		if (d.company.enabled) {
			if (count(2)!=2 || count(2)!=2) return BD_NO;
			auto &captain = d.company.slots[0];
			captain.reach = read(1000,1);
			captain.support = count();
			captain.cry_shock = count(100,1);
			captain.cry_ticks = count(10000,1);
			const auto charge = read(10,0);
			captain.cost = count(100000,1);
			captain.kind = count(n-1);
			d.wight = count(n-6,P::ARCHER+1);
			d.wight_cost = count(10000,1);
			w.combat.wind_max = read(200);
			w.combat.wind_share = read(1);
			d.veteran.reserve_percent = count(100,1);
			d.veteran.reserve_delay = count(10000,1);
			if (!ok || captain.kind != n-1 || d.troops[size_t(captain.kind)].type < 0 ||
					d.troops[size_t(d.wight)].type < 0 || front.cost[size_t(d.wight)]) return BD_NO;
			const auto mask = BattleEvents::UNDEAD | BattleEvents::FEAR;
			if ((w.definitions[size_t(d.troops[size_t(d.wight)].type)].tags & mask) != mask) return BD_NO;
			front.cost[size_t(d.wight)] = d.wight_cost;
			auto &unit = w.definitions[size_t(d.troops[size_t(captain.kind)].type)];
			if (!(unit.tags & BattleEvents::INFANTRY) || unit.tags & (BattleEvents::CAVALRY|BattleEvents::RANGED)) return BD_NO;
			unit.tags |= BattleEvents::DRILL|BattleEvents::FEAR;
			unit.charge_bonus = charge;
			for (int j=1;j<d.company.count;++j) d.company.slots[size_t(j)] = captain;
		}
		for (int64_t i=0;i<d.wave_count;++i) d.veteran.flank_seed[size_t(i)] = count(4294967295LL);
	} else if (d.baron_boss) {
		auto &front = d.sortie;
		for (auto *kind : {&front.line,&front.special,&front.flank,&front.screen}) {
			*kind = count(n-2);
			if (!ok || d.troops[size_t(*kind)].type < 0 || front.cost[size_t(*kind)]) return BD_NO;
			front.cost[size_t(*kind)] = count(10000,1);
		}
		if (front.line != P::SWORD || front.special != P::CROSSBOW || front.flank != 21 || front.screen != 22 ||
				front.cost[P::SWORD] != q.troops[P::SWORD] || front.cost[P::CROSSBOW] != q.troops[P::CROSSBOW] ||
				!marshal(d.single_officer_templates ? n-4 : n-1)) return BD_NO;
		w.combat.rain_misfire = read(1);
		d.dressing_period = count(10000,1);
		d.veteran.sappers = count(8);
		d.veteran.traps_per_sapper = count(100,1);
		for (int64_t i=0;i<d.wave_count;++i) d.veteran.flank_seed[size_t(i)] = count(4294967295LL);
		if (d.single_officer_templates && !import_single_officer(story_officer,n-3)) return BD_NO;
		if (d.ordered_faction_ruses) {
			d.veteran.reserve_percent = q.reserve_percent;
			d.veteran.reserve_delay = q.reserve_ticks;
			if (q.reserve_ticks >= q.interval*100/q.speed) return BD_NO;
		}
		morale.barons = true;
	} else if (d.evacuation.enabled) {
		if (!war || n < P::ARCHER+5 || d.troops[size_t(n-1)].type < 0) return BD_NO;
		auto &evac = d.evacuation;
		evac.crossing = read(100000,1);
		evac.required = count(16,1);
		if (evac.crossing <= map.rear+map.half+100 || evac.crossing >= map.x-map.half-165 ||
				q.gate < 1 || q.gate+1 >= int64_t(map.front.size())) return BD_NO;
		auto &captain = d.drill;
		captain.kind = n-1;
		captain.cost = count(100000,1);
		captain.gap = read(1000,1);
		captain.reach = read(1000,1);
		captain.support = count();
		captain.cry_shock = count(100,1);
		captain.cry_ticks = count(10000,1);
		auto &unit = w.definitions[size_t(d.troops[size_t(captain.kind)].type)];
		if (!(unit.tags & BattleEvents::INFANTRY) || unit.tags & (BattleEvents::CAVALRY|BattleEvents::RANGED)) return BD_NO;
		unit.charge_bonus = read(10,0);
		unit.tags |= BattleEvents::DRILL|BattleEvents::FEAR;
		w.combat.wind_max = read(200);
		w.combat.wind_share = read(1);
		d.dressing_period = count(10000,1);
		d.veteran.sappers = count(8);
		d.veteran.traps_per_sapper = count(100,1);
		auto &front = d.sortie;
		for (auto *kind : {&front.line,&front.special,&front.flank,&front.screen}) {
			*kind = count(n-2);
			if (!ok || d.troops[size_t(*kind)].type < 0 || front.cost[size_t(*kind)]) return BD_NO;
			front.cost[size_t(*kind)] = count(10000,1);
		}
		if (front.line != P::SWORD || front.special != P::CROSSBOW ||
				front.cost[P::SWORD] != q.troops[P::SWORD] || front.cost[P::CROSSBOW] != q.troops[P::CROSSBOW]) return BD_NO;
		for (int64_t i=0;i<d.wave_count;++i) d.veteran.flank_seed[size_t(i)] = count(4294967295LL);
		for (const auto &t : d.troops) if (t.type >= 0 &&
				(w.definitions[size_t(t.type)].tags & BattleEvents::BURROWER)) return BD_NO;
		morale.barons = true;
	} else if (d.marshal.enabled) {
		auto &front = d.sortie;
		for (auto *kind : {&front.line,&front.special,&front.flank}) {
			*kind = count(n-1,P::ARCHER+1);
			if (!ok || d.troops[size_t(*kind)].type < 0 || front.cost[size_t(*kind)]) return BD_NO;
			front.cost[size_t(*kind)] = count(10000,1);
		}
		if (!marshal(n-1)) return BD_NO;
		w.combat.rain_misfire = read(1);
		d.dressing_period = count(10000,1);
		d.veteran.sappers = count(10);
		d.veteran.traps_per_sapper = count(100,1);
		q.cost[P::BOMBARD] = count(100000,1);
		q.hp[P::BOMBARD] = count(100000,1);
		for (size_t j=0;j<size_t(d.wave_count);++j) d.veteran.flank_seed[j] = count(4294967295LL);
		if (!ok || at+17 != p.size()) return BD_NO;
		auto &m = d.machines[P::BOMBARD];
		if (!decode_machine(m,p.ptr()+at) || m.action != M::BALL || p[at+4] != double(q.hp[P::BOMBARD])) return BD_NO;
		at += 17;
	} else if (d.sortie.enabled) {
		const bool coast = water.coastal_river();
		if (coast != water.active() || p.size()-at != (coast ? 16 : 12) ||
				!map.front[size_t(q.gate)].open) return BD_NO;
		auto &front = d.sortie;
		front.winter = !coast;
		for (auto *kind : {&front.line,&front.special,&front.flank}) {
			*kind = count(n-1,P::ARCHER+1);
			if (!ok || d.troops[size_t(*kind)].type < 0 || front.cost[size_t(*kind)]) return BD_NO;
			front.cost[size_t(*kind)] = count(10000,1);
		}
		if (!field_camp()) return BD_NO;
		if (coast) {
			d.veteran.reserve_percent = count(80,1);
			d.veteran.reserve_delay = count(10000,1);
			w.combat.wind_max = read(200);
			w.combat.wind_share = read(1);
			if (!ok || d.veteran.reserve_delay >= q.interval*100/q.speed) return BD_NO;
		}
	} else if (at < p.size()) {
		constexpr int64_t BARN = 5, OFFICER_SEED = 3, OFFICER_ROLES = 17;
		const int64_t tail = p.size()-at;
		const bool typed = tail == BARN+OFFICER_SEED+OFFICER_ROLES;
		if ((tail != BARN && !typed) || d.raid ||
				(d.reserve_task && (typed || d.day != 1 || d.difficulty || (d.oaths & ~3))) ||
				d.troops[P::RONDASH].type < 0) return BD_NO;
		auto &barn = d.barn;
		barn.gold = count(10000,1);
		const auto x = read(100000,-100000), y = read(100000,-100000);
		barn.point = vec(x,y);
		barn.reach = read(1000,1);
		const auto text = count(4294967295LL);
		if (!ok || !map.bounds.has_point(barn.point) || barn.point.x <= map.x+map.half+200) return BD_NO;
		if (d.reserve_task && text == 0) {
			// The reserve has no additional officer stream. Zero marks its quiet
			// purse; with a bandit line it uses the existing armed-visit path.
			barn.armed = false;
		} else if (at < p.size()) {
			// Unarmed barn: use the independent officer stream, not combat RNG.
			barn.armed = false;
			if (typed != d.typed_barn_officer()) return BD_NO;
			uint64_t dice = uint64_t(count(4294967295LL));
			dice |= uint64_t(count(4294967295LL))<<32;
			const auto chance = count(100);
			auto draw = [&](uint32_t cap) {
				for (;;) {
					const auto sample = BattleEvents::draw(dice,(1442695040888963407ULL << 1) | 1);
					if (sample >= (0u-cap)%cap) return int(sample%cap);
				}
			};
			const int pick = draw(100) < chance ? draw(3) : -1;
			if (!import_single_officer(pick)) return BD_NO;
		} else if (talk.active()) {
			barn.line = int64_t(talk.words.size());
			talk.words.push_back(text);
		}
	}
	if (!ok || at != p.size()) return BD_NO;
	if (d.ordered_faction_ruses && !P::ordered_ruses_supported(d)) return BD_NO;
	// Match the installed campaign incident before planning the first wave.
	// A previously demolished gate is already passable and has no latches to move.
	if (incident.broken && w.sections[size_t(gate)].hp > 0) {
		operate_gate(gate,true,true);
		operate_gate(gate,false,true);
	}
	if (d.answer.extra) {
		// The counter pavise joins as one more kind only now: the mode checks
		// above read the roster's own last kinds (d.troops.back(), n-1).
		if (d.troops.size() >= d.sortie.cost.size()) return BD_NO;
		d.answer.pavise = int64_t(d.troops.size());
		d.troops.push_back(d.answer.counter);
		w.definitions[size_t(d.answer.counter.type)].lucky = d.answer.counter_lucky;
	}
	const bool inspect = (d.reserve_task || d.raid) && !d.hard_story;
	// Ordinary defenses must not advertise an active owner if the first
	// real wave is outside the supported doctrine. Legacy inspectors differ.
	if (!d.wave.make(d,w,map)) {
		if (!d.town || d.hard_story || d.ordered_faction_ruses) return inspect;
		d.wave = {};
		d.wave.plain = true;
		if (!d.wave.make(d,w,map)) return inspect;
	}
	size_t population = w.actors.size();
	for (const auto &e : d.wave.entries) {
		if (e.engine) continue;
		const auto type = d.troops[size_t(e.kind)].type;
		if (type < 0) return inspect;
		population += size_t(roster[size_t(type)].size);
	}
	d.ready = population <= MAX_ACTORS;
	return d.ready || inspect;
}

bool NativeSiegeSession::Core::deploy_opening() {
	auto &d = defense;
	const auto &plan = d.wave;
	if (d.raid) d.extra = d.raid_extra;
	const auto spent = d.spent;
	d.budget = plan.budget;
	d.spent = plan.spent;
	d.west_spent = plan.western;
	++d.waves;
	trial_wave(spent);
	d.split = {};
	d.split.origin = plan.main;
	d.split.target = plan.split_lane;
	d.next = plan.next_wave;
	if (plan.reserve_at) d.veteran.last_release_at = plan.reserve_at;
	w.siege_rules.engine_rate += plan.rate;
	if (plan.breakers) {
		BattleEvents events(w);
		BattleStructures(events).field_rams(plan.breakers);
	}
	// One warning for each side column of the wave.
	if (d.sides.enabled) for (const auto side : {curtain::NORTH,curtain::SOUTH}) for (const auto &e : plan.entries) {
		if (curtain::lane_run(map,e.lane) != side) continue;
		BattleEvents events(w);
		BattleStructures(events).side_assault(e.lane);
		break;
	}
	// The plan is made before the tick's orders and arrivals. A reserve, an aid column or a
	// hired squad of the same tick takes the numbers the ladder crews and escorts were given.
	if (const auto late = int64_t(w.squads.size()) - plan.musters; late > 0)
		for (auto &e : d.wave.entries) if (e.crew > 0) e.crew += late;
	return deploy_groups(plan.entries,true);
}

// AssaultRuses._release evaluates the live wall using the loss sample
// from this wave. No formation, commander re-roll, or free aid notification.
bool NativeSiegeSession::Core::release_reserve() {
	auto &d = defense;
	auto &plan = d.wave;
	if (!plan.reserve_gold) return true;
	const bool early = w.tick < plan.reserve_at;
	if (early) {
		if (!tactics::rush_reserve(d.tactics_level, plan.reserve_at - w.tick,
				w.sections[size_t(plan.main)])) return true;
		plan.reserve_at = d.veteran.last_release_at = w.tick;
	}
	const auto lane = early ? plan.main : plan.weakest(d,w,map,true);
	const auto limit = d.spent+plan.reserve_gold;
	plan.reserve_gold = 0;
	if (lane < 0) return true;
	const auto edge = map.bounds.get_end().x-60.0;
	const auto shift = std::max(double(d.rules.approach),edge-map.x-900.0);
	const auto y = map.front[size_t(lane)].middle();
	const int64_t ordinary[] = {plan.reserve_front,d.dread_line() ? d.wight : int64_t(P::CROSSBOW),P::SWORD};
	const int64_t empire[] = {d.sortie.line,d.sortie.line,d.company.enabled ? d.wight : d.sortie.special};
	const auto *kinds = d.faction_wave() ? empire : ordinary;
	auto price = [&](int64_t kind) {
		if (d.faction_wave()) return d.sortie.cost[size_t(kind)];
		if (kind == d.pavise) return d.pavise_cost;
		if (kind == d.pike) return d.pike_cost;
		return kind == d.wight ? d.wight_cost : d.rules.troops[size_t(kind)];
	};
	std::vector<P::Entry> groups;
	// Legacy plans keep their three-slot reserve. Typed faction plans carry
	// the complete original ordered mix, prices and repetitions.
	const auto count = d.ordered_faction_ruses ? plan.reserve_mix.size() : size_t(3);
	if (!count) return BD_NO;
	for (int i=0; i<12; ++i) {
		int64_t pick = -1, charge = 0;
		for (size_t j=0; j<count; ++j) {
			const auto slot = (size_t(i)+j)%count;
			const auto kind = d.ordered_faction_ruses ? plan.reserve_mix[slot].first : kinds[slot];
			const auto cost = d.ordered_faction_ruses ? plan.reserve_mix[slot].second : price(kind);
			if (d.spent+cost <= limit) { pick = kind; charge = cost; break; }
		}
		if (pick < 0) break;
		d.spent += charge;
		const auto point = vec(map.x+map.half+300.0+80.0*(i/3),y+110.0*(i%3-1))
				.clamp(map.bounds.position,map.bounds.get_end());
		const auto entry = vec(std::min(edge,point.x+shift),point.y);
		groups.push_back({false,pick,lane,entry,point.x,0,-1});
	}
	return deploy_groups(groups,false,false);
}

bool NativeSiegeSession::Core::aid_groups() {
	auto &d = defense;
	// A sortie with a few squads has the written enemy only: no free bands join him.
	if (script.enabled && script.goal != Script::STAND) return true;
	for (size_t k=0;k<d.aid.size();++k) {
		const bool crown = k==1;
		const auto &aid = d.aid[k];
		if (w.tick % aid.period || (crown && !d.reserves)) continue;
		if (size_t(w.tick/aid.period) > aid.dice.size()) return BD_NO;
		auto dice = aid.dice[size_t(w.tick/aid.period-1)];
		if (BattleEvents::fraction(dice,(1442695040888963407ULL << 1) | 1) >= aid.chance) continue;
		const auto lane = d.wave.main;
		const auto front = map.x+map.half+(crown ? 760.0 : 260.0);
		const auto edge = map.bounds.get_end().x-60.0;
		const auto shift = std::max(double(d.rules.approach),edge-map.x-900.0);
		std::vector<P::Entry> groups;
		for (auto [kind,count] : aid.roster) {
			const auto type = d.troops[size_t(kind)].type;
			const bool ranged = w.definitions[size_t(type)].tags & BattleEvents::RANGED;
			for (int64_t i=0;i<count;++i) {
				const auto order = groups.size();
				const auto rally = front+(crown ? (ranged ? 80.0 : 0.0) : double(order/4)*80);
				const auto y = map.front[size_t(lane)].middle()+(crown ? (double(i)-double(count-1)*0.5)*100 :
						(double(order%4)-1.5)*110);
				const auto point = vec(std::min(edge,rally+shift),y).clamp(map.bounds.position,map.bounds.get_end());
				groups.push_back({false,kind,lane,point,rally,0,-1});
			}
		}
		if (groups.empty()) continue;
		if (!deploy_groups(groups,false)) return BD_NO;
		if (crown) --d.reserves;
	}
	return true;
}

bool NativeSiegeSession::Core::deploy_groups(const std::vector<DefensePlan::Entry> &entries, bool ordered, bool announce) {
	auto &d = defense;
	const auto &plan = d.wave;
	const auto start = w.squads.size();
	const auto &buildings = plan.buildings;
	const auto smith = std::find(buildings.begin(),buildings.end(),1) != buildings.end();
	const auto guild = std::find(buildings.begin(),buildings.end(),4) != buildings.end();
	for (size_t index=0;index<entries.size();++index) {
		const auto &e = entries[index];
		const bool tracked = ordered && index < plan.east && (plan.split_lane >= 0 || (d.ordered_ruses() && plan.reserve_at));
		if (e.engine) {
			auto &m = w.machines.emplace_back(d.machines[size_t(e.kind)]);
			m.key = {int64_t(w.machines.size()),w.generation};
			if (d.ram_objective && e.kind == P::BOMBARD) {
				if (d.boss_engine > 0 || m.action != M::RAM) return BD_NO;
				d.boss_engine = m.key.id;
			}
			m.target_section = e.lane;
			// AssaultRuses.launch starts after the camp has been built.
			// Its fixtures are part of t1, not members of the ordered wave.
			if (tracked && m.action != M::CAMP && m.action != M::BOLT && m.action != M::LOB && m.action != M::BALL)
				d.split.machines.push_back(w.machines.size()-1);
			m.position = e.point;
			m.hp = e.hp;
			d.engine_caps.push_back(e.hp);
			m.bearers = e.crew;
			m.march_x = e.rally;
			m.march_speed = m.action == M::CAMP ? 1.0 : d.march;
			continue;
		}
		const auto &type = d.troops[size_t(e.kind)];
		const auto &stats = roster[size_t(type.type)];
		const auto kind_tags = w.definitions[size_t(type.type)].tags;
		const auto wall = curtain::lane_run(map,e.lane);
		const auto heading = curtain::across(wall) ? -curtain::outward(map,wall) : godot::Vector2();
		// AttackPlan.formation_for: a courtyard front's counter shooters loosen in a line.
		const bool answer_loose = d.answer.enabled && e.formed && (plan.shape == 1 || plan.shape == 5) &&
				(kind_tags & BattleEvents::RANGED);
		const bool loose_files = e.formed && !d.faction_wave() && (plan.shape == 1 || plan.shape == 4 || plan.shape == 5) &&
				(kind_tags & BattleEvents::RANGED);
		const bool loose = loose_files || answer_loose || (!d.horde && !d.evacuation.beasts && d.faction_wave() && e.formed && (plan.shape == 1 || plan.shape == 5) && e.kind == d.sortie.special);
		int layout = loose ? 1 : 0;
		if (e.formed && plan.shape == 6 && (!d.faction_wave() || d.answer.enabled)) {
			// AttackPlan.formation_for: shields close into a turtle, shooters loosen.
			const auto tags = w.definitions[size_t(type.type)].tags;
			layout = (tags & BattleEvents::SHIELD) ? 2 : (tags & BattleEvents::RANGED) ? 1 : 0;
		}
		if (w.actors.size()+size_t(stats.size)>MAX_ACTORS) continue; // a full field
		if (!enlist(size_t(type.type),e.point,stats.size,heading,layout) ||
				!talk.enlist(w,size_t(type.type))) return BD_NO;
		auto &s = w.squads.back();
		if (tracked) d.split.soldiers.push_back(w.squads.size()-1);
		s.spirit.initial = stats.size;
		s.spirit.baseline = type.morale;
		if (e.kind == d.veteran.medic) s.spirit.role = BattleSpirit::MEDIC;
		if (d.marshal.enabled && d.marshal.kind == e.kind) {
			if (d.marshal.squad > 0) return BD_NO;
			d.marshal.squad = s.key.id;
		}
		if (d.raid && e.kind == d.saboteur) d.smoke_id = s.key.id; // covers itself near the wall
		else if (d.veteran.enabled && e.kind == d.saboteur) {
			// AssaultDirector._smoke_attack: by day they set out under smoke.
			w.combat.smoke = s.anchor + godot::Vector2(-35,0);
			w.combat.smoke_until = w.tick + 7*20;
		}
		if (w.definitions[size_t(type.type)].tags & BattleEvents::FLYER) orders.back().stance = 0;
		auto &march = orders.back().wave;
		march.lane = e.lane;
		march.arrived = w.tick;
		march.ordered = w.tick;
		march.rally = e.rally;
		march.pace = type.pace;
		// The same kind marches on its own in a written battle (battle_script.cpp).
		if (e.kind == P::CREW && index > 0 && entries[index-1].engine && entries[index-1].crew > 0) {
			if (w.machines.empty() || w.machines.back().bearers != s.key.id) return BD_NO;
			s.carried_engine = w.machines.back().key.id;
			march.pace = d.march;
			continue;
		}
		if (d.company.enabled && (w.definitions[size_t(type.type)].tags & BattleEvents::DRILL)) {
			auto &slots = d.company.slots;
			auto officer = std::find_if(slots.begin(), slots.end(), [&](const auto &a) {
				return a.kind == e.kind && a.captain < 0;
			});
			if (officer == slots.end() || e.crew < 1 || e.crew+1 != s.key.id) return BD_NO;
			officer->captain = s.key.id;
			officer->escort = e.crew;
			if (!officer->bulwark_rallies && !officer->cry_ticks) d.drill = *officer;
		} else if (d.drill.kind == e.kind || d.war.kind == e.kind) {
			auto &officer = d.drill.kind == e.kind ? d.drill : d.war;
			if (officer.captain >= 0 || e.crew < 1 || e.crew+1 != s.key.id) return BD_NO;
			officer.captain = s.key.id;
			officer.escort = e.crew;
		}
		// A column remembers the lateral/depth offset of formed
		// troops only, not the separately hired captain and escort.
		if (e.formed && (!plan.shape || (w.definitions[size_t(type.type)].tags & BattleEvents::FLYER))) {
			march.marker = vec(std::max(0.0,e.rally-map.x-map.half-140.0),e.point.y-map.front[size_t(e.lane)].middle());
		} else if (e.formed) {
			march.formed = true;
			march.marker = vec(map.x+340.0+(e.rally-map.x-map.half-140.0),e.point.y);
			if (water.active() && !(w.definitions[size_t(type.type)].tags & BattleEvents::FLYER))
				march.marker = water.dry(march.marker, stats.radius);
			// AttackPlan.mark_march divides by the squad's formation speed: a
			// turtle keeps the common formation pace until it is released.
			march.pace = d.formation*d.side/(stats.speed*stats.pace*layouts[size_t(layout)].speed);
		}
		auto &drill = s.drill;
		drill.damage_percent += d.vigor_damage;
		drill.guard_percent += d.vigor_guard;
		drill.damage_percent -= d.lie_damage;
		drill.guard_percent -= d.lie_guard;
		drill.aim_percent -= d.lie_aim;
		s.veteran_resolve -= d.lie_morale;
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
	if (announce && w.squads.size()>start && (!ordered || d.waves>1))
		talk.note(ordered ? w.squads.size()-1 : start,NativeTalk::REINFORCE);
	return true;
}

bool NativeDefense::Split::triggered(const BattleState &w,double x,bool at_deadline) {
	if (target < 0) return BD_NO;
	bool marching = false;
	for (auto i : soldiers) {
		const auto &s = w.squads[i];
		if (s.routed || s.members.empty()) continue;
		// Flying detachments may turn with a column, never set its pace.
		const auto &body = w.actors[size_t(s.members.front().id-1)];
		if (w.definitions[size_t(body.def_id)].tags & BattleEvents::FLYER) continue;
		marching = true;
		if (at_deadline || s.anchor.x <= x) return true;
	}
	if (!marching) target = -1; // No head remains: finish without steering.
	return BD_NO;
}

void NativeSiegeSession::Core::move_column(size_t i, bool decide) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	auto &march = o.wave;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto &d = w.definitions[size_t(a.def_id)];
	const auto wall = curtain::lane_run(map,march.lane);
	const bool aside = curtain::across(wall), rear = aside || wall == curtain::WEST;
	const auto front = curtain::outward(map,wall);
	const bool far = aside ? curtain::depth(wall,s.anchor) > curtain::depth(wall,vec(march.rally,march.rally)) :
			rear ? s.anchor.x < march.rally : s.anchor.x > march.rally;
	if (!march.formed && !far) march.pace = 1;
	// SiegeOrders never parks a flyer at a wall or assigns an entrance.
	// Keep its campaign march speed but use the ordinary no-target rule,
	// including the nearest-enemy-behind turn for a western arrival.
	if (airborne(a)) {
		o.every_tick = false;
		if (decide) {
			const auto offset = (w.tick+s.key.id)%10;
			const bool lost = o.target != -1 && !first(o.target);
			if (lost || (think == 1 ? offset == 0 : w.tick-offset > s.thought_tick))
				o.target = target_squad(i,lost);
		}
		autonomous(i,decide);
		return;
	}
	const auto previous = s.thought_tick;
	const auto pass = s.thought_pass;
	if (decide) {
		s.think_now = false;
		s.thought_pass = s.thought_tick = w.tick;
		o.every_tick = true;
	}
	if (march.script_stage_until) {
		const bool engaged = std::any_of(s.members.begin(),s.members.end(),[&](const auto &key) {
			return w.actors[size_t(key.id-1)].engaged_ticks > 0;
		});
		if (w.tick < march.script_stage_until && !engaged && o.mode != 1 &&
				s.anchor.distance_squared_to(march.marker) > 16) {
			move_anchor(i,march.marker,3,1,false);
			return;
		}
		march.script_stage_until = 0;
		march.marker = {};
	}
	if (march.formed && (s.anchor.x <= march.marker.x+4 || o.mode == 1)) {
		march.formed = false;
		march.marker = {};
		march.pace = 1;
	}
	const auto *captain = decide ? defense.captain(s.key.id) : nullptr;
	if (captain && !captain->cry_ticks && s.wall_section < 0 && s.anchor.x >= map.x) {
		const auto &guard = w.squads[size_t(captain->escort-1)];
		if (!guard.members.empty() && !guard.routed && guard.wall_section < 0 &&
				std::none_of(guard.members.begin(),guard.members.end(),[&](const auto &key) {
					return w.actors[size_t(key.id-1)].engaged_ticks > 0;
				})) {
			const auto point = guard.anchor+vec(guard.anchor.x>=map.x ? captain->gap : -captain->gap,0);
			if (s.anchor.distance_to(point)>a.radius) {
				move_anchor(i,point,a.radius);
				return;
			}
		}
	}
	// AssaultDirector.coordinate runs only during SquadAI.think. An
	// intervening SquadCadence.act must replay its existing destination
	// even if a trap has just entered range. The marker takes priority.
	if (decide && !march.formed && s.wall_section < 0 && s.anchor.x >= map.x &&
			s.anchor.x < map.x+defense.wait+240 && (d.tags & BattleEvents::SAPPER)) {
		const BattleTrap *target = nullptr;
		double gap = 230*230;
		for (const auto &trap : w.traps) {
			if (trap.hp<=0 || trap.mode==BattleTrap::MINE || (trap.position.x<map.x && trap.position.x>map.rear)) continue;
			const auto cost = trap.position.distance_squared_to(s.anchor);
			if (cost>=gap) continue;
			target = &trap;
			gap = cost;
		}
		if (target) {
			move_anchor(i,target->position,8);
			return;
		}
	}
	// AssaultDirector._sabotage: any saboteur walks up to its section and
	// blasts it; once the section is down it goes in with the rest.
	if (decide && !march.formed && !rear && march.lane >= 0 &&
			s.wall_section < 0 && s.anchor.x >= map.x && (d.tags & BattleEvents::SABOTEUR)) {
		const auto &lane = w.sections[size_t(march.lane)];
		if (lane.hp > 0) {
			const auto goal = lane.center + vec(map.half+25,0);
			if (s.anchor.distance_to(goal)>30) {
				move_anchor(i,goal,20);
				return;
			}
			if ((w.tick+s.key.id)%80 == 0) wall_damage(lane.key,65);
		}
	}
	// AssaultDirector._infantry_screen: follow the nearest non-ranged
	// infantry of the same lane, not the closest wounded ally. Ties use
	// squad order. Selection is only on a decision, before arrival.
	if (decide && !march.formed && !rear && s.wall_section < 0 && s.anchor.x >= map.x &&
			s.spirit.role == BattleSpirit::MEDIC) {
		double nearest = std::numeric_limits<double>::infinity();
		size_t escort = w.squads.size();
		for (size_t j = 0; j < w.squads.size(); ++j) {
			const auto &ally = w.squads[j];
			if (ally.team != s.team || ally.routed || ally.members.empty() || orders[j].wave.lane != march.lane ||
					ally.spirit.role == BattleSpirit::MEDIC) continue;
			const auto type = w.actors[size_t(ally.members.front().id - 1)].def_id;
			const auto tags = w.definitions[size_t(type)].tags;
			if (!(tags & BattleEvents::INFANTRY) || (tags & BattleEvents::RANGED)) continue;
			const auto gap = s.anchor.distance_squared_to(ally.anchor);
			if (gap >= nearest) continue;
			nearest = gap;
			escort = j;
		}
		if (escort < w.squads.size() && w.squads[escort].anchor.x > map.x+65) {
			move_anchor(i,w.squads[escort].anchor+vec(70,0),24);
			return;
		}
	}
	if (!march.formed && s.carried_engine < 0) {
		// Opening falls through the current SiegeOrders decision. On later
		// decisions the tunneling squad skips the entry/keep tasks entirely.
		const bool through = o.tunnel_open;
		if (defense.horde && decide && !through && (d.tags & BattleEvents::BURROWER) && tunnel(i)) return;
		const bool mounted = s.wall_section >= 0;
		const bool outside = aside ? curtain::facing(map,s.anchor) != curtain::EAST || s.anchor.x >= map.x :
				rear ? s.anchor.x < map.rear : s.anchor.x >= map.x;
		const auto &lanes = curtain::row(map,wall);
		const bool breach = outside && std::any_of(lanes.begin(),lanes.end(),[&](const auto &part) {
			const auto band = part.band(map.opening);
			return part.open && band.y-band.x > 2*a.radius;
		});
		const bool turning = aside && outside && curtain::facing(map,s.anchor) != wall;
		const bool entry = !through && !turning && outside && entrance(i,hold_point(s.anchor));
		if ((mounted || entry) && decide && step_access(i)) return;
		if (!through && !outside && !mounted && decide && storm_keep(i)) return;
		// A destroyed ladder changes the waypoint immediately. The next
		// full decision, not this continuation, reassigns the escort.
		// SiegeOrders._await_entry never holds eastern shooters. A
		// manned rampart can be visible before the first breach.
		bool sortie = false;
		if (decide && (!rear || aside) && !mounted && !entry && outside && !breach && !(d.tags & BattleEvents::RANGED)) {
			for (auto other : anchors.query(s.anchor,220,0)) {
				const auto &foe = w.squads[other];
				if (!foe.team && foe.wall_section < 0 && !foe.routed && !foe.members.empty() &&
						(aside ? curtain::facing(map,foe.anchor) == wall : foe.anchor.x >= map.x) && s.anchor.distance_squared_to(foe.anchor)<220*220) {
					sortie = true;
					break;
				}
			}
		}
		if (through || mounted || (breach && !turning) || entry || sortie || !outside || s.key.id == defense.marshal.squad || (!rear && (d.tags & BattleEvents::RANGED)) ||
				(!decide && !o.every_tick)) {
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
				// WallGarrison.mount finishes the entry order during this
				// decision. The first fight must not consume its next wake.
				if (s.wall_section >= 0 && s.wall_since == w.tick) s.think_now = true;
				return;
			}
			// Inside the ring, SiegeThreats can cede control to a pending
			// well order. Preserve its destination and travel cadence; the
			// no-order straight advance below would overwrite that point.
			if (defense.well.enabled && o.seeking) {
				s.thought_pass = pass;
				this->march(i,decide);
				return;
			}
			o.mode = 0;
			s.think_now = s.wall_section >= 0 && s.wall_since == w.tick;
			// Even on the walk it remembers its way (SimSquad.intent_point): a wall that
			// falls under it before the next decision sends it on from there.
			if (decide && s.wall_section >= 0) o.destination = rear || s.anchor.x >= map.x ? keep : s.anchor-vec(1000,0);
			if (s.wall_section < 0) {
				// SquadAI._no_target after dismount: already inside on the
				// eastern lane, carry a straight advance until the next decision.
				if (decide) {
					o.destination = rear || s.anchor.x > map.x ? keep : s.anchor-vec(1000,0);
					// Risen have no lane. They can arrive behind the last
					// defenders; preserve the dismount wake and travel cadence.
					if (o.risen || o.tunnel_open) o.destination = turn_back(s,o.destination);
				}
				move_anchor(i,o.destination,0);
			}
			return;
		}
	}
	if (march.formed) {
		move_anchor(i,march.marker,3);
	} else if (s.carried_engine > 0) {
		const auto &m = w.machines[size_t(s.carried_engine-1)];
		const auto &lane = w.sections[size_t(m.target_section)];
		// LadderCrew.walk negates the wall's outward vector, including its
		// signed zero. A stopped crew can retain that exact facing in a save.
		s.facing = -curtain::outward(map, curtain::run(map,size_t(m.target_section)));
		// LadderCrew.lifted: a crew fighting behind does not send its ladder on alone.
		const auto near = std::count_if(s.members.begin(),s.members.end(),[&](const auto &key) {
			return w.actors[size_t(key.id-1)].position.distance_to(s.anchor) <= 60;
		});
		if (near*2 < int64_t(s.members.size())) return;
		const auto landing = lane.center-s.facing*real_t(map.half+m.reach);
		const auto way = aside ? flank_way(s.anchor,wall,landing) : landing;
		if (aside) march.pace = way == landing ? 1.0 : NativeDefense::FLANK_PACE;
		move_anchor(i,way,4);
	} else if (aside) {
		auto point = w.sections[size_t(march.lane)].center + front*real_t(map.half+a.radius+3);
		const auto way = flank_way(s.anchor,wall,point);
		march.pace = way == point ? 1.0 : NativeDefense::FLANK_PACE;
		if (way != point) {
			o.mode = 0;
			move_anchor(i,way,12);
			return;
		}
		if (d.tags & BattleEvents::RANGED) point += front*real_t(d.reach*0.60);
		else if (d.tags & BattleEvents::CAVALRY) point += front*real_t(160);
		else if (awaits_ram(i)) point = w.sections[size_t(march.lane)].center + front*real_t(defense.wait);
		point = formation::line_up(*this,i,point,front.y,true,true);
		if (dist(s.anchor,point) <= 5) {
			o.mode = 2;
			s.facing = -front;
		} else move_anchor(i,point,2.5);
	} else if (rear) {
		auto point = w.sections[size_t(march.lane)].center-vec(map.half+a.radius+3,0);
		if (std::abs(point.y-s.anchor.y) < defense.rules.lane_span) point.y = s.anchor.y;
		if (d.tags & BattleEvents::RANGED) point.x -= real_t(d.reach*0.60);
		else if (d.tags & BattleEvents::CAVALRY) point.x -= 160;
		point = formation::line_up(*this,i,point,-1,true);
		if (dist(s.anchor,point) <= 5) {
			o.mode = 2;
			s.facing = vec(1,0);
		} else move_anchor(i,point,2.5);
	} else {
		if ((d.tags & (BattleEvents::CAVALRY|BattleEvents::FLYER)) == BattleEvents::CAVALRY) {
			// CavalryDecoy.ride runs before choosing any engine to escort.
			const auto lane = std::min(size_t(march.lane),map.front.size()-1);
			const bool odd = (w.tick/defense.decoy_ticks+s.key.id)%2 != 0;
			const auto y = map.front[lane].middle() + (odd ? -defense.decoy_sweep : defense.decoy_sweep);
			const auto bait = vec(map.x+defense.decoy_distance,y).clamp(map.bounds.position,map.bounds.get_end());
			o.mode = 0;
			move_anchor(i,bait,12);
			return;
		}
		const auto offset = s.anchor.x > map.x+340 ? march.marker : godot::Vector2();
		double best = siege_shadow::inf;
		bool pressing = false;
		auto goal = vec(map.x+defense.wait,s.anchor.y);
		for (const auto &m : w.machines) {
			if ((m.action != M::RAM && m.action != M::ACCESS_WORK) || m.phase >= M::SPENT ||
					w.sections[size_t(m.target_section)].hp <= 0) continue;
			if (curtain::run(map,size_t(m.target_section)) != curtain::EAST) continue;
			// SiegeOrders._stalled runs *before* machinery moves. A late
			// wave starts with moved_at = 0: its escorts must not switch
			// to a new ladder until it has actually made progress.
			constexpr int64_t stall_ticks = 6 * 20;
			if (m.phase == M::APPROACH && (w.tick - m.moved_at > stall_ticks ||
					(m.bearers >= 0 && (!m.bearers || size_t(m.bearers) > w.squads.size() ||
					w.squads[size_t(m.bearers-1)].routed ||
					// world.get_squad: a crew whose last bearer fell is already gone.
					w.squads[size_t(m.bearers-1)].members.empty())))) continue;
			double gap = std::abs(double(m.position.y)-s.anchor.y);
			if (m.target_section == march.lane) gap = std::max(0.0,gap-defense.spacing*0.5);
			if (gap >= best) continue;
			best = gap;
			pressing = m.phase == M::WORK && m.action == M::RAM;
			if (pressing) {
				goal = w.sections[size_t(m.target_section)].center+vec(map.half+a.radius+8,0);
				continue;
			}
			if (m.action == M::ACCESS_WORK) {
				const auto &shape = roster[size_t(a.def_id)];
				const auto ranks = (s.members.size()-1)/o.files;
				goal = m.position + vec(30+a.radius+double(ranks)*shape.spacing,0) + offset;
				const auto landing = w.sections[size_t(m.target_section)].center + vec(map.half+a.radius+4,0);
				if (goal.x-landing.x < 120) goal = landing;
				continue;
			}
			double edge = map.x+defense.wait+offset.x;
			for (const auto &t : w.towers) {
				if (t.damage <= 0 || t.hp <= 0 || t.masked || (!t.on_field && w.sections[size_t(t.section)].captured)) continue;
				const auto rise = std::abs(double(t.position.y)-m.position.y);
				const auto range = t.reach + 30;
				if (rise >= range) continue;
				const auto half = std::sqrt(range*range-rise*rise);
				if (!t.sector) {
					edge = std::max(edge,t.position.x+half);
					continue;
				}
				// EngineRoute._reach_end: a sector is probed inward in 16 px steps.
				for (auto x=t.position.x+half;x>=t.position.x-half;x-=16) {
					const auto point = vec(x,m.position.y);
					if (t.on_field && (turrets.court.has_point(point) ||
							siege_shadow::Map::entry(turrets.court,t.position,point)>=0)) continue;
					const auto delta = point-t.position;
					if (delta.length_squared()>=1 && delta.normalized().dot(t.facing)<t.arc_cos) continue;
					edge = std::max(edge,x+15);
					break;
				}
			}
			goal = vec(std::min({edge,map.x+1000,m.position.x-30.0-a.radius}),m.position.y+offset.y);
		}
		if (best == siege_shadow::inf) {
			pressing = true;
			const auto lane = foot_lane(i);
			const auto &section = w.sections[lane];
			goal = vec(map.x+map.half+a.radius+2,section.center.y);
			if (o.detour_lane != int64_t(lane)) {
				// A short masonry seam is not a manoeuvre target: keep the
				// frontage unless an observed threat selected another lane.
				const auto band = map.west ? godot::Vector2(map.band.position.y,map.band.get_end().y) : section.band;
				goal.y = real_t(siege_shadow::clip(s.anchor.y,band.x+a.radius,band.y-a.radius));
			}
		}
		goal = formation::line_up(*this,i,goal,1,pressing);
		if (dist(s.anchor,goal) <= 5) {
			o.mode = 2;
			s.facing = vec(-1,0);
		} else move_anchor(i,goal,2.5);
	}
}

// SiegeThreats.recover_foot_lane: a stationary squad with nobody striking and
// no engine to follow may switch to a neighbouring section whose approach saw
// fewer of its own losses and hits. Checks are staggered by squad id.
size_t NativeSiegeSession::Core::foot_lane(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const size_t here = size_t(&map.at(s.anchor.y) - map.front.data());
	auto open = [&](size_t k) { return w.sections[k].hp == 0 || w.sections[k].open_gate; };
	const auto kept = o.detour_lane;
	if (kept >= 0 && w.tick < o.detour_until && !open(size_t(kept)) && !w.sections[size_t(kept)].captured)
		return size_t(kept);
	o.detour_lane = -1;
	if ((w.tick + s.key.id) % 20 != 0) return here;
	auto face = [&](size_t k) { return vec(map.x+map.half+a.radius+2,w.sections[k].center.y); };
	constexpr int64_t stall = 6 * 20;
	const bool taking_fire = danger.fire_along(s.anchor,face(here)) >= 7;
	for (const auto &key : s.members) {
		const auto &unit = w.actors[size_t(key.id-1)];
		if (unit.alive && (motion[size_t(key.id-1)].attacking || (!taking_fire && unit.still_ticks < stall)))
			return here;
	}
	auto cost = [&](size_t k) {
		const auto point = face(k);
		return double(s.anchor.distance_to(point)) + danger.observed_along(s.anchor,point) * 9.0;
	};
	size_t best = here;
	double best_cost = cost(here) + 3.0 * 9.0;
	for (int offset = -2; offset <= 2; ++offset) {
		const auto k = int64_t(here) + offset;
		if (!offset || k < 0 || k >= int64_t(map.front.size())) continue;
		if (w.sections[size_t(k)].captured || open(size_t(k))) continue;
		const auto price = cost(size_t(k));
		if (price < best_cost) {
			best = size_t(k);
			best_cost = price;
		}
	}
	if (best != here) {
		o.detour_lane = int64_t(best);
		o.detour_until = w.tick + stall;
	}
	return best;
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
	const auto outward = curtain::outward(map, curtain::run(map,size_t(m.target_section)));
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
// StoryOpening.update for an escort: every fourth tick a living defender squad on the
// ground (not on a wall, not civilian) within the radius escorts the convoy and a living
// attacker inside it blocks it. Escorted and unblocked, it walks its speed toward the
// goal, but a closed gate stops it at the threshold line before the wall.
void NativeSiegeSession::Core::convoy_step() {
	auto &c = convoy;
	if (c.complete) return;
	if (w.tick%4 == 0) {
		c.escorted = c.blocked = false;
		const auto radius_sq = c.radius*c.radius;
		for (const auto &s : w.squads) {
			if (s.team != 0 || s.routed || s.wall_section >= 0 || s.members.empty() ||
					s.anchor.distance_squared_to(c.point) > radius_sq) continue;
			const auto &lead = w.actors[size_t(s.members.front().id-1)];
			if (airborne(lead) || (w.definitions[size_t(lead.def_id)].tags & BattleEvents::CIVILIAN)) continue;
			for (const auto &m : s.members) if (w.actors[size_t(m.id-1)].alive) c.escorted = true;
		}
		for (auto i : bodies.query(c.point,c.radius+1)) {
			const auto &a = w.actors[i];
			if (a.team && a.alive && a.position.distance_squared_to(c.point) <= radius_sq) c.blocked = true;
		}
	}
	if (!c.escorted || c.blocked) return;
	const auto next = c.point.move_toward(c.goal, real_t(c.speed));
	const auto &convoy_gate = w.sections[c.gate];
	if (convoy_gate.hp > 0 && !convoy_gate.open_gate && c.point.x >= c.threshold && next.x <= c.threshold) return;
	c.point = next;
	c.complete = c.point == c.goal;
}

// Packet: [point x, y, goal x, y, radius, speed (pixels a tick), threshold x, gate section].
bool NativeSiegeSession::Core::configure_convoy(const F &data) {
	if (data.size() != 8) return BD_NO;
	for (int64_t j = 0; j < data.size(); ++j) if (!std::isfinite(data[j])) return BD_NO;
	const double *p = data.ptr();
	const godot::Rect2 field = map.bounds.grow(1000);
	auto &c = convoy;
	c.point = {real_t(p[0]),real_t(p[1])};
	c.goal = {real_t(p[2]),real_t(p[3])};
	c.radius = p[4];
	c.speed = p[5];
	c.threshold = p[6];
	if (!field.has_point(c.point) || !field.has_point(c.goal) || c.point == c.goal ||
			!(c.radius > 0 && c.radius <= 1000) || !(c.speed > 0 && c.speed <= 100) ||
			p[7] < 0 || p[7] != std::floor(p[7]) || size_t(p[7]) >= w.sections.size()) return BD_NO;
	c.gate = size_t(p[7]);
	c.enabled = true;
	return true;
}

// SiegeIncidents._visit_barn. The first living defender in spatial bucket
// order claims it. An ambush is not a paid wave: no treasury, camp, drill
// or attacker HP bonus applies, and it starts acting on the following tick.
bool NativeSiegeSession::Core::visit_barn() {
	auto &b = defense.barn;
	int64_t target = -1;
	godot::Vector2 toward;
	for (const auto index : bodies.query(b.point,b.reach)) {
		const auto &a = w.actors[index];
		if (a.team || !a.alive || a.position.distance_to(b.point) > b.reach) continue;
		target = a.squad_id;
		toward = (a.position-b.point).normalized();
		break;
	}
	if (target < 0) return true;
	b.taken = true;
	w.find.amount += std::min(b.gold,std::max<int64_t>(0,w.find.cap-w.find.amount));
	if (!b.armed || script.exact) return true;
	const auto spawn = (b.point-toward*90.0f+vec(60,0)).clamp(w.combat.field_min,w.combat.field_max);
	const auto &kind = defense.troops[P::RONDASH];
	const auto type = size_t(kind.type);
	const auto size = roster[type].size;
	const auto facing = toward == godot::Vector2() ? vec(-1,0) : toward;
	if (w.actors.size()+size_t(size)>MAX_ACTORS) return true; // a full field: the bandits stay away
	if (!enlist(type,spawn,size,facing) || !talk.enlist(w,type)) return BD_NO;
	auto &s = w.squads.back();
	s.spirit.initial = size;
	s.spirit.baseline = kind.morale;
	orders.back().target = target;
	orders.back().stance = 0;
	if (talk.active()) TalkTurn(talk,w,bodies).barn(w.squads.size()-1,b.line);
	return true;
}

void NativeSiegeSession::Core::incidents() {
	auto &d = defense;
	auto &q = d.incident;
	BattleEvents dice(w);
	const auto roll = [&](int64_t chance) { return chance > 0 && dice.surge_wait(0,9999) < chance; };
	for (const auto &event : w.events) {
		if (event.kind != BattleEvents::DIED || event.source_team != 0) continue;
		if (w.actors[size_t(event.target.id-1)].def_id == d.evacuation.type) continue;
		++q.fallen;
		// No routed or withdrawn group can count as destroyed. Count only
		// the last death; compact() has not yet erased this tick's victims.
		const auto index = size_t(w.actors[size_t(event.target.id-1)].squad_id-1);
		const auto &members = w.squads[index].members;
		if (q.counted.size() < w.squads.size()) q.counted.resize(w.squads.size());
		if (q.counted[index] || std::any_of(members.begin(),members.end(),[&](const auto &key) {
			return w.actors[size_t(key.id-1)].alive;
		})) continue;
		q.counted[index] = 1;
		if (++q.lost == q.threshold+1) q.king_at = w.tick+q.interval;
	}
	if (d.barn.gold && !d.barn.taken && w.tick%5 == 0 && !visit_barn()) {
		w.aborted = true;
		return;
	}
	// SiegeIncidents, after towers, hazards and the quarry. These dice
	// share combat's PCG, unlike speech and the commander's stratagem.
	const auto chance = std::min(q.cap,q.base+q.bonus+q.fallen*q.weight)*q.percent/100;
	if (!q.broken && w.tick%q.period == 0 && roll(chance) && w.sections[size_t(gate)].hp > 0) {
		q.broken = true;
		operate_gate(gate,true,true);
		operate_gate(gate,false,true);
	}
	BattleEvents events(w);
	BattleStructures structures(events);
	auto sabotage = [&]() {
		// Draw order: standing towers, castle, then named targets. Ring
		// turrets never participate; a destroyed building remains named.
		const auto fixed = w.towers.size()-size_t(turrets.count);
		int64_t standing = 0;
		for (size_t i = 0; i < fixed; ++i) if (w.towers[i].hp > 0) ++standing;
		auto picked = dice.surge_wait(0,standing + d.named_sites);
		const bool blast = dice.surge_wait(0,1) == 0;
		for (size_t i = 0; i < fixed; ++i) {
			auto &t = w.towers[i];
			if (t.hp <= 0 || picked-- > 0) continue;
			const auto damage = blast ? dice.surge_wait(q.low,q.high) : 0;
			structures.sabotaged(&t,damage,blast ? 0 : q.silence);
			return;
		}
		if (picked == 0) {
			const auto damage = dice.surge_wait(q.low,q.high);
			keep_hp = std::max<int64_t>(0,keep_hp-damage);
			structures.sabotaged(nullptr,damage,0);
		} else {
			const auto name = picked - 1;
			auto &targets = d.sabotaged;
			if (std::find(targets.begin(),targets.end(),name) == targets.end()) targets.push_back(name);
		}
	};
	if (w.tick%q.sabotage_period == 0 && roll(q.sabotage) && !w.combat.guarded) sabotage();
	if (q.arrived || !q.king_at || w.tick < q.king_at) return;
	q.king_at += q.interval;
	const auto extra = std::max<int64_t>(0,q.lost-q.threshold-1);
	if (!roll(std::min(q.ceiling,q.chance+extra*q.extra))) return;
	q.arrived = true;
	if (!royal_aid()) w.aborted = true;
}
} // namespace blackday
