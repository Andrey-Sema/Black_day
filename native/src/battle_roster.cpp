#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"

#include <algorithm>
#include <cmath>

namespace blackday {
namespace {
using siege_shadow::vec;

// Versioned cold-start payload, not a mutable mirror or a second event stream.
// Each squad is followed by its ordered reservations and actual living members.
enum DeploymentField {
	SQUAD_ID, FACE_X, FACE_Y, STANCE, WALL, PIECES, CAP, SPACING, BONUS_REACH,
	MORALE, RESOLVE, DAMAGE, FLAT, GUARD, ARMOR, AIM, CRIT, POWDER, SCHOOL,
	SHOT, KILL, EXTRA, WARD, HERO_BONUS, VETERAN, STEADY, GRADE, GRADE_SUPPORT, AURA,
	AURA_REACH, DEPLOYMENT, HERO_VEST_ARMOR = DEPLOYMENT, VEST_DEPLOYMENT
};
enum SoldierField { ACTOR_ID, POS_X, POS_Y, ELEVATION, HP, MAX_HP, SOLDIER };

bool finite_packet(const godot::PackedFloat64Array &data) {
	for (int64_t i = 0; i < data.size(); ++i) if (!(std::abs(data[i]) <= 1000000)) return BD_NO; // field wall modules count from 100000
	return true;
}

// The first occupied piece need not have the lowest index. Do not find a new
// place: which contiguous window was taken is part of the replay.
bool load_modules(const double *ids, size_t count, size_t members, BattleSquad &s,
		const BattleState &state, const siege_shadow::Map &map, std::vector<size_t> &reserved,
		const std::vector<int64_t> &claimed_seats) {
	const bool shared = s.shared_wall_slots;
	if (s.team != 0 || map.back.empty() || count == 0 ||
			(shared ? count * 4 < members : count != std::max<size_t>(2, (members + 3) / 4)) ||
			ids[0] != double(s.wall_section) || size_t(s.wall_section) >= state.sections.size()) return BD_NO;
	const auto side = curtain::run(map, size_t(s.wall_section));
	if (s.facing != curtain::outward(map, side)) return BD_NO;
	for (size_t i = 0; i < count; ++i) {
		if (ids[i] < 0 || ids[i] >= double(state.sections.size()) || ids[i] != std::floor(ids[i])) return BD_NO;
		const auto id = size_t(ids[i]);
		const auto &piece = state.sections[id];
		if (curtain::run(map, id) != side || piece.flammable_gate || piece.hp <= 0 ||
				piece.captured || piece.built_over()) return BD_NO;
		if (std::find(s.wall_modules.begin(),s.wall_modules.end(),int64_t(id)) != s.wall_modules.end()) return BD_NO;
		for (auto taken : reserved) {
			if (taken == id || (!shared && curtain::corner_overlap(map, piece, state.sections[taken]))) return BD_NO;
		}
		if (!shared) {
			for (auto seat : claimed_seats) {
				const auto taken = size_t(seat / 4);
				if (taken == id || curtain::corner_overlap(map,piece,state.sections[taken])) return BD_NO;
			}
			reserved.push_back(id);
		}
		s.wall_modules.push_back(int64_t(id));
	}
	const auto endpoints = std::minmax_element(s.wall_modules.begin(), s.wall_modules.end());
	if (!shared) return *endpoints.second - *endpoints.first + 1 == int64_t(count);
	for (auto index = *endpoints.first; index <= *endpoints.second; ++index) {
		const auto &piece = state.sections[size_t(index)];
		if (curtain::run(map,size_t(index)) != side || piece.flammable_gate || piece.hp <= 0 ||
				piece.captured || piece.tower_bonus) return BD_NO;
	}
	return true;
}

bool reserve_seat(int64_t seat, const BattleState &state, const siege_shadow::Map &map,
		const std::vector<size_t> &reserved, std::vector<int64_t> &claimed_seats) {
	const auto id = size_t(seat / 4);
	const auto run = curtain::run(map,id);
	const auto spot = curtain::slot(map,state.sections[id],int(seat % 4));
	for (auto old : claimed_seats) {
		const auto part = size_t(old / 4);
		if (seat == old ||
				(curtain::run(map,part) != run &&
					spot.distance_squared_to(curtain::slot(map,state.sections[part],int(old % 4))) < 900))
			return BD_NO;
	}
	for (auto part : reserved) {
		if (part == id) return BD_NO;
		if (curtain::run(map,part) == run) continue;
		for (int i = 0; i < 4; ++i)
			if (spot.distance_squared_to(curtain::slot(map,state.sections[part],i)) < 900) return BD_NO;
	}
	claimed_seats.push_back(seat);
	return true;
}
} // namespace

// bootstrap builds a disposable Core. Publish it only after the entire world,
// including the spellbook, director, fort and restore_roster, has validated.
bool NativeSiegeSession::Core::import_roster(const F &actors, const F &initial) {
	if (actors.is_empty() || actors.size() % 4 || actors.size() > 4 * MAX_ACTORS ||
			initial.size() < 3 || initial.size() > 100000 ||
			(initial[0] != ROSTER_ORDINARY && initial[0] != ROSTER_DEFENSE_VEST && initial[0] != ROSTER_EXPEDITION_VEST) ||
			initial[1] != double(actors.size() / 4) || initial[2] < 1 || initial[2] > MAX_ACTORS ||
			!finite_packet(actors) || !finite_packet(initial)) return BD_NO;
	std::vector<size_t> reserved;
	std::vector<int64_t> claimed_seats;
	const bool expedition_vest = initial[0] == ROSTER_EXPEDITION_VEST;
	const bool vest_wire = initial[0] == ROSTER_DEFENSE_VEST || expedition_vest;
	const int fields = vest_wire ? VEST_DEPLOYMENT : DEPLOYMENT;
	if (initial[0] == ROSTER_DEFENSE_VEST && (!defense.active || !defense.town)) return BD_NO;
	if (expedition_vest && (defense.active || map.west)) return BD_NO;
	bool vest_found = false;
	int teams = 0;
	int64_t at = 3;
	for (int64_t i = 0; i < actors.size(); i += 4) {
		const auto *record = actors.ptr() + i;
		if (record[0] < 0 || record[0] != std::floor(record[0]) || size_t(record[0]) >= roster.size() ||
				at + fields > initial.size()) return BD_NO;
		const auto type = size_t(record[0]);
		const auto &d = roster[type];
		const auto count = int64_t(record[3]);
		const auto anchor = vec(record[1],record[2]);
		if (!map.bounds.has_point(anchor) || count <= 0 || count > d.size || double(count) != record[3] ||
				int64_t(w.actors.size()) + count > MAX_ACTORS) return BD_NO;
		const auto *row = initial.ptr() + at;
		at += fields;
		for (int k = 0; k < fields; ++k) {
			if (k != FACE_X && k != FACE_Y && k != SPACING && k != BONUS_REACH &&
					row[k] != std::floor(row[k])) return BD_NO;
		}
		// Defenders may start defensive: the castle's gate guard (KeepDefense), or hold ground
		// already holding (3): a rank-2 castle's gate swordsmen (SiegeKeep.raise).
		if (row[SQUAD_ID] != double(w.squads.size() + 1) ||
				(row[STANCE] != 0 && row[STANCE] != 2 && !((row[STANCE] == 1 || row[STANCE] == 3) && d.team == 0)) ||
				row[WALL] < -1 || row[PIECES] < 0 || row[PIECES] > 32 ||
				row[GUARD] != double(d.guard) || row[RESOLVE] != 100 ||
				row[SPACING] <= 0 || row[SPACING] > d.spacing ||
				at + int64_t(row[PIECES]) + count * SOLDIER > initial.size()) return BD_NO;
		for (int k = DAMAGE; k < DEPLOYMENT; ++k) {
			// The three signed modifiers come from dawn hunger, including a night raid.
			const bool levy = defense.signed_defender_drill() && !d.team &&
					(k == DAMAGE || k == GUARD || k == VETERAN);
			if (row[k] < (levy ? -100 : 0) || row[k] > 1000) return BD_NO;
		}
		if (row[AIM] > 100 || row[POWDER] > 100 || row[WARD] > 100 || row[STEADY] > 100 || row[GRADE] > 3 ||
				row[AURA_REACH] < 100 || row[AURA_REACH] > 300) return BD_NO;
		const auto vest = vest_wire ? int64_t(row[HERO_VEST_ARMOR]) : 0;
		if (vest < 0 || vest > 100 ||
				(vest && (vest_found || d.team != (expedition_vest ? 1 : 0) || count != 1 ||
				(expedition_vest && (d.size != 1 || d.ranks != 1))))) return BD_NO;
		vest_found = vest_found || vest != 0;
		teams |= 1 << d.team;
		anchors.insert_team(anchor,w.squads.size(), d.team);
		auto &s = w.squads.emplace_back();
		auto &o = orders.emplace_back();
		if (row[STANCE] == 1) {
			// A defensive start: the keep's gate guard holds its post (KeepDefense).
			o.stance = 1;
			o.mode = 2;
		} else if (row[STANCE] == 3) {
			o.mode = 2;
		}
		s.key = {int64_t(w.squads.size()), w.generation};
		s.team = d.team;
		s.hero_bonus = int64_t(row[HERO_BONUS]);
		s.hero_vest_armor = vest;
		s.veteran_resolve = int64_t(row[VETERAN]);
		s.veteran_grade = int64_t(row[GRADE]);
		s.veteran_support = int64_t(row[GRADE_SUPPORT]);
		s.hero_aura = int64_t(row[AURA]);
		s.hero_aura_reach = int64_t(row[AURA_REACH]);
		s.think_now = true;
		s.anchor = s.previous = anchor;
		s.facing = vec(row[FACE_X],row[FACE_Y]);
		if (!s.facing.is_normalized()) return BD_NO;
		s.projectile_damage_factor = d.projectile_guard;
		s.drill = {int64_t(row[DAMAGE]),int64_t(row[FLAT]),int64_t(row[GUARD]),int64_t(row[ARMOR]),
				int64_t(row[AIM]),int64_t(row[CRIT]),int64_t(row[POWDER]),int64_t(row[SCHOOL]),
				int64_t(row[SHOT]),int64_t(row[KILL]),int64_t(row[EXTRA]),int64_t(row[WARD]),
				int64_t(row[STEADY])};
		o.files = size_t((count + d.ranks - 1) / d.ranks);
		s.wall_section = row[WALL] < 0 ? -1 : dense_section(int64_t(row[WALL]));
		if (row[WALL] >= 0 && s.wall_section < 0) return BD_NO;
		std::vector<double> pieces;
		for (int64_t k = 0; k < int64_t(row[PIECES]); ++k) pieces.push_back(double(dense_section(int64_t(initial[at+k]))));
		const bool high = s.wall_section >= 0;
		if (high) {
			s.shared_wall_slots = row[CAP] == 5;
			const auto tags = w.definitions[type].tags;
			if ((!s.shared_wall_slots && row[CAP] != 4) ||
					(s.shared_wall_slots && (!shared_posts || !(tags & BattleEvents::RANGED) ||
						(tags & (BattleEvents::CAVALRY | BattleEvents::FLYER)))) ||
					d.radius > 15 || !(tags & BattleEvents::INFANTRY) ||
					!load_modules(pieces.data(), pieces.size(), size_t(count), s, w, map, reserved, claimed_seats))
				return BD_NO;
			o.wall_files = 4;
			o.wall_spacing = row[SPACING];
			++w.occupancy_revision;
		} else if (row[PIECES] || row[CAP] || row[BONUS_REACH] || row[SPACING] != d.spacing) return BD_NO;
		at += int64_t(row[PIECES]);
		max_body_radius = std::max(max_body_radius, d.radius);
		godot::Vector2 middle;
		std::vector<int64_t> seats;
		for (auto piece : s.wall_modules) {
			for (int n = 0; n < 4; ++n) seats.push_back(piece * 4 + n);
		}
		for (int64_t n = 0; n < count; ++n, at += SOLDIER) {
			const auto *body = initial.ptr()+at;
			const auto pos = vec(body[POS_X],body[POS_Y]);
			const BattleKey key{int64_t(w.actors.size()) + 1, w.generation};
			if (body[ACTOR_ID] != double(key.id) || pos != pos.clamp(w.combat.field_min, w.combat.field_max) ||
					body[ELEVATION] != (high ? curtain::deck(map,s.wall_section) : 0) || body[MAX_HP] != double(d.hp) ||
					body[HP] < 1 || body[HP] > body[MAX_HP] || body[HP] != std::floor(body[HP])) return BD_NO;
			if (high) {
				auto seat = std::find_if(seats.begin(), seats.end(), [&](int64_t id) {
					return pos == curtain::slot(map,w.sections[size_t(id / 4)],int(id % 4));
				});
				if (seat == seats.end() ||
						(s.shared_wall_slots && !reserve_seat(*seat,w,map,reserved,claimed_seats))) return BD_NO;
				seats.erase(seat);
				middle += pos;
			}
			bodies.insert_team(pos, w.actors.size(), d.team);
			s.members.push_back(key);
			auto &a = w.actors.emplace_back();
			a.key = key;
			a.squad_id = s.key.id;
			a.position = pos;
			a.z = body[ELEVATION];
			a.team = d.team;
			a.def_id = int64_t(type);
			a.hp = int64_t(body[HP]);
			a.max_hp = d.hp;
			a.radius = d.radius;
			a.armor = d.armor;
			a.alive = true;
			motion.emplace_back().previous = pos;
		}
		if (high && middle / real_t(count) != anchor) return BD_NO;
	}
	return vest_found == vest_wire && teams == (defense.active ? 1 : 3) &&
			at < initial.size() && double(w.actors.size()) == initial[2];
}

// Morale and wall rules arrive after bodies. Verify that no second allocator
// or wounds payload moved soldiers, changed their HP or reoccupied the wall.
bool NativeSiegeSession::Core::restore_roster(const F &initial) {
	if (!w.combat.morale || w.squads.size() != orders.size() || w.actors.size() != motion.size()) return BD_NO;
	const int fields = initial[0] == ROSTER_ORDINARY ? DEPLOYMENT : VEST_DEPLOYMENT;
	int64_t at = 3;
	for (auto &s : w.squads) {
		if (at + fields > initial.size()) return BD_NO;
		const auto *row = initial.ptr() + at;
		const auto &d = roster[size_t(w.actors[size_t(s.members.front().id - 1)].def_id)];
		const auto &o = orders[size_t(s.key.id - 1)];
		if (row[STANCE] != (o.stance == 1 ? 1 : o.patrol ? 0 : o.mode == 2 ? 3 : 2)) return BD_NO;
		// Field-wall module ids are sparse in the deployment packet. Compare the same dense
		// section index import_roster validated, not the public id (100000+).
		const auto wall = row[WALL] < 0 ? -1 : dense_section(int64_t(row[WALL]));
		if (wall != s.wall_section || row[PIECES] != double(s.wall_modules.size()) ||
				row[BONUS_REACH] != (s.wall_section >= 0 ? wall_reach : 0) ||
				(s.wall_section >= 0 && row[SPACING] != std::min(d.spacing, d.radius * wall_ratio))) return BD_NO;
		s.spirit.baseline = int64_t(row[MORALE]);
		s.spirit.resolve = int64_t(row[RESOLVE]);
		at += fields + int64_t(s.wall_modules.size());
		for (auto key : s.members) {
			if (at + SOLDIER > initial.size()) return BD_NO;
			const auto &a = w.actors[size_t(key.id - 1)];
			if (double(a.hp) != initial[at+HP] || a.position != vec(initial[at+POS_X],initial[at+POS_Y]) ||
					a.z != initial[at+ELEVATION]) return BD_NO;
			at += SOLDIER;
		}
	}
	return read_relief(initial, at) && load_turrets(initial, at);
}
} // namespace blackday
