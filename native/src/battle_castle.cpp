#include "native_siege_session.h"
#include "battle_formation.hpp"
#include "battle_events.hpp"

#include <godot_cpp/variant/array.hpp>

#include <algorithm>
#include <cmath>

// CastleSiegeEvents (src/sim/campaign/castle_siege_events.gd): a campaign castle of rank 2.
// Its rolls hash the reference's arrays (hash([seed, day, tick, field, 424739])), so the
// same battle rolls the same events on both owners. The convoy is not combat: its riders
// get squad ids only at the well, as in the reference.

namespace blackday {
namespace {
using siege_shadow::vec;
constexpr int64_t CASTLE_HEAD = 25;
constexpr int64_t CASTLE_SPAWN = 18;
constexpr int64_t CAVALRY_COUNT = 2;
constexpr int64_t ROLL_SALT = 424739;
constexpr int64_t GOLD_SALT = 463193;

bool whole(double v, double low, double high) {
	return std::isfinite(v) && v == std::floor(v) && v >= low && v <= high;
}

int64_t posmod(int64_t value, int64_t span) {
	const auto r = value % span;
	return r < 0 ? r + span : r;
}

bool contains(const std::vector<int64_t> &ids, int64_t id) {
	return std::find(ids.begin(), ids.end(), id) != ids.end();
}
} // namespace

bool NativeSiegeSession::castle_events(int64_t generation, const F &definitions, const F &data) {
	auto &c = core_;
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || c.castle.enabled || !c.battlements.enabled) return BD_NO;
	return c.configure_castle(definitions, data);
}

// The escort opening rides on an ordinary defense day (not a raid, not the reserve task).
bool NativeSiegeSession::escort_opening(int64_t generation, const F &data) {
	auto &c = core_;
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || c.defense.raid || c.defense.reserve_task || c.convoy.enabled) return BD_NO;
	return c.configure_convoy(data);
}

// Header: [day, room, seed low, seed high, cavalry day, gold day, guard used, vassal period,
//  vassal chance, spacing, pace, gold period, gold chance, gold min, gold max, gold cap,
//  lost walls, hit towers, route points R, walls W, towers T, breaches B, hit towers H,
//  voice (1 when the battle talks; the owner reads its own talk state), reserved 0]; three spawns of CASTLE_SPAWN [morale, veteran, 12 drill,
//  4 voice]; then the well (2 points), its clearance, the courtyard, the guard's goal (rects),
//  the guard's two origins, R route points, W walls [section, id, x, y], T towers
//  [index, site, start hp, x, y], B breach ids and H tower sites.
bool NativeSiegeSession::Core::configure_castle(const F &defs, const F &data) {
	auto &e = castle;
	if (data.size() < CASTLE_HEAD) return BD_NO;
	for (int64_t j = 0; j < data.size(); ++j) if (!std::isfinite(data[j])) return BD_NO;
	const double *h = data.ptr();
	if (!whole(h[0], 1, 100) || !whole(h[1], 0, 1000) || !whole(h[2], 0, 4294967295.0) ||
			!whole(h[3], 0, 4294967295.0) || !whole(h[4], 0, h[0]) || !whole(h[5], 0, h[0]) ||
			!whole(h[6], 0, 1) || !whole(h[7], 1, 100000) || !whole(h[8], 0, 10000) ||
			!whole(h[9], 0, 100000) || !(h[10] > 0 && h[10] <= 1000) || !whole(h[11], 1, 100000) ||
			!whole(h[12], 0, 10000) || !whole(h[13], 0, 1000000) || !whole(h[14], h[13], 1000000) ||
			!whole(h[15], 0, 1000000) || !whole(h[16], 1, 512) || !whole(h[17], 1, 512) ||
			!whole(h[18], 2, 16) || !whole(h[19], 0, 1024) || !whole(h[20], 0, 1024) ||
			!whole(h[21], 0, 128) || !whole(h[22], 0, 128) || !whole(h[23], 0, 1) || h[24] != 0) return BD_NO;
	const auto route = int64_t(h[18]), walls = int64_t(h[19]), towers = int64_t(h[20]);
	const auto breaches = int64_t(h[21]), struck = int64_t(h[22]);
	const int64_t places = 2 * 2 + 3 * 4 + 2 * 2;
	if (data.size() != CASTLE_HEAD + 3 * CASTLE_SPAWN + places + route * 2 + walls * 4 + towers * 5 +
			breaches + struck) return BD_NO;
	const auto first = roster.size();
	if (!definitions(defs) || roster.size() != first + 3) return BD_NO;
	int64_t at = CASTLE_HEAD;
	CastleEvents::Spawn *spawns[3] = {&e.cavalry, &e.guard[0], &e.guard[1]};
	for (int k = 0; k < 3; ++k) {
		const double *v = data.ptr() + at;
		at += CASTLE_SPAWN;
		const auto type = first + size_t(k);
		const auto &d = roster[type];
		if (d.team != 0 || !whole(v[0], 0, 1000) || !whole(v[1], -100, 1000)) return BD_NO;
		for (int j = 2; j < 14; ++j) if (!whole(v[j], -100, 1000)) return BD_NO;
		if (v[6] > 100 || v[8] > 100 || v[13] > 100 || v[4] != double(d.guard)) return BD_NO;
		auto &s = *spawns[k];
		s.type = type;
		s.morale = int64_t(v[0]);
		s.veteran = int64_t(v[1]);
		s.drill = {int64_t(v[2]),int64_t(v[3]),int64_t(v[4]),int64_t(v[5]),int64_t(v[6]),int64_t(v[7]),
				int64_t(v[8]),int64_t(v[9]),int64_t(v[10]),int64_t(v[11]),int64_t(v[12]),int64_t(v[13])};
		if (talk.active() && (!whole(v[14], 0, double(talk.profiles.size()) - 1) || !whole(v[15], 0, 10) ||
				!whole(v[16], 0, 1) || !whole(v[17], 0, 1))) return BD_NO;
	}
	if (talk.active()) {
		if (talk.archetypes.size() != first) return BD_NO;
		for (int k = 0; k < 3; ++k) {
			const double *v = data.ptr() + CASTLE_HEAD + k * CASTLE_SPAWN + 14;
			auto &voice = talk.archetypes.emplace_back();
			voice.profile = voice.voice = int64_t(v[0]);
			voice.rank = int64_t(v[1]);
			voice.dread = v[2] != 0;
			voice.holds = v[3] != 0;
		}
	}
	auto point = [&](godot::Vector2 &out) {
		out = vec(data[at], data[at + 1]);
		at += 2;
		return map.bounds.has_point(out);
	};
	auto rect = [&](godot::Rect2 &out, bool empty) {
		out = siege_shadow::rect(data[at], data[at + 1], data[at + 2], data[at + 3]);
		const bool sized = data[at + 2] > 0 && data[at + 3] > 0;
		at += 4;
		return (empty && data[at - 2] == 0 && data[at - 1] == 0) || (sized && map.bounds.encloses(out));
	};
	if (!point(e.well[0]) || !point(e.well[1]) || !rect(e.well_clear, true) ||
			!rect(e.courtyard, false) || !rect(e.goal, false) || !point(e.origin[0]) ||
			!point(e.origin[1])) return BD_NO;
	// The convoy is not combat: CastleSiegeEvents._route rides around the fortress and may
	// leave the field (north of the postern), but never far.
	e.route.clear();
	const auto around = map.bounds.grow(1000);
	for (int64_t j = 0; j < route; ++j, at += 2) {
		const auto p = vec(data[at], data[at + 1]);
		if (!around.has_point(p)) return BD_NO;
		e.route.push_back(p);
	}
	if (!e.route.back().is_equal_approx(e.well[0])) return BD_NO;
	e.walls.clear();
	for (int64_t j = 0; j < walls; ++j, at += 4) {
		const double *v = data.ptr() + at;
		if (!whole(v[0], 0, double(w.sections.size()) - 1) || !whole(v[1], 0, 512)) return BD_NO;
		const auto target = vec(v[2], v[3]);
		if (!map.bounds.has_point(target)) return BD_NO;
		e.walls.push_back({int64_t(v[0]), int64_t(v[1]), target});
	}
	e.towers.clear();
	for (int64_t j = 0; j < towers; ++j, at += 5) {
		const double *v = data.ptr() + at;
		if (!whole(v[0], 0, double(w.towers.size()) - 1) || !whole(v[1], -10000, 30000) ||
				!whole(v[2], 1, 1000000)) return BD_NO;
		const auto target = vec(v[3], v[4]);
		if (!map.bounds.has_point(target) || w.towers[size_t(v[0])].hp != int64_t(v[2])) return BD_NO;
		e.towers.push_back({size_t(v[0]), int64_t(v[1]), int64_t(v[2]), target});
	}
	e.breaches.clear();
	e.hit_towers.clear();
	for (int64_t j = 0; j < breaches; ++j) {
		const auto id = data[at++];
		if (!whole(id, 0, 512) || contains(e.breaches, int64_t(id))) return BD_NO;
		e.breaches.push_back(int64_t(id));
	}
	for (int64_t j = 0; j < struck; ++j) {
		const auto site = data[at++];
		if (!whole(site, -10000, 30000) || contains(e.hit_towers, int64_t(site))) return BD_NO;
		e.hit_towers.push_back(int64_t(site));
	}
	e.day = int64_t(h[0]);
	e.room = int64_t(h[1]);
	e.seed = int64_t(uint64_t(h[2]) | (uint64_t(h[3]) << 32));
	e.cavalry_day = int64_t(h[4]);
	e.gold_day = int64_t(h[5]);
	e.guard_used = h[6] != 0;
	e.vassal_period = int64_t(h[7]);
	e.vassal_chance = int64_t(h[8]);
	e.spacing = int64_t(h[9]);
	e.pace = h[10];
	e.gold_period = int64_t(h[11]);
	e.gold_chance = int64_t(h[12]);
	e.gold_min = int64_t(h[13]);
	e.gold_max = int64_t(h[14]);
	e.gold_cap = int64_t(h[15]);
	e.lost_walls = int64_t(h[16]);
	e.hit_towers_needed = int64_t(h[17]);
	e.cavalry_ids.clear();
	e.guard_ids.clear();
	e.corruption_gold = e.roll_start = e.pending = e.guard_next = 0;
	e.guard_target = vec(INFINITY, INFINITY);
	e.enabled = true;
	return true;
}

// CastleSiegeEvents._roll: posmod(hash([seed, day, tick, field, 424739]), 10000) < chance.
bool NativeSiegeSession::Core::castle_roll(int64_t field, int64_t chance) const {
	godot::Array key;
	key.append(castle.seed);
	key.append(castle.day);
	key.append(w.tick);
	key.append(field);
	key.append(ROLL_SALT);
	return posmod(int64_t(key.hash()), 10000) < chance;
}

// CastleSiegeEvents.convoy_point: a fixed-tick walk along the route, INF before departure
// and for riders already mustered.
godot::Vector2 NativeSiegeSession::Core::castle_convoy(int64_t ordinal, int64_t tick) const {
	const auto &e = castle;
	if (e.roll_start <= 0 || ordinal < CAVALRY_COUNT - e.pending || ordinal >= CAVALRY_COUNT)
		return vec(INFINITY, INFINITY);
	const auto elapsed = tick - e.roll_start - ordinal * e.spacing;
	if (elapsed < 0) return vec(INFINITY, INFINITY);
	double distance = double(elapsed) * e.pace;
	for (size_t leg = 1; leg < e.route.size(); ++leg) {
		const double span = e.route[leg - 1].distance_to(e.route[leg]);
		if (distance < span) return e.route[leg - 1].lerp(e.route[leg], real_t(distance / span));
		distance -= span;
	}
	return e.route.back();
}

// DefenderGround.muster, then the spawn with its garrison drill. [param landed] is false when
// no formation fits yet: the reference waits and tries again.
bool NativeSiegeSession::Core::castle_muster(const CastleEvents::Spawn &spawn, godot::Vector2 desired,
		godot::Rect2 keep_clear, godot::Vector2 facing, godot::Rect2 courtyard, bool &landed) {
	landed = false;
	const auto &def = roster[spawn.type];
	if (int64_t(w.actors.size()) + def.size > MAX_ACTORS) return true; // a full field: they wait
	formation::Landing q;
	q.courtyard = courtyard;
	q.inside = map.west;
	q.keep_clear = keep_clear;
	q.radius = def.radius;
	q.preferred = q.old_anchor = desired;
	BattleSquad shape;
	shape.anchor = desired;
	shape.facing = vec(1, 0);
	const auto files = size_t((def.size + def.ranks - 1) / def.ranks);
	for (size_t n = 0; n < size_t(def.size); ++n) q.original_slots.push_back(slot(shape, def, files, n));
	auto clear = [&](godot::Vector2 at) {
		if (!defense.clear(at, def.radius)) return false;
		for (const auto j : bodies.query(at, def.radius + max_body_radius)) {
			const auto &body = w.actors[j];
			if (!body.alive || body.z > 0) continue;
			const auto gap = def.radius + body.radius;
			if (at.distance_squared_to(body.position) < gap * gap) return false;
		}
		return true;
	};
	godot::Vector2 at;
	if (!formation::landing(q, map, clear, at)) return true;
	if (!enlist(spawn.type, at, def.size, facing) || !talk.enlist(w, spawn.type)) return BD_NO;
	auto &s = w.squads.back();
	s.spirit.initial = def.size;
	s.spirit.baseline = spawn.morale;
	s.veteran_resolve = spawn.veteran;
	s.drill = spawn.drill;
	landed = true;
	return true;
}

// CastleSiegeEvents.step, during the assault only.
bool NativeSiegeSession::Core::castle_step() {
	auto &e = castle;
	if (!e.enabled || winner >= 0) return true;
	auto notice = [&](BattleNotice::Kind kind, int64_t value) {
		++w.notice_count;
		if (w.publish) w.pending_notices.push_back({w.events.size(), {kind, value}});
		if (w.notices.size() >= 6) w.notices.erase(w.notices.begin());
		w.notices.push_back({kind, value});
	};
	// A night's paid hires (RaidHireCommand) share the barracks room with the vassal's riders.
	auto &hires = raid_hire_state;
	if (e.cavalry_day != e.day && e.room - int64_t(hires.hired.size()) >= CAVALRY_COUNT &&
			w.tick % e.vassal_period == 0 && castle_roll(1, e.vassal_chance)) {
		e.cavalry_day = e.day;
		e.roll_start = w.tick;
		e.pending = CAVALRY_COUNT;
		hires.room = std::min(hires.room, e.room - CAVALRY_COUNT);
		notice(BattleNotice::CASTLE_VASSAL, -1);
	}
	if (e.gold_day != e.day && w.tick % e.gold_period == 0 && castle_roll(2, e.gold_chance)) {
		e.gold_day = e.day;
		godot::Array key;
		key.append(e.seed);
		key.append(e.day);
		key.append(GOLD_SALT);
		const auto span = std::max<int64_t>(1, e.gold_max - e.gold_min + 1);
		const auto amount = e.gold_min + posmod(int64_t(key.hash()), span);
		e.corruption_gold = std::min(amount, e.gold_cap);
		// BattleSupplies.starting_gold: the purse of a night's hires grows with the find.
		hires.budget += e.corruption_gold;
		notice(BattleNotice::CASTLE_GOLD, e.corruption_gold);
	}
	if (e.pending > 0 && w.tick % 5 == 0) {
		const auto ordinal = CAVALRY_COUNT - e.pending;
		const auto at = castle_convoy(ordinal, w.tick);
		if (std::isfinite(at.x) && at.is_equal_approx(e.well[0])) {
			bool landed = false;
			if (!castle_muster(e.cavalry, e.well[size_t(ordinal)], e.well_clear, vec(1, 0), e.courtyard, landed)) return BD_NO;
			if (landed) {
				// SimSquad.Stance.HOLD_GROUND: the owner's default stance (Orders.stance 2).
				e.cavalry_ids.push_back(w.squads.back().key.id);
				--e.pending;
				if (!e.pending) notice(BattleNotice::CASTLE_CAVALRY, -1);
			}
		}
	}
	if (!e.guard_used) {
		for (const auto &wall : e.walls) {
			if (w.sections[size_t(wall.section)].hp != 0 || contains(e.breaches, wall.id)) continue;
			e.breaches.push_back(wall.id);
			e.guard_target = wall.target;
		}
		for (const auto &tower : e.towers) {
			if (w.towers[tower.index].hp >= tower.start || contains(e.hit_towers, tower.site)) continue;
			e.hit_towers.push_back(tower.site);
			e.guard_target = tower.target;
		}
		if (int64_t(e.breaches.size()) >= e.lost_walls || int64_t(e.hit_towers.size()) >= e.hit_towers_needed) {
			e.guard_used = true;
			e.guard_next = 2;
			notice(BattleNotice::CASTLE_GUARD, -1);
		}
	}
	while (e.guard_next > 0 && w.tick % 5 == 0) {
		const auto index = size_t(2 - e.guard_next);
		bool landed = false;
		if (!castle_muster(e.guard[index], e.origin[index], godot::Rect2(), vec(1, 0), e.courtyard, landed)) return BD_NO;
		if (!landed) break;
		const size_t i = w.squads.size() - 1;
		auto &s = w.squads[i];
		s.spirit.immune = true;
		s.spirit.resolve = 0;
		orders[i].stance = 1;  // SimSquad's own: defensive, not nailed to the spot
		e.guard_ids.push_back(s.key.id);
		if (std::isfinite(e.guard_target.x)) {
			const auto point = e.guard_target.clamp(e.goal.position, e.goal.get_end());
			const auto facing = s.anchor.is_equal_approx(point) ? vec(1, 0) : s.anchor.direction_to(point);
			start_order(i, Intent{point, facing, -1, true});
		}
		--e.guard_next;
	}
	return true;
}
// The receipt's and the display's view: [cavalry day, gold day, guard used, recovered gold,
// riders still on the road, convoy start, guards still to come, then counted lists of the
// breaches, the struck tower sites, the cavalry squads and the guard squads].
NativeSiegeSession::I NativeSiegeSession::Core::castle_record() const {
	const auto &e = castle;
	I out;
	for (int64_t v : {e.cavalry_day, e.gold_day, int64_t(e.guard_used), e.corruption_gold, e.pending,
			e.roll_start, e.guard_next}) out.append(v);
	for (const auto *list : {&e.breaches, &e.hit_towers, &e.cavalry_ids, &e.guard_ids}) {
		out.append(int64_t(list->size()));
		for (const auto v : *list) out.append(v);
	}
	return out;
}
} // namespace blackday
