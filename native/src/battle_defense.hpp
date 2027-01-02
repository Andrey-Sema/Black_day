#pragma once
#include "battle_defense_plan.hpp"
#include "battle_danger.hpp"
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <algorithm>
#include <cstdint>
#include <vector>

namespace blackday {

// The two treasuries and the reserve opening belong to the director, not
// the player-expedition purse. These are inputs at the first tick boundary.
struct NativeDefense {
	int64_t tactics_level = 0;
	struct Template {
		int64_t type = -1, morale = 0, branch = -1;
		double pace = 1;
	};
	// A column that goes round the castle runs.
	static constexpr double FLANK_PACE = 2.5;
	// Waves that send the western purse against the northern or the southern wall.
	struct Sides {
		bool enabled = false;
		int64_t first = 1, every = 2; // the first such wave (0 is the opening one), then every so many
		int64_t period = 40, hold = 240, turns = 1; // the director's look, how long an order stands, changes per column
		int64_t catapults = 0, rams = 0; // engines a column may bring besides its ladder
		double gain = 0.8; // another place must cost at most this share of the present one
		// While its ram is on the way or at work, so many percent of the foot soldiers wait out of
		// the towers' reach, at most so many ticks after they entered the field.
		int64_t waiting = 0, patience = 0;
		int64_t pair = 0; // both walls at once when each column can pay so many squads (0: never)
		std::vector<int64_t> manned; // per squad of the garrison on its walls, or ordered there: the section
		bool due(int64_t wave) const { return enabled && wave >= first && (wave - first) % every == 0; }
	} sides;
	struct Order {
		int64_t lane = -1;
		int64_t arrived = 0; // the tick it entered the field
		int64_t ordered = 0, turned = 0; // a side column: its last change of lane, how many of them
		double rally = 0, pace = 1;
		godot::Vector2 marker;
		bool formed = false, royal = false;
		int64_t grace_until = 0, script_stage_until = 0;
	};
	struct Aid {
		int64_t period = 0;
		double chance = 0;
		std::vector<uint64_t> dice;
		std::vector<std::pair<int64_t,int64_t>> roster;
	};
	std::array<Aid,2> aid;
	struct Split {
		int64_t origin = -1, target = -1;
		std::vector<size_t> soldiers, machines;
		bool triggered(const BattleState &w, double x, bool deadline);
	} split;
	std::array<BattleMachine,9> machines;
	// The first publication may be after damage. Preserve the actual paid
	// and scaled hit point cap, not a reconstruction from a template.
	std::vector<int64_t> engine_caps;
	std::vector<Template> troops;
	DefensePlan wave;
	std::vector<DefensePlan::Tent> inherited_tents;
	std::vector<int64_t> inherited_buildings, intel;
	int64_t inherited_stakes = 0, dressing_period = 0;
	struct RallyCommand { int64_t hero = 0, cooldown = 0, duration = 0; double reach = 0; } hero;
	bool ready = false, escorted = false;
	int64_t bonus_hp = 0, vigor_damage = 0, vigor_guard = 0, tent_damage = 0;
	int64_t tent_guard = 0, extra_level = 0, armor = 0, guild = 0, rallies = 0;
	// DoctrineDrill._weaken: the Science of Lies on every hired attacker.
	int64_t lie_damage = 0, lie_guard = 0, lie_aim = 0, lie_morale = 0;
	double extra_spacing = 45; // director.extra_squad_spacing (AssaultDirector._reinforce)
	double melee_factor = 0, march = 1, formation = 1, side = 1, wait = 0, spacing = 0;
	struct Outbuilding {
		godot::Vector2 point;
		int64_t hp = 0, name = -1;
	};
	// EnemyAdaptation.breakers: rams a wave may hire against field walls, walls per ram.
	int64_t breaker_engines = 0, walls_per_breaker = 1;
	std::vector<Outbuilding> yard;
	// The town at work in the battle (battle_quarry.cpp): the quarry's crew, hired companies.
	struct Work {
		struct Site {
			int64_t full = 0;
			bool forge = false; // no gate is mended once the smithy or the market has fallen
		};
		bool enabled = false;
		int64_t workers = 0, fire_ticks = 1, stone = 0, timber = 0, flee_percent = 100;
		bool smithy_idle = false;
		std::vector<Site> sites; // beside yard
		// Per squad: a mercenary company; it does not fear the undead; its blows on engines.
		std::vector<uint8_t> hired, fearless;
	} work;
	static constexpr double YARD_MODE = 64;
	static constexpr double HUNGRY_RAID_MODE = 128;
	bool town = false, hungry_raid = false;
	// The player commands a defense: every order he has, with a courtyard or without one.
	bool commanded = false;
	int64_t named_sites = 0, extra_rallies = 0, infirmary_heal = 0, infirmary_return = 0;
	int64_t decoy_ticks = 0;
	double decoy_distance = 0, decoy_sweep = 0;
	std::vector<int64_t> sabotaged;
	godot::Vector2 half_size;
	bool clear(godot::Vector2 landing, double margin) const;
	// Optional input for FactionWave, distinct from recruit doctrine.
	struct Sortie {
		// The old twelve-value sortie payload is Iron Pass in winter;
		// the coastal payload has wind and a live moat instead.
		bool enabled = false, winter = false;
		int64_t line = -1, special = -1, flank = -1, screen = -1;
		std::array<int64_t,32> cost{};
	} sortie;
	// Like FactionWave, a standing objective camp and a commander are
	// mutually exclusive. Both use the same priced imperial line.
	struct Marshal {
		bool enabled = false, enraged = false;
		int64_t kind = -1, cost = 0, squad = -1;
		int64_t resolve = 0, percent = 0, shock = 0;
		double reach = 0, factor = 1, radius = 0;
	} marshal;
	// Visibility belongs to the front, even without a refugee objective.
	double visibility = 1.0;
	// The courtyard objective reads formations before this tick's travel,
	// then counts individual living ground bodies (not squad anchors).
	struct Well {
		bool enabled = false, inland = false;
		godot::Vector2 point;
		double reach = 0;
		int64_t limit = 0, recover = 0, taint = 0;
		bool lost() const { return enabled && taint >= limit; }
		template<class Inside, class Redirect>
		void update(const BattleState &w, Inside inside, Redirect redirect) {
			if (!enabled || lost()) return;
			int64_t near = 0;
			for (size_t i = 0; i < w.squads.size(); ++i) {
				const auto &s = w.squads[i];
				if (s.team != 1 || s.routed || s.wall_section >= 0 ||
						s.members.empty() || !inside(s.anchor)) continue;
				if (s.anchor.distance_to(point) > reach * 0.5) redirect(i);
				for (const auto &id : s.members) {
					const auto &unit = w.actors[size_t(id.id-1)];
					if (unit.alive && unit.z == 0 && unit.position.distance_squared_to(point) <= reach * reach)
						++near;
				}
			}
			taint = near ? std::min(limit, taint + near) : std::max<int64_t>(0,taint-recover);
		}
	} well;
	struct Evacuation {
		bool enabled = false, started = false, beasts = false;
		int64_t terror = 0;
		int64_t type = -1, morale = 0, required = 0, escaped = 0;
		double crossing = 0;
	} evacuation;
	// FactionWave on a day with a courtyard: the role squad by difficulty and
	// the defenders' threat (screen against shooters, brace against riders) and
	// EnemyAdaptation.counters. Kinds are roster indexes, -1 when absent.
	struct Answer {
		bool enabled = false;
		int64_t screen = -1, brace = -1, crossbow = -1, pavise = -1, pike = -1;
		int64_t screen_cost = 0, brace_cost = 0, crossbow_cost = 0, pavise_cost = 0, pike_cost = 0;
		int64_t ranged = 0, riders = 0, weight = 0;
		// The pavise's own troop row when the roster has none; it joins
		// d.troops as one more kind after the mode's roster checks.
		bool extra = false;
		Template counter;
		bool counter_lucky = false;
	} answer;
	bool sworn_marshal() const { return marshal.enabled && company.enabled; }
	bool faction_wave() const { return sortie.enabled || field_front(); }
	bool field_front() const { return marshal.enabled || evacuation.enabled || company.enabled || bank; }
	ExpeditionDanger west_losses;
	struct Veteran {
		bool enabled = false;
		int64_t medic = -1, care = 0, smoke = 0, sappers = 0, traps_per_sapper = 0;
		std::array<int64_t,6> flank_seed{};
		int64_t reserve_percent = 0, reserve_delay = 0, last_release_at = 0, counter_weight = 0;
	} veteran;
	// Shared escort, support and casualties. A shield officer grants
	// additional rallies in lieu of a drill officer's focus pull.
	struct Drill {
		int64_t bulwark_rallies = 0;
		int64_t cry_ticks = 0, cry_shock = 0, cry_ready = 0;
		int64_t kind = -1, cost = 0, support = 0, captain = -1, escort = -1;
		double gap = 0, reach = 0, pull = 1;

		// EnemyCaptains.war_cry: a route beside the officer triggers the
		// cry; its recipients are measured from him, not the broken squad.
		bool war_cry(BattleState &w, const BattleSquad &broken) {
			if (!cry_ticks || captain <= 0 || cry_ready > w.tick || broken.team != 1) return false;
			const auto &leader = w.squads[size_t(captain-1)];
			const auto radius_sq = reach*reach;
			if (leader.routed || leader.members.empty() || leader.anchor.distance_squared_to(broken.anchor) > radius_sq) return false;
			cry_ready = w.tick + cry_ticks;
			for (auto &other : w.squads) {
				if (other.team == leader.team && !other.routed && other.anchor.distance_squared_to(leader.anchor) <= radius_sq)
					other.shock = std::max<int64_t>(0, other.shock-cry_shock);
			}
			return true;
		}
	} drill, war;
	// Multiple paid retinues, with the later wave drawn once
	// at setup, not re-rolled after casualties or a replay checkpoint.
	struct Company {
		bool enabled = false;
		int count = 0;
		std::array<Drill,4> slots{};
		std::array<int,4> picks{};
		void war_cry(BattleState &w, const BattleSquad &broken) {
			// Only the first living, in-range, ready captain spends its cry.
			for (auto &officer : slots) if (officer.war_cry(w,broken)) return;
		}
	} company;
	const Drill *captain(int64_t id) const {
		if (id <= 0) return nullptr;
		if (company.enabled) {
			for (const auto &a : company.slots) if (a.captain == id) return &a;
			return nullptr;
		}
		return id == drill.captain ? &drill : id == war.captain ? &war : nullptr;
	}
	// Keep the objective independent of the faction's drill and purchases:
	// a refugee column need not be defended by the baronial roster.
	bool baron_boss = false;
	bool barons() const { return baron_boss || (evacuation.enabled && !evacuation.beasts && !company.enabled); }
	int64_t civilian_tail() const { return hollow ? 3 : 2; } // civilians precede optional risen and the ring emitter
	bool company_evacuation() const { return evacuation.enabled && !evacuation.beasts && company.enabled; }
	bool hollow = false, fen = false, sluice = false, bell = false, sunken = false, reed = false, crown = false; // faction is independent of the well objective
	bool gates = false, bridge = false, dark_ford = false, ferry = false, cargo = false, crossroads = false, lock_ford = false, beacon = false;
	// Unlike a marshal, destroying the ram satisfies the objective but
	// is not an instant win. Its ID never belongs to the squad namespace.
	bool bank = false;
	bool ram_objective = false;
	int64_t boss_engine = -1;
	bool horde = false, ashwatch = false, snowbound = false, burnt = false, hearth = false;
	int64_t frenzy_percent = 0;
	double frenzy_speed = 1;
	bool rain_company() const { return sluice || bell; }
	bool gate_survives(const BattleState &w) const {
		for (const auto &m : w.sections) if (m.front && m.flammable_gate && m.hp > 0) return true;
		return false;
	}
	// EnemyCaptains.focus: filter non-targets before choosing by range;
	// the later paid leader wins an exact distance tie.
	template<class Target>
	int64_t drill_focus(const BattleState &w, const BattleSquad &s, Target target) const {
		if (drill.captain < 1 || !s.team || captain(s.key.id)) return -1;
		int64_t focus = -1;
		double best = drill.reach*drill.reach;
		auto check = [&](const Drill &o) {
			if (o.cry_ticks || o.bulwark_rallies || o.captain <= 0 || size_t(o.captain) > w.squads.size()) return;
			const auto idx = size_t(o.captain-1);
			const auto &leader = w.squads[idx];
			if (leader.team != s.team || leader.routed || leader.members.empty()) return;
			const auto distance = leader.anchor.distance_squared_to(s.anchor);
			if (distance > best) return;
			const auto id = target(idx);
			if (id >= 0) {
				best = distance;
				focus = id;
			}
		};
		if (company.enabled) {
			for (const auto &o : company.slots) check(o);
		} else check(drill);
		return focus;
	}
	// The engine processes leader losses before it removes this tick's
	// dead. An old, empty squad is gone; the current casualty is excluded
	// explicitly. A nearby captain also protects their own squad.
	bool other_captain_near(const BattleState &w, const BattleSquad &s, int64_t fallen) const {
		auto nearby = [&](const Drill &o) {
			if (o.captain <= 0 || o.captain == fallen || size_t(o.captain) > w.squads.size()) return false;
			const auto &leader = w.squads[size_t(o.captain-1)];
			return leader.team == s.team && !leader.routed && !leader.members.empty() &&
					leader.anchor.distance_squared_to(s.anchor) <= o.reach*o.reach;
		};
		if (company.enabled) {
			for (const auto &o : company.slots) if (nearby(o)) return true;
			return false;
		}
		return nearby(drill) || nearby(war);
	}
	// Oathbound openings order two independently paid retinues.
	bool war_first = false;
	int64_t wight = -1, wight_cost = 0;
	bool recruit_two_front_day() const {
		return !raid && !veteran.enabled && !faction_wave() && difficulty == 0 && (oaths == 1 || oaths == 3);
	}
	bool hard_story = false;
	// A complete typed officer roster is independent of veteran tactics.
	bool single_officer_templates = false;
	bool ordered_faction_ruses = false;
	bool oathbound() const { return veteran.enabled && !hard_story && difficulty == 2 && oaths == 5; }
	bool dread_line() const { return oathbound() || (hard_story && (oaths & 4)); }
	bool ordered_ruses() const { return oathbound() || hard_story || company.enabled || ordered_faction_ruses || (sortie.enabled && !sortie.winter); }
	const Drill &officer(int index) const { return (oathbound() && (index == 0) == war_first) ? war : drill; }
	struct Barn {
		godot::Vector2 point;
		double reach = 0;
		int64_t gold = 0, line = -1;
		bool taken = false, armed = true;
	} barn;
	// An ordinary morning's unarmed barn can draw any of the three officers.
	bool typed_barn_officer() const {
		return active && !raid && !reserve_task && !veteran.enabled && !faction_wave() &&
				difficulty == 0 && barn.gold > 0 && !barn.armed;
	}
	int64_t single_officer_kind() const {
		return drill.kind < 0 ? -1 : drill.cry_ticks ? 1 : drill.bulwark_rallies ? 2 : 0;
	}
	struct Incidents {
		int64_t period = 0, percent = 0, base = 0, cap = 0, bonus = 0, weight = 0, fallen = 0;
		int64_t sabotage_period = 0, sabotage = 0, low = 0, high = 0, silence = 0;
		bool broken = false;
		int64_t lost = 0, king_at = 0, threshold = 0, interval = 0, chance = 0, extra = 0, ceiling = 0;
		std::vector<uint8_t> counted;
		std::array<Template,2> relief;
		int64_t grace = 0, boost = 0;
		double pace = 1;
		bool arrived = false;
	} incident;
	DefenseRules rules;
	bool active = false, reserve_task = false, general_fell = false;
	size_t fixed_towers = 8;
	int64_t saboteur = -1, smoke_id = -1, raid_extra = 0, raid_cost = 0;
	int64_t raid_flank = -1, raid_flank_cost = 0; // a veteran raid's second front (NightRaid)
	int64_t adapt_ranged = 0, adapt_riders = 0, petard_damage = 0, miner_damage = 0;
	// AssaultIntel.troops seen yesterday; the second day's front answers them.
	int64_t seen_ranged = 0, seen_riders = 0, pavise = -1, pavise_cost = 0, pike = -1, pike_cost = 0;
	int64_t day = 0, difficulty = 0, oaths = 0, deadline = 0, needed = 0, held = 0;
	int64_t budget = 0, ceiling = 0, spent = 0, west_budget = 0, west_spent = 0;
	int64_t waves = 0, next = 0, wave_count = 0, extra = 0, ladders = 0;
	int64_t hp_percent = 0, reserves = 0, mana = 0, gold = 0, deployment = 0;
	bool complete = false, blocked = false, raid = false;
	godot::Vector2 point;
	double radius = 0;
	bool load(const godot::PackedFloat64Array &packet);
	bool signed_defender_drill() const { return active && (day >= 2 || hungry_raid); }
	void record(std::vector<int64_t> &out) const;
};
} // namespace blackday
