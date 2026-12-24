#include "native_siege_session.h"
#include "battle_march.hpp"

namespace blackday {
namespace {
using siege_shadow::vec;
using Tower = BattleTower;
enum Field { SITE, SECTION, HEALTH, X, Y, WOOD, MODE, ROTATE, GUN, SECTOR, BASE_DAMAGE,
	DAMAGE, PERIOD, POWDER, SHOCK, LOOK, AIM, REACH, SPLASH, PIERCE, ARC, OUT_X, OUT_Y,
	FACE_X, FACE_Y, FACTOR, MAX_HP, FOOTING, BONUSES, ROW };
constexpr int64_t TRAP_ROW = 11;
constexpr size_t MAX_TOWERS = 1024, MAX_TRAPS = 1024;
constexpr int64_t FIELD_TRAP = 100000;

bool index_in(double v, size_t count) {
	return v >= 0 && v < double(count) && v == std::floor(v);
}
} // namespace

bool NativeSiegeSession::Core::emplacements(const F &data) {
	if (data.size() < 20 || data.size() > 1000000) return BD_NO;
	for (int64_t i = 0; i < data.size(); ++i) {
		if (!(std::abs(data[i]) <= 4294967295.0)) return BD_NO;
	}
	for (int i = 0; i < 20; ++i) if (std::abs(data[i]) > 100000) return BD_NO;
	auto &r = w.siege_rules;
	r.arcane_ward = data[0];
	r.crack_chance = data[1];
	r.crack_share = data[2];
	r.frost_slow = data[3];
	r.frost_ticks = int64_t(data[4]);
	r.frost_shatter = data[5];
	r.tower_rate = int64_t(data[6]);
	r.tower_boost = int64_t(data[7]);
	r.tower_miss = int64_t(data[8]);
	r.jam_chance = data[9];
	r.skewer_length = data[10];
	r.skewer_width = data[11];
	r.engine_pace = data[12];
	countermine = data[13];
	watch_aura = data[14];
	watch = vec(data[15], data[16]);
	w.combat.tower_repair_lock = int64_t(data[17]);
	r.ram_bonus = data[18];
	if (!index_in(data[19], MAX_TOWERS + 1) || r.ram_bonus < 0 || r.ram_bonus > 1 || r.tower_rate <= -100 || r.tower_boost < -100 ||
			r.tower_boost > 1000 || r.crack_share < 0 || r.crack_share > 10 || r.frost_shatter < 0 ||
			r.frost_shatter > 10 || countermine < 0 || countermine > 100 || watch.x < 0 || watch.x > 10 ||
			watch.y < 0 || watch.y > 10 || r.engine_pace <= 0 || r.engine_pace > 10) return BD_NO;
	int64_t cursor = 20;
	for (int64_t i = 0; i < int64_t(data[19]); ++i) {
		if (cursor + ROW > data.size()) return BD_NO;
		const auto *p = data.ptr() + cursor;
		for (int j = 0; j < ROW; ++j) if (j != LOOK && std::abs(p[j]) > 100000) return BD_NO;
		// A tower on open ground has a negative site and a footing instead of a wall.
		const bool built = p[SITE] < 0;
		if (!index_in(p[SECTION], w.sections.size()) || !index_in(std::abs(p[SITE]), 100001) ||
				built != (p[FOOTING] > 0) || p[FOOTING] < 0 || p[FOOTING] > 400 ||
				!index_in(p[MODE], Tower::REPAIR + 1) || (int(p[MODE]) == Tower::SUPPORT && p[HEALTH] > 0) ||
				p[HEALTH] < 0 || p[MAX_HP] < 1 || p[MAX_HP] < p[HEALTH] || p[PERIOD] < 1 || p[POWDER] < 0 ||
				p[FACTOR] < 0 || p[FACTOR] > 10 || p[PIERCE] < 0 || p[PIERCE] > 1 ||
				p[REACH] <= 0 || !index_in(p[BONUSES], 25)) return BD_NO;
		const auto site = int64_t(p[SITE]);
		for (const auto &old : w.towers) if (old.key.id == site) return BD_NO;
		auto &t = w.towers.emplace_back();
		t.key = {site, w.generation};
		t.section = int64_t(p[SECTION]);
		t.hp = int64_t(p[HEALTH]);
		t.position = vec(p[X], p[Y]);
		t.on_field = t.built = built;
		t.footing = p[FOOTING];
		if (built && !map.bounds.encloses(t.ground())) return BD_NO;
		t.wood = p[WOOD] != 0;
		t.mode = Tower::Mode(int(p[MODE]));
		t.rotating = p[ROTATE] != 0;
		t.gun = p[GUN] != 0;
		t.sector = p[SECTOR] != 0;
		t.base_damage = int64_t(p[BASE_DAMAGE]);
		t.damage = int64_t(p[DAMAGE]);
		t.period = int64_t(p[PERIOD]);
		t.powder = int64_t(p[POWDER]);
		t.shock = int64_t(p[SHOCK]);
		t.look = int64_t(p[LOOK]);
		t.aim = int64_t(p[AIM]);
		t.reach = p[REACH];
		t.splash = p[SPLASH];
		t.pierce = p[PIERCE];
		t.arc_cos = p[ARC];
		t.outward = vec(p[OUT_X], p[OUT_Y]);
		t.facing = vec(p[FACE_X], p[FACE_Y]);
		t.engine_factor = p[FACTOR];
		t.max_hp = int64_t(p[MAX_HP]);
		cursor += ROW;
		for (int j = 0; j < int(p[BONUSES]); ++j) {
			if (cursor + 2 > data.size() || !index_in(data[cursor], 24) ||
					data[cursor + 1] < 0 || data[cursor + 1] > 10) return BD_NO;
			const auto tag = int(data[cursor]);
			t.bonus_vs.push_back({uint64_t(1) << tag, data[cursor + 1]});
			if (tag == 23) t.engine_bonus = data[cursor + 1];
			cursor += 2;
		}
	}
	return hardware(data, cursor);
}

bool NativeSiegeSession::Core::decode_machine(BattleMachine &m, const double *p) const {
	using M = BattleMachine;
	for (int j = 0; j < 17; ++j) if (!(std::abs(p[j]) <= (j == 7 ? 4294967295.0 : 100000.0))) return BD_NO;
	if (!index_in(p[1], w.sections.size()) || !index_in(p[8], M::CAMP) || p[4] < 1 ||
			p[5] < 0 || p[5] > 10 || p[9] < 0 || p[10] < 0 || p[11] < 0 || p[12] < 1 ||
			p[13] <= 0 || p[14] < 0 || p[16] <= 0 || p[16] > 10) return BD_NO;
	m.key = {int64_t(p[0]), w.generation};
	m.target_section = int64_t(p[1]);
	m.position = vec(p[2], p[3]);
	if (!map.bounds.has_point(m.position) || p[2] < map.x + map.half) return BD_NO;
	m.hp = int64_t(p[4]);
	m.cover = p[5];
	m.wood = p[6] != 0;
	m.look = int64_t(p[7]);
	m.action = M::Action(int(p[8]));
	m.damage = int64_t(p[9]);
	m.tower_damage = int64_t(p[10]);
	m.flight = int64_t(p[11]);
	m.period = int64_t(p[12]);
	m.speed = p[13];
	m.reach = p[14];
	m.march_x = p[15];
	m.march_speed = p[16];
	return true;
}

bool NativeSiegeSession::Core::hardware(const F &data, int64_t cursor) {
	if (cursor + 6 > data.size()) return BD_NO;
	auto &r = w.siege_rules;
	r.engine_rate = int64_t(data[cursor++]);
	r.engine_aim_reach = data[cursor++];
	r.engine_aim_moves = int64_t(data[cursor++]);
	troop_factor = data[cursor++];
	arrow_travel = data[cursor++];
	if (troop_factor <= 0 || troop_factor > 10 || arrow_travel < 1 || arrow_travel > 100000 ||
			r.engine_rate <= -100 || r.engine_rate > 1000 || r.engine_aim_reach <= 0 ||
			r.engine_aim_reach > 10 || !index_in(data[cursor], MAX_MACHINES + 1)) return BD_NO;
	const auto n = int64_t(data[cursor++]);
	if (cursor + n * 17 + 4 > data.size()) return BD_NO;
	for (int64_t i = 0; i < n; ++i, cursor += 17) {
		if (!decode_machine(w.machines.emplace_back(), data.ptr() + cursor)) return BD_NO;
	}
	w.combat.sapper_factor = data[cursor++];
	w.combat.mine_crowd = data[cursor++];
	w.combat.mine_cost = int64_t(data[cursor++]);
	if (!index_in(data[cursor], MAX_TRAPS + 1)) return BD_NO;
	const auto count = int64_t(data[cursor++]);
	if (cursor + count * TRAP_ROW != data.size()) return BD_NO;
	for (int64_t i = 0; i < count; ++i, cursor += TRAP_ROW) {
		const auto *p = data.ptr() + cursor;
		for (int j = 0; j < TRAP_ROW; ++j) if (std::abs(p[j]) > 200000) return BD_NO;
		const bool field = p[0] >= FIELD_TRAP;
		if (!index_in(field ? p[0] - FIELD_TRAP : p[0], field ? MAX_TRAPS : w.sections.size()) ||
				!index_in(p[10], w.sections.size()) || (!field && p[10] != p[0]) || !index_in(p[2], BattleTrap::CALTROPS + 1) ||
				p[1] < 1 || p[5] <= 0 || p[6] < 0 || p[7] < 0 || p[8] < 0) return BD_NO;
		for (const auto &other : w.traps) if (other.key.id == int64_t(p[0])) return BD_NO;
		auto &t = w.traps.emplace_back();
		t.key = {int64_t(p[0]), w.generation};
		t.hp = int64_t(p[1]);
		t.field = field;
		t.section = int64_t(p[10]);
		t.mode = BattleTrap::Mode(int(p[2]));
		t.position = vec(p[3], p[4]);
		t.reach = p[5];
		t.speed = p[6];
		t.period = int64_t(p[7]);
		t.damage = int64_t(p[8]);
		t.wood = p[9] != 0;
	}
	return true;
}

// Squad phase, before the cooldown debit or soldier attacks. Last equally
// near machine wins here, unlike nearest enemy soldier (lower unit id).
void NativeSiegeSession::Core::idle_engine_fire(size_t i) {
	if (w.machines.empty()) return;
	const auto &o = orders[i];
	const auto &s = w.squads[i];
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto &d = w.definitions[a.def_id];
	if (s.team || o.hold_fire || o.target >= 0 || !(d.tags & BattleEvents::RANGED)) return;
	const double reach = d.reach + (s.wall_section >= 0 ? wall_reach : 0.0) + a.radius + 12;
	double nearest = reach;
	const BattleMachine *target = nullptr;
	for (const auto &m : w.machines) {
		if (m.phase >= BattleMachine::SPENT || m.action == BattleMachine::CAMP) continue;
		// SiegeMachine.carried: a ladder on its crew's shoulders cannot be hit yet.
		if (m.phase == BattleMachine::APPROACH && m.bearers >= 0) continue;
		const double gap = s.anchor.distance_to(m.position);
		if (gap > nearest) continue;
		target = &m;
		nearest = gap;
	}
	if (target) shoot_engine(i,target,reach);
}

void NativeSiegeSession::Core::shoot_engine(size_t i, const BattleMachine *target, double reach) {
	const auto &o = orders[i];
	const auto &s = w.squads[i];
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto &d = w.definitions[a.def_id];
	auto ready = [&](const BattleActor &u) {
		return !u.withdrawing && !u.cooldown_ticks && u.position.distance_to(target->position) <= reach &&
				!map.blocked(u.position, target->position, u.z);
	};
	if (o.volley) for (const auto &key : s.members) {
		const auto &u = w.actors[size_t(key.id - 1)];
		if (u.alive && !ready(u)) return;
	}
	for (const auto &key : s.members) {
		auto &u = w.actors[size_t(key.id - 1)];
		if (!u.alive || !ready(u)) continue;
		if (!BattleEvents(w).pay_shot(u)) continue;
		const double delay = std::ceil(double(u.position.distance_to(target->position)) / arrow_travel * 20);
		u.cooldown_ticks = d.attack_interval;
		auto &shot = w.salvos.emplace_back();
		shot.kind = BattleSalvo::MACHINE;
		shot.origin = u.position;
		shot.point = target->position;
		shot.target = target->key;
		shot.start = w.tick;
		shot.due = w.tick + std::max<int64_t>(1, int64_t(delay));
		// Troop fire from horseback takes the same modifier as a melee
		// strike on an expedition engine, not the bonus of a foot shooter.
		const double factor = (expedition.enabled && (d.tags & BattleEvents::CAVALRY)) ?
				expedition.melee_factor : troop_factor;
		int64_t damage = std::max<int64_t>(1, int64_t(std::round(double(d.damage) * factor)));
		// BowSchool.engine_damage: the school's shot bonus counts against engines too.
		if (s.drill.shot_percent) damage = int64_t(std::round(double(damage * (100 + s.drill.shot_percent)) / 100.0));
		if (s.drill.engine_percent) damage = int64_t(std::round(double(damage * (100 + s.drill.engine_percent)) / 100.0));
		if (s.officer_engine) damage = int64_t(std::round(double(damage)*(1.0+double(s.officer_engine)/100.0)));
		shot.damage = std::max<int64_t>(1, damage);
		shot.arrow = d.projectile == 1;
		shot.elevation = u.z;
		blow(u, target->position);
	}
}

bool NativeSiegeSession::Core::warfare() {
	if (map.west && !defense.active) return corner_fire();
	if (w.towers.empty() && w.salvos.empty() && w.machines.empty() && w.traps.empty()) return true;
	BattleEvents combat(w);
	BattleStructures structures(combat);
	BattleFire fire(structures);
	BattleSiege siege(fire);
	auto damage = [&](BattleKey key, int64_t amount) { return wall_damage(key, amount); };
	std::function<bool(godot::Vector2, int64_t)> batter;
	if (!ramparts.walls.empty())
		batter = [&](godot::Vector2 at, int64_t blow) { return strike_field_wall(at,18+12,blow) > 0; };
	BattleMarch column(siege, map, defense.active ? &danger : nullptr, std::move(batter));
	for (auto &m : w.machines) {
		if (defense.active && m.bearers >= 0 && carried(m)) continue;
		if (!column.advance(m, damage) || w.aborted) return BD_NO;
		// The next engine in the same tick must see this new gap.
		if (column.removed_turret() && !turret_obstacles(false)) return BD_NO;
	}
	const auto cap = [](const Tower &t) { return t.max_hp; };
	for (auto &t : w.towers) {
		if (t.hp <= 0 || (t.on_field ? !t.built : w.sections[size_t(t.section)].captured)) continue;
		t.spotting_power = t.spotting_reach = 0;
		for (const auto &other : w.towers) {
			if (&t == &other || other.on_field || other.hp <= 0 || other.mode != Tower::WATCH ||
					w.sections[size_t(other.section)].captured) continue;
			if (t.built ? double(other.position.distance_to(t.position)) > watch_aura :
					double(std::abs(other.key.id - t.key.id)) > watch_aura) continue;
			t.spotting_power = watch.x;
			t.spotting_reach = watch.y;
			break;
		}
		// No campaign smithy in a fresh standalone siege.
		if (t.mode >= Tower::WATCH) {
			if (!siege.support(t, countermine, false, cap, [](const BattleSection &) { return false; })) return BD_NO;
		} else if (!siege.update_tower(t, map,w.combat.rain_misfire)) return BD_NO;
	}
	// SiegeThreats.screens_ram: a living shield squad within 110 px covers a ram.
	auto screen = [&](const BattleMachine &m) {
		if (!defense.active || m.action != BattleMachine::RAM) return false;
		for (const auto &s : w.squads) {
			if (s.team != 1 || s.routed || s.members.empty()) continue;
			const auto &body = w.actors[size_t(s.members.front().id-1)];
			if (!(w.definitions[size_t(body.def_id)].tags & BattleEvents::SHIELD)) continue;
			if (s.anchor.distance_squared_to(m.position) <= real_t(110.0*110.0)) return true;
		}
		return false;
	};
	if (!siege.resolve(map, damage, screen)) return BD_NO;
	if (turrets.count ? (!turret_obstacles(false) || !turret_fire()) : !map.solids.empty() && !turret_obstacles(false)) return BD_NO;
	auto ignite = [&](BattleState &, godot::Vector2 point, double reach) { return fire.ignite(point, reach); };
	for (auto &t : w.traps) {
		const auto &nearby = bodies.query(t.position, t.reach);
		if (structures.trigger(t, nearby, defense.sortie.winter || defense.snowbound || defense.hearth, ignite) == BattleEvents::INVALID) return BD_NO;
	}
	return true;
}
} // namespace blackday
