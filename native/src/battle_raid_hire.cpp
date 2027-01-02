#include "native_siege_session.h"
#include "battle_formation.hpp"
#include "battle_events.hpp"
#include "battle_structures.hpp"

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

// Additional specialist offers follow all original hire, castle and written type
// slots. Keep the original RaidHire packet and quote/type identities unchanged.
// This new one-time wire supports a single medic role, not arbitrary specialists.
bool NativeSiegeSession::raid_specialists(int64_t generation, const F &definitions, const F &offer) {
	auto &c = core_;
	const auto &r = c.raid_hire_state;
	const auto dynamic = (c.castle.enabled ? 3 : 0) + (c.script.enabled ? 2 : 0);
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.publish || c.w.tick != 0 ||
			!c.defense.active || !c.defense.raid || !c.map.west || !c.w.combat.morale ||
			!r.enabled || r.specialists || r.offers.empty() || r.offers.size() >= 64 ||
			c.roster.size() != c.morale.types + 1 + r.offers.size() + size_t(dynamic)) return BD_NO;
	// Appending definitions/voice is a transaction: malformed optional input must
	// leave the already validated ordinary offers and owner intact.
	Core candidate = c;
	if (!candidate.configure_raid_specialist(definitions, offer)) return BD_NO;
	c = std::move(candidate);
	return true;
}

bool NativeSiegeSession::Core::configure_raid_specialist(const F &defs, const F &data) {
	// Version, role, then the existing 21-scalar quote row. No client-selected
	// treatment rate: that belongs to the validated morale rules from bootstrap.
	if (data.size() != 2 + RAID_OFFER || data[0] != 1 || data[1] != BattleSpirit::MEDIC) return BD_NO;
	for (int64_t j = 0; j < data.size(); ++j) if (!std::isfinite(data[j])) return BD_NO;
	const auto first = int64_t(roster.size());
	if (!definitions(defs) || int64_t(roster.size()) != first + 1 || w.definitions.size() != roster.size()) return BD_NO;
	const auto &d = roster[size_t(first)];
	auto &shape = w.definitions[size_t(first)];
	// Only the current ordinary infantry-healer vocabulary. Other special roles,
	// sorcerers, leaders or mounted/airborne classes have different contracts.
	if (d.team != 0 || shape.tags != BattleEvents::INFANTRY ||
			int64_t(w.actors.size()) + d.size > MAX_ACTORS) return BD_NO;
	const auto *v = data.ptr() + 2;
	if (!whole(v[0], 1, 1000000) || !whole(v[1], -1, v[0]) || v[1] == 0 ||
			!whole(v[2], 0, 1000) || !whole(v[3], -100, 1000)) return BD_NO;
	for (int j = 4; j < 17; ++j) if (!whole(v[j], -100, 1000)) return BD_NO;
	if (!defense.hungry_raid && (v[3] < 0 || v[4] < 0 || v[6] < 0)) return BD_NO;
	if (v[8] > 100 || v[10] > 100 || v[15] > 100 || v[16] < 0 || v[16] > 100 ||
			v[6] != double(d.guard)) return BD_NO;
	if (talk.active()) {
		if (talk.archetypes.size() != size_t(first) || !whole(v[17], 0, double(talk.profiles.size()) - 1) ||
				!whole(v[18], 0, 10) || !whole(v[19], 0, 1) || !whole(v[20], 0, 1)) return BD_NO;
		auto &voice = talk.archetypes.emplace_back();
		voice.profile = voice.voice = int64_t(v[17]);
		voice.rank = int64_t(v[18]);
		voice.dread = v[19] != 0;
		voice.holds = v[20] != 0;
	} else if (v[17] || v[18] || v[19] || v[20]) return BD_NO;
	// The same role traits configure_morale adds to a medic already deployed
	// at t0. Future patients, enemy target selection and treatment all use them.
	shape.tags |= BattleEvents::SPECIALIST | BattleEvents::VITAL;
	auto &r = raid_hire_state;
	auto &q = r.offers.emplace_back();
	q.type = first;
	q.role = BattleSpirit::MEDIC;
	q.full = int64_t(v[0]);
	q.discount = int64_t(v[1]);
	q.morale = int64_t(v[2]);
	q.veteran = int64_t(v[3]);
	q.drill = {int64_t(v[4]),int64_t(v[5]),int64_t(v[6]),int64_t(v[7]),int64_t(v[8]),int64_t(v[9]),
			int64_t(v[10]),int64_t(v[11]),int64_t(v[12]),int64_t(v[13]),int64_t(v[14]),int64_t(v[15]),int64_t(v[16])};
	r.specialists = 1;
	return true;
}

// BattleSupplies.raid_price: a kit discount while kits last, otherwise the full price.
// A pure scalar preview. This is a reservation, not a second solver:
 // no spawn, movement, RNG, budget or other owner field changes at admission.
int64_t NativeSiegeSession::Core::raid_price(const RaidOffer &q, int64_t kits) {
	return kits > 0 && q.discount > 0 && q.discount <= q.full ? q.discount : q.full;
}

NativeSiegeSession::Core::RaidReservation NativeSiegeSession::Core::raid_reservation() const {
	const auto &r = raid_hire_state;
	return {r.room-int64_t(r.hired.size()),r.budget-r.spent,r.kits-r.kits_used,int64_t(w.actors.size())};
}

NativeSiegeSession::Core::RaidQuoteStatus NativeSiegeSession::Core::reserve_raid_hire(
		int64_t offer, int64_t expected, RaidReservation &available) const {
	const auto &r = raid_hire_state;
	if (!r.enabled || winner >= 0 || offer < 0 || offer >= int64_t(r.offers.size()))
		return RAID_UNAVAILABLE;
	if (available.room <= 0) return RAID_NO_ROOM;
	const auto &q = r.offers[size_t(offer)];
	const auto price = raid_price(q,available.kits);
	// -1 is exclusively the old standalone native diagnostic packet.
	// A player's bound quote cannot be reinterpreted as the current price.
	if (expected != -1 && (expected <= 0 || expected != price)) return RAID_STALE_PRICE;
	if (price > available.gold) return RAID_NO_GOLD;
	const auto size = roster[size_t(q.type)].size;
	if (available.actors + size > MAX_ACTORS) return RAID_ACTOR_LIMIT;
	--available.room;
	available.gold -= price;
	available.actors += size;
	if (available.kits > 0 && price == q.discount) --available.kits;
	return RAID_OK;
}

bool NativeSiegeSession::Core::raid_hire_allowed(int64_t offer, int64_t expected) const {
	auto available = raid_reservation();
	return reserve_raid_hire(offer,expected,available) == RAID_OK;
}

// Parse only the existing ordered leaves. Every *quoted* purchase in one
// pending tick reserves its exact price/kit/room/actor count in journal order.
// The old two-word packet is compatible only as a standalone purchase;
// unbound multi-order purchases cannot be made safe against price changes.
NativeSiegeSession::Core::RaidQuoteStatus NativeSiegeSession::Core::raid_quote_plan(const I &commands) {
	if (commands.is_empty() || commands.size() > MAX_ORDER || commands.size()%2) return RAID_MALFORMED;
	auto available = raid_reservation();
	RaidQuoteStatus refusal = RAID_OK;
	const bool list = commands[0] == ORDER_LIST;
	const auto leaf = [&](const I &order) {
		if (order[0] == RAID_HIRE) {
			if (list && commands[1] != 1) refusal = RAID_UNBOUND_MIX;
			else if (order.size() != 2) refusal = RAID_MALFORMED;
			else refusal = reserve_raid_hire(order[1],-1,available);
		} else if (order[0] == QUOTED_RAID_HIRE) {
			if (order.size() != 4 || order[2] <= 0 || order[3]) refusal = RAID_MALFORMED;
			else refusal = reserve_raid_hire(order[1],order[2],available);
		}
		return refusal == RAID_OK;
	};
	if (list) {
		if (!each_order(commands,leaf) && refusal == RAID_OK) refusal = RAID_MALFORMED;
	} else leaf(commands);
	return refusal;
}

// Read-only reason for the reinforcement panel/queue. The actual full
// command admission uses the same planner, not an independent estimate.
int64_t NativeSiegeSession::raid_quote_status(int64_t generation, int64_t tick, const I &orders) {
	if (!connected(generation) || tick != core_.w.tick+1 || !core_.defense.raid)
		return Core::RAID_UNAVAILABLE;
	return core_.raid_quote_plan(orders);
}

void NativeSiegeSession::Core::raid_hire_refused(RaidQuoteStatus reason) {
	BattleEvents events(w);
	BattleStructures(events).raid_hire_refused(int64_t(reason));
}

// The live view and the terminal receipt reconcile against the same actual
// owner ledger, rather than infer an unobservable price from a soldier type.
NativeSiegeSession::I NativeSiegeSession::Core::raid_ledger() const {
	const auto &r = raid_hire_state;
	if (r.payments.size() != r.hired.size()) return {};
	I data;
	data.append(1);
	data.append(r.spent);
	data.append(r.kits_used);
	data.append(int64_t(r.payments.size()));
	for (size_t i=0; i<r.payments.size(); ++i) {
		const auto &p = r.payments[i];
		if (p.squad != r.hired[i]) return {};
		data.append(p.squad);
		data.append(p.offer);
		data.append(p.type);
		data.append(p.price);
		data.append(p.kit);
	}
	return data;
}

// RaidHireCommand.apply: DefenderGround.muster around the well, the whole formation
// or nothing. No free ground costs nothing and lands nothing, as in the reference.
bool NativeSiegeSession::Core::raid_hire(int64_t offer, int64_t expected) {
	auto &r = raid_hire_state;
	if (!raid_hire_allowed(offer,expected)) return BD_NO;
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
	if (!formation::landing(landing, map, clear, at)) {
		if (expected != -1) raid_hire_refused(RAID_NO_GROUND);
		return true;
	}
	const auto price = raid_price(q,r.kits-r.kits_used);
	if (!enlist(type, at, def.size, vec(1, 0)) || !talk.enlist(w, type)) return BD_NO;
	auto &s = w.squads.back();
	s.spirit.initial = def.size;
	s.spirit.baseline = q.morale;
	s.spirit.role = q.role;
	s.veteran_resolve = q.veteran;
	s.drill = q.drill;
	const bool use_kit = r.kits > r.kits_used && price == q.discount;
	if (use_kit) ++r.kits_used;
	orders.back().stance = 1;  // RaidHireCommand leaves SimSquad's own: defensive
	r.spent += price;
	r.hired.push_back(s.key.id);
	r.payments.push_back({s.key.id,offer,int64_t(type),price,use_kit});
	return true;
}
} // namespace blackday
