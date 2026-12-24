#include "native_siege_session.h"
#include "battle_formation.hpp"

#include <cmath>

namespace blackday {
using siege_shadow::vec;

namespace {
constexpr int64_t RAID_HEAD = 12;
constexpr int64_t RAID_OFFER = 21;

bool whole(double v, double low, double high) {
	return std::isfinite(v) && v == std::floor(v) && v >= low && v <= high;
}
} // namespace

// RaidHireCommand on the owner. Tick 0 only, after the raid bootstrap: the
// garrison-drilled definitions of the campaign's offers are appended to the
// type table, so earlier type indexes and the bootstrap tail checks are unchanged.
bool NativeSiegeSession::raid_hires(int64_t generation, const F &definitions, const F &offers) {
	auto &c = core_;
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || !c.defense.raid || c.raid_hire_state.enabled) return BD_NO;
	return c.configure_raid_hires(definitions, offers);
}

bool NativeSiegeSession::Core::configure_raid_hires(const F &defs, const F &data) {
	auto &r = raid_hire_state;
	if (data.size() < RAID_HEAD) return BD_NO;
	for (int64_t j = 0; j < data.size(); ++j) if (!std::isfinite(data[j])) return BD_NO;
	if (!whole(data[0], 1, 10) || !whole(data[1], 0, 1000000) || !whole(data[2], 0, 100) ||
			!whole(data[3], 1, 64)) return BD_NO;
	const auto room = int64_t(data[0]);
	const auto count = int64_t(data[3]);
	if (data.size() != RAID_HEAD + count * RAID_OFFER + room * 2) return BD_NO;
	const auto courtyard = siege_shadow::rect(data[4], data[5], data[6], data[7]);
	const auto keep_clear = siege_shadow::rect(data[8], data[9], data[10], data[11]);
	if (!(data[6] > 0) || !(data[7] > 0) || data[10] < 0 || data[11] < 0 ||
			!map.bounds.encloses(courtyard)) return BD_NO;
	const auto first = int64_t(roster.size());
	if (!definitions(defs)) return BD_NO;
	if (int64_t(roster.size()) != first + count) return BD_NO;
	std::vector<RaidOffer> offers;
	for (int64_t k = 0; k < count; ++k) {
		const auto *v = data.ptr() + RAID_HEAD + k * RAID_OFFER;
		const auto type = first + k;
		const auto &d = roster[size_t(type)];
		if (d.team != 0 || int64_t(w.actors.size()) + d.size > MAX_ACTORS) return BD_NO;
		if (!whole(v[0], 1, 1000000) || !whole(v[1], -1, v[0]) || v[1] == 0 ||
				!whole(v[2], 0, 1000) || !whole(v[3], -100, 1000)) return BD_NO;
		for (int j = 4; j < 17; ++j) if (!whole(v[j], -100, 1000)) return BD_NO;
		// The same hunger context that admits the initial garrison also covers new hires.
		if (!defense.hungry_raid && (v[3] < 0 || v[4] < 0 || v[6] < 0)) return BD_NO;
		// SquadDrill.aim_percent, powder_save, undead_ward and steady are percentages.
		if (v[8] > 100 || v[10] > 100 || v[15] > 100 || v[16] < 0 || v[16] > 100 ||
				v[6] != double(d.guard)) return BD_NO;
		auto &q = offers.emplace_back();
		q.type = type;
		q.full = int64_t(v[0]);
		q.discount = int64_t(v[1]);
		q.morale = int64_t(v[2]);
		q.veteran = int64_t(v[3]);
		q.drill = {int64_t(v[4]),int64_t(v[5]),int64_t(v[6]),int64_t(v[7]),int64_t(v[8]),int64_t(v[9]),
				int64_t(v[10]),int64_t(v[11]),int64_t(v[12]),int64_t(v[13]),int64_t(v[14]),int64_t(v[15]),
				int64_t(v[16])};
	}
	// Battle talk keeps one archetype per type: profile, rank, dread, holds.
	if (talk.active()) {
		if (talk.archetypes.size() != size_t(first)) return BD_NO;
		for (int64_t k = 0; k < count; ++k) {
			const auto *v = data.ptr() + RAID_HEAD + k * RAID_OFFER + 17;
			if (!whole(v[0], 0, double(talk.profiles.size()) - 1) || !whole(v[1], 0, 10) ||
					!whole(v[2], 0, 1) || !whole(v[3], 0, 1)) return BD_NO;
		}
	}
	std::vector<godot::Vector2> points;
	for (int64_t j = 0; j < room; ++j) {
		const auto *v = data.ptr() + RAID_HEAD + count * RAID_OFFER + j * 2;
		const auto at = vec(v[0], v[1]);
		if (!map.bounds.has_point(at)) return BD_NO;
		points.push_back(at);
	}
	if (talk.active()) {
		for (int64_t k = 0; k < count; ++k) {
			const auto *v = data.ptr() + RAID_HEAD + k * RAID_OFFER + 17;
			auto &voice = talk.archetypes.emplace_back();
			voice.profile = voice.voice = int64_t(v[0]);
			voice.rank = int64_t(v[1]);
			voice.dread = v[2] != 0;
			voice.holds = v[3] != 0;
		}
	}
	r.enabled = true;
	r.room = room;
	r.budget = int64_t(data[1]);
	r.kits = int64_t(data[2]);
	r.courtyard = courtyard;
	r.keep_clear = keep_clear;
	r.points = std::move(points);
	r.offers = std::move(offers);
	return true;
}

// BattleSupplies.raid_price: a kit discount while kits last, otherwise the full price.
int64_t NativeSiegeSession::Core::raid_price(const RaidOffer &q) const {
	const auto &r = raid_hire_state;
	return r.kits > r.kits_used && q.discount > 0 && q.discount <= q.full ? q.discount : q.full;
}

bool NativeSiegeSession::Core::raid_hire_allowed(int64_t offer) const {
	const auto &r = raid_hire_state;
	if (!r.enabled || winner >= 0 || offer < 0 || offer >= int64_t(r.offers.size()) ||
			int64_t(r.hired.size()) >= r.room) return BD_NO;
	const auto &q = r.offers[size_t(offer)];
	return raid_price(q) <= r.budget - r.spent &&
			int64_t(w.actors.size()) + roster[size_t(q.type)].size <= MAX_ACTORS;
}

// RaidHireCommand.apply: DefenderGround.muster around the well, the whole formation
// or nothing. No free ground costs nothing and lands nothing, as in the reference.
bool NativeSiegeSession::Core::raid_hire(int64_t offer) {
	auto &r = raid_hire_state;
	if (!raid_hire_allowed(offer)) return BD_NO;
	const auto &q = r.offers[size_t(offer)];
	const auto type = size_t(q.type);
	const auto &def = roster[type];
	const auto point = r.points[r.hired.size()];
	formation::Landing landing;
	landing.courtyard = r.courtyard;
	landing.inside = map.west;
	landing.keep_clear = r.keep_clear;
	landing.radius = def.radius;
	landing.preferred = landing.old_anchor = point;
	BattleSquad shape;
	shape.anchor = point;
	shape.facing = vec(1, 0);
	const auto files = size_t((def.size + def.ranks - 1) / def.ranks);
	for (size_t n = 0; n < size_t(def.size); ++n) landing.original_slots.push_back(slot(shape, def, files, n));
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
	if (!formation::landing(landing, map, clear, at)) return true;
	const auto price = raid_price(q);
	if (!enlist(type, at, def.size, vec(1, 0)) || !talk.enlist(w, type)) return BD_NO;
	auto &s = w.squads.back();
	s.spirit.initial = def.size;
	s.spirit.baseline = q.morale;
	s.veteran_resolve = q.veteran;
	s.drill = q.drill;
	if (r.kits > r.kits_used && price == q.discount) ++r.kits_used;
	orders.back().stance = 1;  // RaidHireCommand leaves SimSquad's own: defensive
	r.spent += price;
	r.hired.push_back(s.key.id);
	return true;
}
} // namespace blackday
