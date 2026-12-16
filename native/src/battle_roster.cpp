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
	SHOT, KILL, EXTRA, WARD, HERO_BONUS, VETERAN, DEPLOYMENT
};
enum SoldierField { ACTOR_ID, POS_X, POS_Y, ELEVATION, HP, MAX_HP, SOLDIER };

bool finite_packet(const godot::PackedFloat64Array &data, const FieldRampartOwner *field = nullptr) {
	for (int64_t i = 0; i < data.size(); ++i) {
		const auto value = data[i];
		if (std::abs(value) <= 100000) continue;
		if (!field || !std::isfinite(value) || value < 100000 || value > 3000000 ||
				std::floor(value) != value || !field->find(int64_t(value))) return false;
	}
	return true;
}

// The first occupied piece need not have the lowest index. Do not find a new
// place: which contiguous window was taken is part of the replay.
bool load_modules(const double *ids, size_t count, size_t members, BattleSquad &s,
		const BattleState &state, const siege_shadow::Map &map, std::vector<size_t> &reserved) {
	if (s.team != 0 || map.back.empty() || count != std::max<size_t>(2, (members + 3) / 4) ||
			ids[0] != double(s.wall_section) || size_t(s.wall_section) >= state.sections.size()) return false;
	const auto side = curtain::run(map, size_t(s.wall_section));
	if (s.facing != curtain::outward(side)) return false;
	for (size_t i = 0; i < count; ++i) {
		if (ids[i] < 0 || ids[i] >= double(state.sections.size()) || ids[i] != std::floor(ids[i])) return false;
		const auto id = size_t(ids[i]);
		const auto &piece = state.sections[id];
		if (curtain::run(map, id) != side || piece.flammable_gate || piece.hp <= 0 ||
				piece.captured || piece.tower_bonus) return false;
		for (auto taken : reserved) {
			if (taken == id || curtain::corner_overlap(map, piece, state.sections[taken])) return false;
		}
		reserved.push_back(id);
		s.wall_modules.push_back(int64_t(id));
	}
	const auto endpoints = std::minmax_element(s.wall_modules.begin(), s.wall_modules.end());
	return *endpoints.second - *endpoints.first + 1 == int64_t(count);
}
} // namespace

// bootstrap builds a disposable Core. Publish it only after the entire world,
// including the spellbook, director, fort and restore_roster, has validated.
bool NativeSiegeSession::Core::import_roster(const F &actors, const F &initial) {
	if (actors.is_empty() || actors.size() % 4 || actors.size() > 4 * 2400 ||
			initial.size() < 3 || initial.size() > 100000 || initial[0] != 3 ||
			initial[1] != double(actors.size() / 4) || initial[2] < 1 || initial[2] > 2400 ||
			!finite_packet(actors) || !finite_packet(initial, &field_ramparts)) return false;
	std::vector<size_t> reserved;
	bool field_squad_seen = false;
	int teams = 0;
	int64_t at = 3;
	for (int64_t i = 0; i < actors.size(); i += 4) {
		const auto *record = actors.ptr() + i;
		if (record[0] < 0 || record[0] != std::floor(record[0]) || size_t(record[0]) >= roster.size() ||
				at + DEPLOYMENT > initial.size()) return false;
		const auto type = size_t(record[0]);
		const auto &d = roster[type];
		const auto count = int64_t(record[3]);
		const auto anchor = vec(record[1],record[2]);
		if (!map.bounds.has_point(anchor) || count <= 0 || count > d.size || double(count) != record[3] ||
				int64_t(w.actors.size()) + count > 2400) return false;
		const auto *row = initial.ptr() + at;
		at += DEPLOYMENT;
		for (int k = 0; k < DEPLOYMENT; ++k) {
			if (k != FACE_X && k != FACE_Y && k != SPACING && k != BONUS_REACH &&
					row[k] != std::floor(row[k])) return false;
		}
		if (row[SQUAD_ID] != double(w.squads.size() + 1) || (row[STANCE] != 0 && row[STANCE] != 2) ||
				row[WALL] < -1 || row[PIECES] < 0 || row[PIECES] > 32 ||
				row[GUARD] != double(d.guard) || row[RESOLVE] != 100 ||
				row[SPACING] <= 0 || row[SPACING] > d.spacing ||
				at + int64_t(row[PIECES]) + count * SOLDIER > initial.size()) return false;
		for (int k = DAMAGE; k < DEPLOYMENT; ++k) {
			// Hungry defenders take a signed modifier on these three axes.
			const bool levy = defense.active && defense.day == 2 && !d.team &&
					(k == DAMAGE || k == GUARD || k == VETERAN);
			if (row[k] < (levy ? -100 : 0) || row[k] > 1000) return false;
		}
		if (row[AIM] > 100 || row[POWDER] > 100 || row[WARD] > 100) return false;
		teams |= 1 << d.team;
		anchors.insert(anchor,w.squads.size());
		auto &s = w.squads.emplace_back();
		auto &o = orders.emplace_back();
		s.key = {int64_t(w.squads.size()), w.generation};
		s.team = d.team;
		s.hero_bonus = int64_t(row[HERO_BONUS]);
		s.veteran_resolve = int64_t(row[VETERAN]);
		s.think_now = true;
		s.anchor = s.previous = anchor;
		s.facing = vec(row[FACE_X],row[FACE_Y]);
		if (!s.facing.is_normalized()) return false;
		s.projectile_damage_factor = d.projectile_guard;
		s.drill = {int64_t(row[DAMAGE]),int64_t(row[FLAT]),int64_t(row[GUARD]),int64_t(row[ARMOR]),
				int64_t(row[AIM]),int64_t(row[CRIT]),int64_t(row[POWDER]),int64_t(row[SCHOOL]),
				int64_t(row[SHOT]),int64_t(row[KILL]),int64_t(row[EXTRA]),int64_t(row[WARD])};
		o.files = size_t((count + d.ranks - 1) / d.ranks);
		s.wall_section = int64_t(row[WALL]);
		const bool high = s.wall_section >= 0;
		const auto *field = field_ramparts.find(s.wall_section);
		if (high) {
			if (row[CAP] != 4 || d.radius > 15 || !(w.definitions[type].tags & BattleEvents::INFANTRY))
				return false;
			if (field) {
				if (field_squad_seen || s.team != 0 || count > 8 ||
						!(w.definitions[type].tags & BattleEvents::RANGED) ||
						row[PIECES] != 2 || initial[at] != double(s.wall_section) ||
						s.facing != vec(field->nx,field->ny)) return false;
				const auto other = initial[at+1];
				if (other < 100000 || other != std::floor(other) || other == initial[at] ||
						!field_ramparts.find(int64_t(other))) return false;
				s.wall_modules = {s.wall_section, int64_t(other)};
				field_squad_seen = true;
			} else if (!load_modules(initial.ptr()+at, size_t(row[PIECES]), size_t(count), s, w, map, reserved))
				return false;
			o.wall_files = 4;
			o.wall_spacing = row[SPACING];
			++w.occupancy_revision;
		} else if (row[PIECES] || row[CAP] || row[BONUS_REACH] || row[SPACING] != d.spacing) return false;
		at += int64_t(row[PIECES]);
		max_body_radius = std::max(max_body_radius, d.radius);
		godot::Vector2 middle;
		std::vector<godot::Vector2> seats;
		for (auto piece : s.wall_modules) {
			for (int n = 0; n < 4; ++n) {
				if (const auto *post = field_ramparts.find(piece)) {
					const auto &wall = field_ramparts.walls[post->wall_slot];
					// Two files by two rows on this wall; use the authored rectangle.
					const auto along = post->lo + (post->hi-post->lo) * (double(n%2)+0.5)/2.0;
					const auto half = (wall.across ? wall.rect.height : wall.rect.width)*0.5;
					const auto span = half*(0.5-double(n/2));
					seats.push_back(vec(wall.across ? along : wall.cx, wall.across ? wall.cy : along) +
							vec(post->nx,post->ny)*godot::real_t(span));
				} else seats.push_back(curtain::slot(map, w.sections[size_t(piece)], n));
			}
		}
		for (int64_t n = 0; n < count; ++n, at += SOLDIER) {
			const auto *body = initial.ptr()+at;
			const auto pos = vec(body[POS_X],body[POS_Y]);
			const BattleKey key{int64_t(w.actors.size()) + 1, w.generation};
			if (body[ACTOR_ID] != double(key.id) || pos != pos.clamp(w.combat.field_min, w.combat.field_max) ||
					body[ELEVATION] != (field ? field_ramparts.deck : (high ? map.height : 0)) || body[MAX_HP] != double(d.hp) ||
					body[HP] < 1 || body[HP] > body[MAX_HP] || body[HP] != std::floor(body[HP])) return false;
			if (high) {
				auto seat = std::find(seats.begin(), seats.end(), pos);
				if (seat == seats.end()) return false;
				seats.erase(seat);
				middle += pos;
			}
			bodies.insert(pos, w.actors.size());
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
		if (high && middle / real_t(count) != anchor) return false;
	}
	return field_squad_seen == field_ramparts.armed && teams == (defense.active ? 1 : 3) &&
			at < initial.size() && double(w.actors.size()) == initial[2];
}

// Morale and wall rules arrive after bodies. Verify that no second allocator
// or wounds payload moved soldiers, changed their HP or reoccupied the wall.
bool NativeSiegeSession::Core::restore_roster(const F &initial) {
	if (!w.combat.morale || w.squads.size() != orders.size() || w.actors.size() != motion.size()) return false;
	int64_t at = 3;
	for (auto &s : w.squads) {
		if (at + DEPLOYMENT > initial.size()) return false;
		const auto *row = initial.ptr() + at;
		const auto &d = roster[size_t(w.actors[size_t(s.members.front().id - 1)].def_id)];
		if (row[STANCE] != (orders[size_t(s.key.id - 1)].patrol ? 0 : 2)) return false;
		if (row[WALL] != double(s.wall_section) || row[PIECES] != double(s.wall_modules.size()) ||
				row[BONUS_REACH] != (s.wall_section >= 0 ? wall_reach : 0) ||
				(s.wall_section >= 0 && row[SPACING] != std::min(d.spacing, d.radius * wall_ratio))) return false;
		s.spirit.baseline = int64_t(row[MORALE]);
		s.spirit.resolve = int64_t(row[RESOLVE]);
		at += DEPLOYMENT + int64_t(s.wall_modules.size());
		for (auto key : s.members) {
			if (at + SOLDIER > initial.size()) return false;
			const auto &a = w.actors[size_t(key.id - 1)];
			if (double(a.hp) != initial[at+HP] || a.position != vec(initial[at+POS_X],initial[at+POS_Y]) ||
					a.z != initial[at+ELEVATION]) return false;
			at += SOLDIER;
		}
	}
	return read_relief(initial, at) && load_turrets(initial, at);
}
} // namespace blackday
