// Replays only integer records from the independent Godot reference process.
// No expected value is used to seed a transition or patch the native answer.
#include "battle_march.hpp"
#include "battle_targeting.hpp"
#include "battle_tactics.hpp"
#include "battle_grid.hpp"
#include "battle_defense.hpp"
#include "battle_water.hpp"

#include <cstring>
#include <deque>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string>

using namespace blackday;

namespace {
using Vec = godot::Vector2;

int64_t bits(double value) {
	int64_t word;
	std::memcpy(&word, &value, sizeof word);
	return word;
}

struct Input {
	std::istringstream stream;
	explicit Input(const std::string &line) : stream(line) {}

	int64_t integer() {
		int64_t word;
		if (!(stream >> word)) throw std::runtime_error("input underflow");
		return word;
	}
	double number() {
		const auto word = integer();
		double out;
		std::memcpy(&out, &word, sizeof out);
		return out;
	}
	Vec point() { return {float(number()), float(number())}; }
	BattleKey key() { return {integer(), 1}; }
	void done() {
		std::string extra;
		if (stream >> extra) throw std::runtime_error("unexpected trailing fields");
	}
};

struct Replay {
	BattleState w;
	BattleEvents combat{w};
	BattleStructures structures{combat};
	BattleFire fire{structures};
	BattleSiege warfare{fire};
	bool extended = false, marching = false;
	size_t primary = 0;
	int advances = 0, tower_calls = 0, salvos = 0, pulses = 0, work = 0;
	int64_t factors = 0, tower_cap = 0;
	double countermine = 0;
	bool west_support = false;
	siege_shadow::Map map{};
	int breaches = 0, captures = 0, traps = 0, engines = 0, towers = 0;
	std::deque<std::string> actual;
	int cases = 0, checks = 0, events = 0, flights = 0, deaths = 0, crits = 0;
	int64_t seed = 0;
	bool army_balance = false;
	std::vector<int64_t> names;
	int64_t files = 1;
	double spacing = 0;

	void begin(Input &in) {
		++cases;
		extended = false;
		marching = false;
		primary = 0;
		w = BattleState{};
		map = siege_shadow::Map{};
		army_balance = false;
		names.clear();
		w.mode = BattleState::Mode::SHADOW;
		seed = in.integer();
		w.tick = in.integer();
		w.rng_state = uint64_t(in.integer());
		w.supplies = in.integer();
		auto &r = w.combat;
		r.rewards = true;
		r.field_min = in.point();
		r.field_max = in.point();
		r.supply_armor = in.integer();
		r.powder_cost = in.integer();
		r.crystal_cap = in.integer();
		r.crit_aim_ticks = in.integer();
		r.crit_aimed = in.integer();
		r.crit_cap = in.integer();
		r.crit_busy = in.integer();
		r.crit_flank = in.integer();
		r.crit_rear = in.integer();
		r.crit_broken = in.integer();
		r.crit_elite_guard = in.integer();
		r.crit_shock = in.integer();
		r.crit_shock_cap = in.integer();
		r.charge_shock = in.integer();
		r.charge_shock_cap = in.integer();
		r.crit_far_share = in.number();
		r.crit_armor_guard = in.number();
		r.crit_armor_ignore = in.number();
		r.guard_damage_factor = in.number();
		r.mounted_guard_factor = in.number();
		r.arrow_ward_factor = in.number();
		r.shield_projectile_factor = in.number();
		r.cavalry_missile_factor = in.number();
		r.ward_range = in.number();
		r.ward_damage_factor = in.number();
		r.frost_slow = in.number();
		r.fire_radius = in.number();
		r.grenade_radius = in.number();
		r.mage_radius = in.number();
		r.frost_ticks = in.integer();
		r.curse_ticks = in.integer();
		r.curse_shock = in.integer();
		r.curse_shock_cap = in.integer();
		r.fire_damage = in.integer();
		r.fire_warded = in.integer();
		r.grenade_damage = in.integer();
		r.mage_damage = in.integer();
		r.mage_warded = in.integer();
		r.surge_shots = in.integer();
		r.patriarch_volley = in.integer();
		r.patriarch_splash_percent = in.integer();
		r.miss_percent = in.integer();
		r.moving_miss_percent = in.integer();
		r.miss_scatter = in.number();
		r.siege = in.integer();
	}

	void actor(Input &in) {
		auto &u = w.actors.emplace_back();
		u.key = in.key();
		u.squad_id = in.integer();
		u.team = in.integer();
		u.hp = in.integer();
		u.alive = u.hp > 0;
		u.max_hp = in.integer();
		u.armor = in.integer();
		u.position = in.point();
		u.z = in.number();
		u.run_ticks = in.integer();
		u.still_ticks = in.integer();
		u.engaged_ticks = in.integer();
		u.target_id = in.integer();
		u.velocity = in.point();
		u.radius = in.number();
		u.def_id = int64_t(w.definitions.size());
		auto &d = w.definitions.emplace_back();
		d.damage = in.integer();
		d.melee_damage = in.integer();
		d.projectile = in.integer();
		d.crit_chance = in.integer();
		d.bounty = in.integer();
		d.crystals = in.integer();
		d.pierce = in.number();
		d.crit_mult = in.number();
		d.spread = in.number();
		d.speed = in.number();
		d.reach = in.number();
		d.charge_bonus = in.number();
		d.tags = uint64_t(in.integer());
		if (w.squads.empty() || w.squads.back().key.id != u.squad_id) w.squads.emplace_back();
		auto &s = w.squads.back();
		s.key = {u.squad_id, 1};
		s.facing = in.point();
		s.settled = in.integer();
		s.think_now = in.integer();
		s.contact_until = in.integer();
		s.shock = in.integer();
		s.guard_until = in.integer();
		s.projectile_damage_factor = in.number();
		auto &t = s.drill;
		t.damage_percent = in.integer();
		t.flat_damage = in.integer();
		t.guard_percent = in.integer();
		t.armor = in.integer();
		t.aim_percent = in.integer();
		t.crit = in.integer();
		t.powder_save = in.integer();
		t.school_crit = in.integer();
		t.shot_percent = in.integer();
		t.kill_gold = in.integer();
		t.extra_reach = in.integer();
		t.undead_ward = in.integer();
		s.surge_until = in.integer();
		s.anchor = in.point();
		s.hunter = (d.tags & BattleEvents::HUNTER);
		s.team = u.team;
		s.wall_section = in.integer();
		s.members.push_back(u.key);
		d.attack_interval = in.integer();
		names.push_back(in.integer());
	}

	template <class... Values>
	void row(const char *label, Values... values) {
		std::ostringstream text;
		text << label;
		((text << ' ' << int64_t(values)), ...);
		actual.push_back(text.str());
	}

	void snapshot(int paid = -1) {
		row("WORLD", paid, w.tick, w.rng_state, w.supplies, w.powder_spent, w.kills, w.bounty,
				w.shooter_gold, w.crystals, w.next_projectile_id, w.events.size(), w.corpses.size(),
				w.projectiles.size());
		for (size_t i = 0; i < w.actors.size(); ++i) {
			const auto &u = w.actors[i];
			const auto &s = w.squads.at(size_t(u.squad_id - 1));
			row("UNIT", u.key.id, u.hp, u.alive, u.engaged_ticks, u.run_ticks,
					s.settled, s.think_now, s.contact_until, s.shock, u.cursed_until, u.slow_until, bits(u.slow_factor), u.cooldown_ticks, bits(u.position.x),
					bits(u.position.y), bits(u.z), u.target_id, s.wall_section,
					std::floor(u.position.x / 64.0), std::floor(u.position.y / 64.0), bits(s.anchor.x), bits(s.anchor.y));
		}
		for (auto &e : w.events) {
			row("EVENT", e.tick, e.sequence, e.kind, e.source.id, e.source_team, e.target.id,
					e.amount, bits(e.origin.x), bits(e.origin.y), bits(e.position.x), bits(e.position.y),
					bits(e.source_z), bits(e.target_z), e.ranged, e.critical, e.projectile_kind);
		}
		for (auto &c : w.corpses) row("CORPSE", bits(c.position.x), bits(c.position.y), c.team, c.tick, names.at(size_t(c.def_id)));
		for (auto &p : w.projectiles) {
			row("SHOT", p.key.id, p.source.id, p.team, p.kind, p.launch_tick, p.arrive_tick,
					bits(p.origin.x), bits(p.origin.y), bits(p.target.x), bits(p.target.y),
					bits(p.origin_height), bits(p.target_height), bits(p.arc_height), p.crit_aim,
					p.drill_percent, p.drill_flat, p.school_shot_percent, p.school_kill_gold);
		}
		if (!w.sections.empty()) {
			const auto &s = w.sections.at(primary);
			row("WALL", s.key.id, s.hp, s.max_hp, s.captured, w.passage_revision, w.notice_count, w.notices.size());
			for (auto &n : w.notices) row("NOTICE", n.kind, n.section);
			for (auto &m : w.machines) row("ENGINE", m.key.id, m.hp, m.phase, m.slow_until);
			for (auto &t : w.towers) row("EMPLACEMENT", t.key.id, t.hp, t.struck_until);
			for (auto &t : w.traps) row("HAZARD", t.key.id, t.hp, t.ready_at, t.heat_until, t.hp == 0);
		}
		if (extended) {
			row("POWDER", w.powder_hp, w.powder_heat, w.warehouse_lost,
					w.sections.at(primary).heat_until, w.salvos.size());
			for (auto &m : w.machines) row("DRIVE", m.heat_until, m.shots, m.marked_until);
			if (marching) {
				const auto &m = w.machines.at(0);
				row("MOTION", bits(m.position.x), bits(m.position.y), m.target_section, m.moved_at,
						m.ready_at, m.aim.generation ? m.aim.id : 1 << 30, m.aim_moves, bits(m.march_speed), m.ordered);
				for (const auto &s : w.sections) row("LANE_HP", s.key.id, s.hp);
			}
			for (auto &t : w.towers) row("HEAT", t.heat_until, t.ready_at, t.aim);
			for (auto &u : w.actors) row("WITHDRAW", u.key.id, u.withdrawing);
			for (const auto &p : w.salvos) {
				row("FLIGHT", p.kind, p.team, bits(p.origin.x), bits(p.origin.y), bits(p.point.x),
						bits(p.point.y), p.start, p.due, p.section.id, p.target.id, p.damage, bits(p.radius),
						p.bounces, p.lob, p.arrow, p.effect, bits(p.elevation), p.skewer, bits(p.skewer_from.x),
						bits(p.skewer_from.y), bits(p.pierce), p.shock, p.look, bits(p.weapon_side), p.bonus_vs.size());
				for (auto &bonus : p.bonus_vs) row("FACTOR", bonus.mask, bits(bonus.factor));
			}
		}
		row("END");
		++checks;
	}

	void due(Input &in) {
		w.tick = in.integer();
		w.events.clear();
		std::vector<size_t> nearby;
		for (size_t i = 0; i < w.actors.size(); ++i) nearby.push_back(i);
		double radius = 0;
		for (auto &u : w.actors) radius = std::max(radius, u.radius);
		const auto result = combat.resolve(w.combat.siege ? &map : nullptr, army_balance, radius,
				[&](Vec, double) -> const auto & { return nearby; });
		if (result != BattleEvents::APPLIED) throw std::runtime_error("malformed impact");
	}

	void section(Input &in) {
		auto &s = w.sections.emplace_back();
		s.key = in.key();
		s.hp = in.integer();
		s.max_hp = in.integer();
		s.captured = in.integer();
		s.center = in.point();
		s.band = in.point();
		map.half = in.number();
		map.bounds = godot::Rect2(w.combat.field_min, w.combat.field_max - w.combat.field_min);
		if (s.key.id < 0 || size_t(s.key.id) >= map.front.size()) throw std::runtime_error("invalid section id");
		w.combat.wall_guard = in.integer();
		w.combat.tower_repair_lock = in.integer();
		w.combat.fire_damage_tick = in.integer();
		w.combat.fire_ticks = in.integer();
		w.combat.sapper_factor = in.number();
		w.combat.mine_crowd = in.number();
		w.combat.mine_cost = in.integer();
	}

	void store(Input &in) {
		extended = true;
		w.powder_position = in.point();
		w.powder_hp = in.integer();
		w.powder_heat = in.integer();
		auto &r = w.siege_rules;
		r.powder_damage = in.integer();
		r.powder_reach = in.number();
		r.fire_reach = in.number();
		r.spark_reach = in.number();
		r.spark_chance = in.number();
		r.arcane_ward = in.number();
		r.crack_chance = in.number();
		r.crack_share = in.number();
		r.frost_slow = in.number();
		r.frost_ticks = in.integer();
		r.frost_shatter = in.number();
	}

	void gun(Input &in) {
		auto &t = w.towers.at(0);
		t.mode = BattleTower::Mode(in.integer());
		t.rotating = in.integer();
		t.gun = in.integer();
		t.sector = in.integer();
		t.base_damage = in.integer();
		t.damage = in.integer();
		t.period = in.integer();
		t.powder = in.integer();
		t.shock = in.integer();
		t.look = in.integer();
		t.aim = in.integer();
		t.reach = in.number();
		t.splash = in.number();
		t.pierce = in.number();
		t.arc_cos = in.number();
		t.outward = in.point();
		t.facing = in.point();
		t.engine_factor = in.number();
		auto &r = w.siege_rules;
		r.tower_rate = in.integer();
		r.tower_boost = in.integer();
		r.tower_miss = in.integer();
		r.jam_chance = in.number();
		r.skewer_length = in.number();
		r.skewer_width = in.number();
		r.engine_pace = in.number();
	}

	void incoming(Input &in) {
		auto &p = w.salvos.emplace_back();
		p.kind = BattleSalvo::Kind(in.integer());
		p.team = in.integer();
		p.origin = in.point();
		p.point = in.point();
		p.start = in.integer();
		p.due = in.integer();
		p.section = in.key();
		p.target = in.key();
		p.damage = in.integer();
		p.radius = in.number();
		p.bounces = in.integer();
		p.lob = in.integer();
		p.arrow = in.integer();
		p.effect = BattleSalvo::Effect(in.integer());
		p.elevation = in.number();
		p.skewer = in.integer();
		p.skewer_from = in.point();
		p.pierce = in.number();
		p.shock = in.integer();
		p.look = in.integer();
		p.weapon_side = in.number();
		factors = in.integer();
		++salvos;
	}

	bool simple_wall(BattleKey key, int64_t amount) {
		return structures.damage_wall(key, amount, [&](BattleState &, BattleSection &) {
			auto &front = map.front.at(size_t(key.id));
			if (!front.standing || front.open) return false;
			front.standing = false;
			front.open = true;
			return true;
		}, [](BattleState &, BattleSquad &, BattleSection &) { return false; }) != combat.INVALID;
	}

	void siege(const std::string &op, Input &in) {
		BattleEvents::Result result = BattleEvents::INVALID;
		auto wall = [&](BattleKey key, int64_t value) { return simple_wall(key, value); };
		if (op == "ADVANCE") {
			w.tick = in.integer();
			w.events.clear();
			if (in.integer() && !simple_wall(w.sections.at(primary).key, 5000)) throw std::runtime_error("passage");
			BattleMarch march(warfare, map);
			if (!march.advance(w.machines.at(0), wall)) throw std::runtime_error("invalid machine step");
			for (auto &tower : w.towers) {
				if (tower.hp <= 0) continue;
				if (!warfare.update_tower(tower, map)) throw std::runtime_error("invalid turret step");
				++tower_calls;
			}
			if (warfare.resolve(map, wall, [](const BattleMachine &) { return false; })) result = combat.APPLIED;
			++advances;
		} else if (op == "TURRET") {
			w.tick = in.integer();
			auto &tower = w.towers.at(0);
			if (tower.mode >= BattleTower::WATCH) {
				if (warfare.support(tower, countermine, west_support,
						[&](const BattleTower &) { return tower_cap; },
						[](const BattleSection &) { return false; })) result = combat.APPLIED;
			} else if (warfare.update_tower(tower, map)) result = combat.APPLIED;
			++tower_calls;
		} else if (op == "LIGHT") {
			if (fire.ignite(in.point(), 1.0)) result = combat.APPLIED;
		} else if (op == "PULSE" || op == "RESOLVE") {
			w.tick = in.integer();
			w.events.clear();
			if (op == "PULSE") {
				if (fire.pulse(wall)) result = combat.APPLIED;
				++pulses;
			} else if (warfare.resolve(map, wall, [](const BattleMachine &) { return false; })) {
				result = combat.APPLIED;
			}
		} else if (op == "WORK") {
			auto &m = w.machines.at(0);
			if (warfare.work(m, w.sections.at(primary), w.towers.empty() ? nullptr : &w.towers.at(0), wall)) {
				result = combat.APPLIED;
				++work;
			}
		} else if (op == "CAPTURE") {
			result = structures.capture();
			++captures;
		} else if (op == "BREACH") {
			const auto key = in.key();
			const auto amount = in.integer();
			auto open = [&](BattleState &, const BattleSection &) {
				auto &front = map.front.at(size_t(key.id));
				if (!front.standing || front.open) return false;
				front.standing = false;
				front.open = true;
				return true;
			};
			auto land = [&](BattleState &, BattleSquad &sq, const BattleSection &s) {
				// A single formation on a straight, unobstructed curtain.
				if (sq.members.empty() || !map.front.at(size_t(key.id)).open) return false;
				formation::Landing q;
				q.radius = w.actors.at(0).radius;
				q.courtyard = map.bounds;
				q.courtyard.size.x = float(s.center.x - map.half);
				const double back = double((sq.members.size() - 1) / size_t(files)) * spacing + q.radius;
				const float offset = float(map.half + back + 18);
				q.preferred = s.center + Vec(sq.team ? offset : -offset, 0);
				return structures.dismount(sq, s, map, q, files, Vec(-sq.facing.y,sq.facing.x), spacing,
						[](Vec) { return true; }, [&](BattleActor &) { ++breaches; return true; });
			};
			result = structures.damage_wall(key, amount, open, land);
		} else if (op == "STRIKE_TOWER") {
			auto key = in.key();
			result = structures.hit_tower(key, in.integer());
			++towers;
		} else if (op == "STRIKE_ENGINE") {
			auto key = in.key();
			const auto damage = in.integer();
			result = structures.hit_machine(key, damage, in.integer());
			++engines;
		} else if (op == "TRIGGER") {
			std::vector<size_t> nearby;
			for (size_t i = 0; i < w.actors.size(); ++i) nearby.push_back(i);
			result = structures.trigger(w.traps.at(0), nearby, false, [&](BattleState &, Vec at, double radius) {
				return fire.ignite(at, radius);
			});
			++traps;
		}
		if (result == BattleEvents::INVALID || w.aborted) throw std::runtime_error("bad command: " + op);
		snapshot();
	}

	bool read(const std::string &line) {
		if (!actual.empty()) {
			if (actual.front() != line) {
				throw std::runtime_error("reference: " + line + "\n   native: " + actual.front());
			}
			actual.pop_front();
			return false;
		}
		Input in(line);
		std::string op;
		in.stream >> op;
		if ((op == "FIRE" || op == "STRIKE" || op == "CAPTURE" || op == "TRIGGER") && !combat.ready()) {
			throw std::runtime_error("invalid bootstrap");
		}
		if (factors && op != "FACTOR") throw std::runtime_error("incomplete salvo");
		const size_t prior = (op == "DUE" || op == "PULSE" || op == "RESOLVE" || op == "ADVANCE") ? 0 : w.events.size();
		if (op == "BEGIN") {
			begin(in);
		} else if (op == "ACTOR") {
			actor(in);
		} else if (op == "BONUS") {
			if (w.definitions.empty()) throw std::runtime_error("bonus without definition");
			w.definitions.back().bonus_vs.push_back({uint64_t(in.integer()), in.number()});
		} else if (op == "STRIKE" || op == "FIRE") {
			auto a = in.key(), b = in.key();
			const int64_t arg = op == "FIRE" ? 0 : in.integer();
			// Stale and obstructed requests must do nothing, including no RNG draws.
			if (combat.strike(a, {b.id, 2}, true, true) != BattleEvents::INVALID ||
					combat.strike(a, b, true, false) != BattleEvents::IGNORED) {
				throw std::runtime_error("failed closed-path control");
			}
			if (op == "STRIKE") {
				if (combat.strike(a, b, arg, true) == BattleEvents::INVALID) {
					throw std::runtime_error("invalid strike");
				}
				snapshot();
			} else {
				if (combat.fire(a, b, false) != BattleEvents::IGNORED) {
					throw std::runtime_error("blocked launch");
				}
				const int result = combat.fire(a, b, true);
				if (result == BattleEvents::INVALID) throw std::runtime_error("invalid launch");
				snapshot(result);
				flights += int(w.projectiles.size());
			}
		} else if (op == "DUE") {
			due(in);
			snapshot();
		} else if (op == "MAP") {
			map.x = in.number();
			map.height = in.number();
			map.opening = in.number();
			army_balance = in.integer();
			map.bounds = godot::Rect2(w.combat.field_min, w.combat.field_max - w.combat.field_min);
		} else if (op == "SEGMENT") {
			map.front.push_back({in.number(), in.number(), bool(in.integer()), bool(in.integer()), bool(in.integer()), map.x});
		} else if (op == "CLOSE") {
			map.front.at(size_t(in.integer())).open = false;
		} else if (op == "FORMATION") {
			files = in.integer();
			spacing = in.number();
			if (files <= 0) throw std::runtime_error("invalid file count");
		} else if (op == "SECTION") {
			section(in);
		} else if (op == "MACHINE") {
			auto &m = w.machines.emplace_back();
			m.key = in.key();
			m.hp = in.integer();
			m.position = in.point();
			m.cover = in.number();
			m.wood = in.integer();
		} else if (op == "TRAP") {
			auto &t = w.traps.emplace_back();
			t.key = in.key();
			t.hp = in.integer();
			t.mode = BattleTrap::Mode(in.integer());
			t.position = in.point();
			t.reach = in.number();
			t.speed = in.number();
			t.period = in.integer();
			t.damage = in.integer();
			t.wood = in.integer();
		} else if (op == "TOWER") {
			auto &t = w.towers.emplace_back();
			t.key = in.key();
			t.hp = in.integer();
			t.section = in.integer();
			t.position = in.point();
			t.inset = in.integer();
			w.sections.at(primary).tower_bonus = in.integer();
		} else if (op == "STORE") {
			store(in);
		} else if (op == "MOTOR") {
			auto &m = w.machines.at(0);
			m.look = in.integer();
			m.action = BattleMachine::Action(in.integer());
			m.damage = in.integer();
			m.tower_damage = in.integer();
			m.flight = in.integer();
		} else if (op == "BATTLEMENT") {
			auto &t = w.towers.at(0);
			t.wood = in.integer();
			if (in.integer()) t.mode = BattleTower::MAGIC;
		} else if (op == "LANE") {
			auto &next = w.sections.emplace_back();
			next.key = in.key();
			next.hp = next.max_hp = in.integer();
			next.center = in.point();
		} else if (op == "ROLL") {
			marching = true;
			std::sort(w.sections.begin(), w.sections.end(), [](const auto &a, const auto &b) { return a.key.id < b.key.id; });
			auto &m = w.machines.at(0);
			m.target_section = in.integer();
			primary = size_t(m.target_section);
			m.march_speed = in.number();
			m.march_x = in.number();
			m.slow_until = in.integer();
			m.period = in.integer();
			m.speed = in.number();
			m.reach = in.number();
			w.siege_rules.engine_rate = in.integer();
			w.siege_rules.engine_pace = in.number();
			w.siege_rules.engine_aim_reach = in.number();
			w.siege_rules.engine_aim_moves = in.integer();
		} else if (op == "FORTIFY") {
			auto &t = w.towers.at(0);
			t.max_hp = in.integer();
			t.base_damage = in.integer();
			t.reach = in.number();
		} else if (op == "GUN") {
			gun(in);
		} else if (op == "AID") {
			tower_cap = in.integer();
			countermine = in.number();
			west_support = in.integer();
			if (in.integer()) for (auto &u : w.actors) u.withdrawing = true;
		} else if (op == "GUN_BONUS") {
			auto &t = w.towers.at(0);
			t.bonus_vs.push_back({uint64_t(in.integer()), in.number()});
			if (in.integer()) t.engine_bonus = t.bonus_vs.back().factor;
		} else if (op == "MARCH") {
			auto &m = w.machines.at(0);
			m.phase = BattleMachine::Phase(in.integer());
			m.marked_until = in.integer();
			m.speed = in.number();
			m.goal = in.point();
		} else if (op == "INCOMING") {
			incoming(in);
		} else if (op == "FACTOR") {
			if (factors <= 0) throw std::runtime_error("unexpected factor");
			w.salvos.back().bonus_vs.push_back({uint64_t(in.integer()), in.number()});
			--factors;
		} else if (op == "DONE") {
			in.done();
			return true;
		} else {
			siege(op, in);
		}
		for (size_t i = prior; i < w.events.size(); ++i) {
			++events;
			if (w.events[i].critical) ++crits;
			if (w.events[i].kind == BattleEvents::DIED) ++deaths;
		}
		in.done();
		return false;
	}
};
} // namespace

// Invalid bootstrap and an interrupted breach are different failure modes.
static bool controls() {
	BattleState w;
	BattleEvents e(w);
	BattleStructures siege(e);
	w.combat.field_max = Vec(100, 100);
	auto &s = w.sections.emplace_back();
	s.key = {4, 1};
	s.hp = s.max_hp = 5;
	auto open = [](BattleState &, BattleSection &) { return false; };
	auto land = [](BattleState &, BattleSquad &, BattleSection &) { return false; };
	if (e.ready() || siege.damage_wall(s.key, 5, open, land) != BattleEvents::INVALID || s.hp != 5) return false;
	w.mode = BattleState::Mode::SHADOW;
	if (!e.ready() || siege.damage_wall({4, 2}, 5, open, land) != BattleEvents::INVALID ||
			s.hp != 5 || w.passage_revision != 0 || w.aborted) return false;
	if (siege.damage_wall(s.key, 5, open, land) != BattleEvents::INVALID || !w.aborted) return false;
	return !e.ready() && siege.capture() == BattleEvents::INVALID &&
			siege.damage_wall(s.key, 5, open, land) == BattleEvents::INVALID &&
			w.passage_revision == 1 && w.notice_count == 1;
}

// The clean campaign opening does not guarantee casualties in the aura.
// Check both radius edges, friend/foe, cooldown equality and officer death.
bool chain_controls() {
	// The dying officer cannot reduce his own loss. Only another
	// paid, standing ally inside command range shares the blow.
	BattleState w;
	NativeDefense d;
	w.squads.resize(3);
	for (auto &s : w.squads) {
		s.team = 1;
		s.members.push_back({1,1});
	}
	d.company.enabled = true;
	d.company.count = 2;
	auto &other = w.squads[1], &observer = w.squads[2];
	for (int i=0; i<2; ++i) {
		d.company.slots[i].captain = i+1;
		d.company.slots[i].reach = 20;
	}
	auto chain = [&]() { return d.other_captain_near(w,observer,1); };
	other.anchor = {20,0};
	if (!chain()) return false;
	other.anchor = {21,0};
	if (chain()) return false;
	other.anchor = {0,0};
	other.routed = true;
	if (chain()) return false;
	other.routed = false;
	other.team = 0;
	if (chain()) return false;
	other.team = 1;
	other.members.clear();
	return !chain();
}

// Probe points belong to exactly one bank each. The outside pair
// intersects the ford alone, the inside pair the narrower river only.
// Match the four FrontWater sweep/projection answers in the scene test.
bool bridge_controls() {
	struct Packet {
		double v[31];
		int64_t size() const { return 31; }
		double operator[](int64_t i) const { return v[i]; }
	};
	const Packet data{{2,2,9,1,0.6,1,1,1,150,250,1,64,1,1,1,
		1217,0,166,528, 1217,688,166,976, 1250,0,100,544, 1250,672,100,992}};
	siege_shadow::Map map{};
	map.bounds = siege_shadow::rect(-1024,0,5120,1664);
	map.x = 1100;
	map.front.resize(10);
	map.front[9] = {576,640,true,true,false,1100};
	BattleWater water;
	if (!water.initialize(data,0,map) || !water.braided_ford() || water.primary_gate()!=9) return false;
	const Vec start[]{{1200,500},{1200,700},{1300,608},{1300,608}};
	const Vec end[]{{1221,500},{1221,700},{1300,540},{1300,676}};
	const Vec bank[]{{1212.75,500},{1212.75,700},{1300,548.25},{1300,667.75}};
	for (int i=0;i<4;++i) {
		if (!water.blocked(start[i],end[i],4) || water.step(start[i],end[i],4) != bank[i] ||
				water.dry(end[i],4) != bank[i] || water.goal(start[i],end[i],4) != bank[i]) return false;
	}
	return !water.blocked({1200,608},{1400,608},4);
}

// A small test cap exercises terminal poisoning separately from campaign fixtures.
bool well_controls() {
	NativeDefense::Well well;
	BattleState w;
	well.enabled = true;
	well.point = {725,832};
	well.reach = 90;
	well.limit = 7;
	well.recover = 2;
	w.squads.resize(6);
	w.actors.resize(10);
	for (size_t i=0;i<w.actors.size();++i) {
		auto &a = w.actors[i];
		a.key = {int64_t(i)+1,1};
		a.alive = true;
		a.position = well.point;
		auto &s = w.squads[i < 6 ? i : 0];
		s.team = 1;
		s.members.push_back(a.key);
		s.anchor = {770,832}; // exactly half a radius: no new order
	}
	w.squads[1].team = 0;
	w.squads[2].routed = true;
	w.squads[3].wall_section = 0;
	w.squads[4].anchor = {1100,832}; // outside the wall
	w.squads[5].anchor.x = 800; // second eligible cohort
	w.actors[6].position.x = 815; // radius itself counts
	w.actors[7].position.x = 816;
	w.actors[8].alive = false;
	w.actors[9].z = 1;
	int redirects = 0;
	auto update = [&] {
		well.update(w,[](Vec p) { return p.x < 1100; }, [&](size_t i) {
			redirects += i == 5 ? 1 : 100;
		});
	};
	update();
	if (well.taint != 3 || redirects != 1) return false;
	w.squads[0].routed = w.squads[5].routed = true;
	update();
	if (well.taint != 1) return false;
	update();
	if (well.taint || redirects != 1) return false;
	w.squads[0].routed = w.squads[5].routed = false;
	update(); update();
	if (well.taint != 6 || well.lost()) return false;
	update();
	if (!well.lost() || well.taint != 7 || redirects != 4) return false;
	w.squads.clear();
	update();
	return well.lost() && well.taint == 7;
}

bool hill_controls() {
	// No water rectangles. Terrain slows independently of layout; the
	// shoulder edges and the two faces of the slope are exclusive.
	struct Packet {
		double v[15];
		int64_t size() const { return 15; }
		double operator[](int64_t i) const { return v[i]; }
	};
	const Packet data{{1,1,9,0.75,1,1,300,0.72,150,250,1,64,210,22,0.45}};
	siege_shadow::Map map{};
	map.bounds = siege_shadow::rect(-1024,0,5120,1664);
	map.x = 1100;
	map.front.resize(10);
	map.front[9] = {576,640,true,true,false,1100};
	BattleWater hill;
	if (!hill.initialize(data,0,map) || !hill.hill_pass() || hill.active() ||
			hill.palisade_plain() || hill.blocked({1450,609},{1100,609},4)) return false;
	for (float y : {652.f,832.f,1012.f}) {
		for (float x : {1140.f,1400.f}) if (hill.speed({x,y}) != 1) return false;
		for (float x : {1141.f,1399.f}) if (hill.speed({x,y}) != 0.72) return false;
	}
	for (float y : {651.f,1013.f}) {
		if (hill.speed({1120,y}) != 1 || hill.speed({1121,y}) != 0.75) return false;
		for (float x : {1140.f,1400.f}) if (hill.speed({x,y}) != 0.75) return false;
		for (float x : {1141.f,1399.f}) if (hill.speed({x,y}) != 0.75 * 0.72) return false;
	}
	return true;
}

// The authored outer fence is a terrain factor, not another wall HP pool.
bool palisade_controls() {
	struct Packet {
		double v[19];
		int64_t size() const { return 19; }
		double operator[](int64_t i) const { return v[i]; }
	};
	const Packet data{{3,3,9,1,1,0.64,1,1,150,250,1,64,210,22,0.45,
			1150,1214.72,2946,449.28}};
	siege_shadow::Map map{};
	map.bounds = siege_shadow::rect(-1024,0,5120,1664);
	map.x = 1100;
	map.front.resize(10);
	map.front[9] = {576,640,true,true,false,1100};
	BattleWater water;
	if (!water.initialize(data,0,map) || !water.palisade_port() || water.coastal_river()) return false;
	for (float x : {1288.f,1332.f}) if (water.speed({x,500}) != 1) return false;
	for (float y : {544.f,608.f,672.f}) if (water.speed({1310,y}) != 1) return false;
	for (float x : {1289.f,1310.f,1331.f}) {
		for (float y : {543.f,673.f}) if (water.speed({x,y}) != 0.45) return false;
	}
	struct Dry {
		double v[15];
		int64_t size() const { return 15; }
		double operator[](int64_t i) const { return v[i]; }
	};
	const Dry dry{{0,3,9,1,1,0.64,1,1,150,250,1,64,210,22,0.45}};
	BattleWater plain;
	if (!plain.initialize(dry,0,map) || plain.active() || !plain.palisade_plain() ||
			plain.palisade_port() || water.palisade_plain() ||
			plain.speed({1310,1300}) != 0.45 || plain.speed({1310,608}) != 1 ||
			plain.blocked({1310,1100},{1310,1300},4)) return false;
	// Geometry and terrain stack independently. This sample lies in the
	// water mask, so a ground unit must not actually be routed here.
	return water.speed({1310,1300}) == 0.64*0.45 && water.blocked({1310,1100},{1310,1300},4);
}

bool pier_controls() {
	BattleState w;
	NativeDefense d;
	w.sections.resize(3);
	w.sections[0].hp = 100; // intact eastern wall, not a gate
	w.sections[1].front = false;
	w.sections[1].hp = 100;
	w.sections[1].flammable_gate = true;
	w.sections[2].flammable_gate = true;
	if (d.gate_survives(w)) return false;
	w.sections[2].hp = 1;
	w.sections[2].open_gate = true;
	if (!d.gate_survives(w)) return false;

	w.squads.resize(3);
	for (int i=0;i<3;++i) {
		auto &s = w.squads[size_t(i)];
		s.team = 1;
		s.key.id = i+1;
		s.members.push_back({1,1});
	}
	d.company.enabled = true;
	d.company.count = 2;
	auto &first = w.squads[0], &last = w.squads[1];
	d.company.slots[0].captain = 1;
	d.company.slots[1].captain = 2;
	d.drill.captain = 2;
	d.drill.reach = 20;
	int64_t targets[] = {17,21};
	auto read = [&](size_t i) { return targets[i]; };
	auto focus = [&]() { return d.drill_focus(w,w.squads[2],read); };
	first.anchor = {-10,0};
	last.anchor = {11,0};
	if (focus() != 17 || d.drill_focus(w,first,read) != -1) return false;
	last.anchor = {10,0};
	if (focus() != 21) return false;
	targets[1] = -1;
	if (focus() != 17) return false;
	targets[1] = 21;
	last.routed = true;
	if (focus() != 17) return false;
	last.routed = false;
	last.members.clear();
	first.anchor = {-20,0};
	if (focus() != 17) return false;
	first.anchor = {-21,0};
	return focus() == -1;
}

bool war_cry_controls() {
	BattleState w;
	w.squads.resize(5);
	for (auto &s : w.squads) {
		s.team = 1;
		s.shock = 7;
		s.members.push_back({1,1});
	}
	auto &leader = w.squads[0], &broken = w.squads[1], &friend_ = w.squads[2];
	broken.routed = true;
	broken.anchor = {21,0};
	friend_.anchor = {-20,0};
	w.squads[3].anchor = {21,0};
	w.squads[4].team = 0;
	NativeDefense::Drill d;
	d.captain = 1;
	d.cry_ticks = 30;
	d.cry_shock = 4;
	d.reach = 20;
	w.tick = 10;
	d.war_cry(w,broken);
	if (d.cry_ready || friend_.shock != 7) return false;
	broken.anchor = {20,0};
	leader.routed = true;
	d.war_cry(w,broken);
	if (d.cry_ready) return false;
	leader.routed = false;
	d.war_cry(w,broken);
	if (d.cry_ready != 40 || leader.shock != 3 || friend_.shock != 3 ||
			broken.shock != 7 || w.squads[3].shock != 7 || w.squads[4].shock != 7) return false;
	w.tick = 39;
	d.war_cry(w,broken);
	if (friend_.shock != 3 || d.cry_ready != 40) return false;
	w.tick = 40;
	d.war_cry(w,broken);
	if (friend_.shock || d.cry_ready != 70) return false;
	w.tick = 70;
	leader.members.clear();
	d.war_cry(w,broken);
	if (d.cry_ready != 70) return false;
	// River of Ash: a dead slot, then two eligible officers. Do not
	// stack shock relief or consume the next captain's cooldown.
	NativeDefense::Company company;
	company.count = 3;
	for (int i=0; i<3; ++i) company.slots[i] = d;
	company.slots[1].captain = 3;
	company.slots[2].captain = 4;
	friend_.anchor = {10,0};
	friend_.shock = 10;
	company.war_cry(w,broken);
	if (friend_.shock != 6 || company.slots[0].cry_ready != 70 ||
			company.slots[1].cry_ready != 100 || company.slots[2].cry_ready != 70) return false;
	w.tick = 71;
	company.war_cry(w,broken);
	return friend_.shock == 2 && company.slots[1].cry_ready == 100 && company.slots[2].cry_ready == 101;
}

// No powder on a wet lock; no extra draw when a line is blocked or dry.
// A failed firearm check must not consume a projectile ID or play a shot.
static bool rain_controls() {
	BattleState w;
	w.mode = BattleState::Mode::SHADOW;
	w.combat.field_max = Vec(100,100);
	w.combat.player_team = 0;
	w.combat.powder_cost = 2;
	w.combat.rain_misfire = 0.25;
	w.supplies = 3;
	auto &unit = w.definitions.emplace_back();
	unit.tags = BattleEvents::GUNPOWDER;
	unit.projectile = 3;
	unit.speed = unit.reach = 100;
	for (int team = 0; team < 2; ++team) {
		auto &s = w.squads.emplace_back();
		auto &a = w.actors.emplace_back();
		a.key = s.key = {team+1,1};
		a.def_id = 0;
		a.squad_id = s.key.id;
		a.team = s.team = team;
		a.hp = a.max_hp = 1;
		a.alive = true;
		a.position = Vec(10+team*20,10);
		s.members.push_back(a.key);
	}
	BattleEvents events(w);
	const BattleKey a{1,1}, b{2,1};
	w.rng_state = 0; // PCG's first fraction is exactly zero for this state.
	auto expected = w.rng_state;
	if (!events.ready() || events.fire(a,b,false) != BattleEvents::IGNORED ||
			w.rng_state != expected) return false;
	const auto before = w.next_projectile_id;
	if (BattleEvents::fraction(expected,w.rng_inc) != 0 ||
			events.fire(a,b,true) != BattleEvents::MISFIRE || w.rng_state != expected ||
			w.supplies != 3 || w.powder_spent || !w.projectiles.empty() ||
			w.next_projectile_id != before) return false;
	w.supplies = 0;
	w.combat.rain_misfire = 0;
	if (events.fire(a,b,true) != BattleEvents::IGNORED || w.rng_state != expected) return false;
	w.combat.rain_misfire = 0.25;
	unit.projectile = 2;
	return events.fire(a,b,true) == BattleEvents::IGNORED && w.rng_state == expected;
}

bool targeting_controls() {
	BattleState w;
	w.definitions.resize(2);
	w.actors.resize(3);
	BattleSquad enemy;
	enemy.key = {2, 1};
	enemy.members = {{2, 1}, {3, 1}};
	for (int i = 0; i < 3; ++i) {
		auto &actor = w.actors[i];
		actor.key = {i + 1, 1};
		actor.squad_id = i ? 2 : 1;
		actor.alive = true;
		actor.def_id = i ? 1 : 0;
	}
	auto &a = w.actors[0], &b = w.actors[1], &c = w.actors[2];
	a.position = Vec(90, 100);
	b.position = Vec(104, 100);
	c.position = Vec(70, 100);
	siege_shadow::Map map{};
	map.height = 20;
	map.x = 100;
	map.bounds = godot::Rect2(0, 0, 200, 200);
	map.front.push_back({0, 200, true, true, false, 100});
	map.opening = 50;
	const auto pick = [&](const BattleActor *current) {
		return focus_target(w, map, a, enemy, current, true, true);
	};
	if (focus_target(w, map, a, enemy, &b, true, false) != 2) return false;
	if (pick(&b) != 3 || pick(nullptr) != 3) return false;
	c.alive = false;
	if (pick(&b) != 2 || pick(nullptr) != 2) return false;
	map.front[0].open = true;
	if (pick(&c) != 2) return false;
	c.alive = true;
	if (pick(&c) != 3 || pick(nullptr) != 2) return false;
	b.z = 20;
	if (pick(&b) != 3) return false;
	map.front[0].open = false;
	w.definitions[0].tags = BattleEvents::RANGED;
	if (pick(&b) != 2) return false;
	b.z = 0;
	if (pick(&b) != 3) return false;
	w.definitions[1].tags = BattleEvents::FLYER;
	if (pick(&b) != 2) return false;

	BattleGrid grid;
	if (!grid.configure(map.bounds, 50)) return false;
	grid.insert_team(a.position, 0, 0);
	grid.insert_team(b.position, 1, 1);
	grid.insert_team(c.position, 2, 1);
	std::vector<size_t> slots;
	const auto collect = [&](const auto &bucket) {
		slots.insert(slots.end(), bucket.begin(), bucket.end());
	};
	grid.visit_buckets(a.position, 55, collect);
	if (slots != std::vector<size_t>{0, 2, 1}) return false;
	grid.move(a.position, b.position, 0);
	slots.clear();
	grid.visit_buckets(a.position, 55, collect);
	if (slots != std::vector<size_t>{2, 1, 0}) return false;
	slots.clear();
	grid.visit_buckets(a.position, 55, collect, 1);
	if (slots != std::vector<size_t>{2, 1}) return false;
	slots.clear();
	grid.visit_buckets(b.position, 1, collect, 0);
	if (slots != std::vector<size_t>{0}) return false;
	grid.move(b.position, b.position, 0);
	grid.move(b.position, a.position, 0);
	if (grid.query(a.position,55) != std::vector<size_t>{2,0,1} ||
			!grid.query(b.position,1,0).empty()) return false;
	grid.retire_team(0);
	grid.retire_team(2);
	if (!grid.query(a.position,55,0).empty() ||
			grid.query(a.position,55,1) != std::vector<size_t>{1} ||
			grid.query(a.position,55) != std::vector<size_t>{2,0,1}) return false;
	// Closed slabs keep endpoint and tangent hits in both directions.
	const godot::Rect2 box(100,100,10,10);
	map.solids = map.blocks = {box, godot::Rect2(10,100,10,10)};
	auto columns = map;
	columns.turrets.rebuild(map.solids,50);
	if (!columns.turrets.clear(40,70,8) || columns.turrets.clear(100,101,0) ||
			columns.turrets.clear(0,150,0) || columns.turrets.clear(28,50,8)) return false;
	for (int x = 0; x <= 150; ++x) {
		const Vec start(x,105);
		for (int step : {-50,-5,0,5,50}) {
			const Vec end(x+step,105);
			if (columns.slide(start,end,8) != map.slide(start,end,8) ||
					columns.detour(start,end,8) != map.detour(start,end,8)) return false;
		}
	}
	columns.turrets.rebuild({},50);
	if (!columns.turrets.clear(0,150,8)) return false;
	return map.entry(box,Vec(90,100),Vec(100,100)) == 1 &&
			map.entry(box,Vec(110,120),Vec(110,110)) == 1 &&
			map.entry(box,Vec(111,120),Vec(111,100)) < 0 &&
			map.entry(box,Vec(90,105),Vec(99,105)) < 0;
}

bool tactics_controls() {
	using E = BattleEvents;
	using namespace tactics;
	BattleSquad s, b;
	s.anchor = Vec(100,100);
	b.anchor = Vec(300,100);
	b.previous = Vec(303,100);
	b.members.resize(1);
	const auto thin = line_cost(1, b, E::INFANTRY);
	b.members.resize(8);
	if (line_cost(0,b,E::INFANTRY) != 70 || line_cost(1,b,E::INFANTRY) <= thin) return false;
	BattleTower tower{};
	tower.hp = 100;
	tower.reach = 250;
	tower.base_damage = 10;
	if (!tower_threat(1,tower)) return false;
	tower.masked = true;
	if (tower_threat(1,tower) || !tower_threat(0,tower)) return false;
	const auto rank = [&](int level, int wave, uint64_t own, uint64_t foe) {
		return matchup(level,wave,100,own,foe,s,b,s.anchor.distance_squared_to(b.anchor));
	};
	if (rank(0,1,E::BRACE,E::CAVALRY) != 1 ||
			rank(2,1,E::BRACE,E::CAVALRY) >= rank(1,1,E::BRACE,E::CAVALRY)) return false;
	b.previous = Vec(295,100);
	if (rank(2,1,E::BRACE,E::CAVALRY) != 1) return false;
	if (rank(1,1,E::CAVALRY,E::RANGED) >= 1 || rank(1,1,E::CAVALRY,E::RANGED|E::BRACE) != 1) return false;
	if (intercept(b,1).x <= b.anchor.x || intercept(b,2).x != b.anchor.x + 48) return false;
	b.wall_section = 1;
	if (rank(1,1,E::RANGED,E::RANGED) >= rank(1,2,E::RANGED,E::RANGED)) return false;
	b.wall_section = -1;
	b.spirit.role = BattleSpirit::MEDIC;
	if (rank(1,1,E::RANGED,E::INFANTRY) >= 1) return false;
	b.spirit.role = BattleSpirit::ORDINARY;
	b.spirit.resolve = 30;
	if (rank(1,2,E::INFANTRY,E::INFANTRY) >= rank(1,1,E::INFANTRY,E::INFANTRY)) return false;
	b.spirit.immune = true;
	if (rank(2,2,E::INFANTRY,E::INFANTRY) != 1) return false;
	b.anchor = Vec(190,100);
	if (rank(1,1,E::RANGED,E::INFANTRY) >= 1) return false;
	b.routed = true;
	if (rank(1,1,E::RANGED,E::INFANTRY) != 1) return false;
	const godot::Rect2 bounds(0,0,400,400);
	const auto turn = escape(Vec(380,100),Vec(1,0),bounds,8);
	if (!bounds.has_point(turn) || turn.y <= 100) return false;
	const Vec march(-100,0);
	if (!bypass(march,Vec(170,0),170*170) || bypass(march,Vec(169,0),169*169) ||
			bypass(march,Vec(-180,0),180*180) || bypass(march,Vec(0,180),180*180)) return false;
	if (!change_front(2,1,false,4) || change_front(2,1,true,4) || change_front(2,0,false,4) ||
			change_front(2,1,false,3) || change_front(1,1,false,4) || change_front(0,1,false,4)) return false;
	BattleSection gate{};
	gate.open_gate = true;
	gate.hp = 1;
	if (rush_reserve(2,80,gate)) return false;
	gate.hp = 0;
	if (!rush_reserve(2,80,gate) || rush_reserve(1,80,gate) || rush_reserve(0,80,gate) ||
			rush_reserve(2,81,gate) || rush_reserve(2,0,gate)) return false;
	BattleActor hurt;
	hurt.hp = 20;
	hurt.max_hp = 100;
	return shot_cost(2,100,hurt) == 68 && shot_cost(1,100,hurt) < 90 && shot_cost(0,100,hurt) == 100 &&
			shot_cost(2,25,hurt) > 22 && shot_cost(2,20,hurt) == 20;
}

int main() {
	if (!tactics_controls()) {
		std::cerr << "Tactics controls failed\n";
		return 1;
	}
	if (!targeting_controls()) {
		std::cerr << "Targeting controls failed\n";
		return 1;
	}
	if (!controls() || !chain_controls() || !bridge_controls() || !palisade_controls() || !hill_controls() || !well_controls() || !pier_controls() || !war_cry_controls() || !rain_controls()) {
		std::cerr << "Failure-mode controls failed\n";
		return 1;
	}
	Replay run;
	std::string line;
	bool done = false;
	try {
		while (std::getline(std::cin, line)) {
			if (line.rfind("B4 ", 0) != 0) continue;
			if (done) throw std::runtime_error("trailing records");
			done = run.read(line.substr(3));
		}
		if (!done || !run.cases || !run.checks || !run.events || !run.flights || !run.deaths || !run.crits ||
				!run.breaches || !run.captures || !run.traps || !run.engines || !run.towers || !run.pulses || !run.salvos || !run.work || !run.tower_calls || !run.advances) {
			throw std::runtime_error("incomplete recording or missing coverage");
		}
	} catch (const std::exception &e) {
		std::cerr << "case=" << run.cases << " seed=" << run.seed << " tick=" << run.w.tick
				  << " check=" << run.checks << "\n" << e.what() << "\n";
		return 1;
	}
	std::cout << "Exact parity: cases=" << run.cases << " checkpoints=" << run.checks
			  << " events=" << run.events << " launches=" << run.flights << " critical=" << run.crits
			  << " deaths=" << run.deaths << " landings=" << run.breaches << " traps=" << run.traps
			  << " fire-pulses=" << run.pulses << " incoming=" << run.salvos << " engine-work=" << run.work
			  << " tower-calls=" << run.tower_calls << " advances=" << run.advances << "\n";
}
