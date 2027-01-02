#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include "siege_map_io.hpp"

#include <godot_cpp/core/class_db.hpp>
#include <cstring>

using namespace godot;
namespace blackday {
namespace {
using siege_shadow::vec;

bool bounded(const PackedFloat64Array &data, double limit = 100000) {
	for (int64_t i = 0; i < data.size(); ++i) {
		if (!(std::abs(data[i]) <= limit)) return BD_NO;
	}
	return true;
}

int64_t bits(double value) {
	int64_t result;
	std::memcpy(&result, &value, sizeof(result));
	return result;
}

int64_t admission_trace_begin() {
	auto &capture = RefusalTrail::capture;
	if (capture.ticket) return 0;
	capture = {};
	capture.ticket = RefusalTrail::capture_ticket.fetch_add(1, std::memory_order_relaxed) + 1;
	return capture.ticket;
}

String admission_trace_end(int64_t ticket) {
	auto &capture = RefusalTrail::capture;
	if (!ticket || capture.ticket != ticket) return {};
	capture.ticket = 0;
	String out;
	const auto end = capture.count;
	for (uint32_t i = end - std::min(end, RefusalTrail::CAPTURE_SIZE); i < end; ++i) {
		if (!out.is_empty()) out += " < ";
		out += String(capture.places[i % RefusalTrail::CAPTURE_SIZE]).get_file();
	}
	return out;
}

enum Stat { TEAM, HP, ARMOR, RADIUS, SIGHT, INTERVAL, DAMAGE, BACKUP, KIND, CRIT, PIERCE,
	MULT, SPREAD, SPEED, REACH, TAGS, PROJECTILE_GUARD, GUARD, VS_ARMOR, VS_POLEARM, WALK, PACE, SPACING, RANKS, COUNT, VS_FLYER, VS_HORSE, VS_FOOT, VS_RANGED, CHARGE_BONUS, BOUNTY, CRYSTALS, ROW };
} // namespace

void NativeSiegeSession::_bind_methods() {
	ClassDB::bind_method(D_METHOD("owner_version"), &NativeSiegeSession::owner_version);
	ClassDB::bind_static_method("NativeSiegeSession", D_METHOD("last_refusal"), &NativeSiegeSession::last_refusal);
	ClassDB::bind_static_method("NativeSiegeSession", D_METHOD("admission_trace_begin"), &admission_trace_begin);
	ClassDB::bind_static_method("NativeSiegeSession", D_METHOD("admission_trace_end", "ticket"), &admission_trace_end);
	ClassDB::bind_method(D_METHOD("display_open", "generation"), &NativeSiegeSession::display_open);
	ClassDB::bind_method(D_METHOD("published_winner","generation"), &NativeSiegeSession::published_winner);
	ClassDB::bind_method(D_METHOD("accepts", "generation", "tick", "commands"), &NativeSiegeSession::accepts);
	ClassDB::bind_method(D_METHOD("display_state", "generation"), &NativeSiegeSession::display_state);
	ClassDB::bind_method(D_METHOD("display_events", "generation"), &NativeSiegeSession::display_events);
	ClassDB::bind_method(D_METHOD("display_ack", "generation", "through"), &NativeSiegeSession::display_ack);
	ClassDB::bind_method(D_METHOD("bootstrap", "header", "rules", "layout", "sections",
			"definitions", "actors", "siege", "garrison", "care", "spellbook", "campaign", "access", "initial", "speech", "defense_data"), &NativeSiegeSession::bootstrap);
	ClassDB::bind_method(D_METHOD("step", "generation", "tick", "commands"), &NativeSiegeSession::step);
	ClassDB::bind_method(D_METHOD("undo", "generation"), &NativeSiegeSession::undo);
#ifdef DEBUG_ENABLED
	ClassDB::bind_method(D_METHOD("fail_next", "dead"), &NativeSiegeSession::fail_next, DEFVAL(false));
#endif
	ClassDB::bind_method(D_METHOD("snapshot"), &NativeSiegeSession::snapshot);
	ClassDB::bind_method(D_METHOD("receipt", "generation", "tick"), &NativeSiegeSession::receipt);
	ClassDB::bind_method(D_METHOD("frame"), &NativeSiegeSession::frame);
	ClassDB::bind_method(D_METHOD("field_walls", "data"), &NativeSiegeSession::field_walls);
	ClassDB::bind_method(D_METHOD("player_officers", "generation", "links"), &NativeSiegeSession::player_officers);
	ClassDB::bind_method(D_METHOD("raid_hires", "generation", "definitions", "offers"), &NativeSiegeSession::raid_hires);
	ClassDB::bind_method(D_METHOD("raid_specialists", "generation", "definitions", "offer"), &NativeSiegeSession::raid_specialists);
	ClassDB::bind_method(D_METHOD("raid_quote_status", "generation", "tick", "orders"), &NativeSiegeSession::raid_quote_status);
	ClassDB::bind_method(D_METHOD("raid_matchups", "generation", "factors"), &NativeSiegeSession::raid_matchups);
	ClassDB::bind_method(D_METHOD("keep_relief", "generation", "data"), &NativeSiegeSession::keep_relief);
	ClassDB::bind_method(D_METHOD("battle_script", "generation", "definitions", "data"), &NativeSiegeSession::battle_script);
	ClassDB::bind_method(D_METHOD("side_fronts", "generation", "data"), &NativeSiegeSession::side_fronts);
	ClassDB::bind_method(D_METHOD("town_work", "generation", "data"), &NativeSiegeSession::town_work);
	ClassDB::bind_method(D_METHOD("keep_defense", "generation", "data"), &NativeSiegeSession::keep_defense);
	ClassDB::bind_method(D_METHOD("castle_events", "generation", "definitions", "data"), &NativeSiegeSession::castle_events);
	ClassDB::bind_method(D_METHOD("escort_opening", "generation", "data"), &NativeSiegeSession::escort_opening);
}

// "battle_wave.cpp:182 < native_siege_session.cpp:145": the innermost check first. The checks
// just before it may be harmless questions that were answered no.
String NativeSiegeSession::last_refusal() {
	constexpr uint32_t SHOWN = 8;
	const auto head = RefusalTrail::head.load(std::memory_order_relaxed);
	String out;
	for (uint32_t i = head - std::min(head, SHOWN); i < head; ++i) {
		const char *place = RefusalTrail::places[i % RefusalTrail::SIZE].load(std::memory_order_relaxed);
		if (!place) continue;
		if (!out.is_empty()) out += " < ";
		out += String(place).get_file();
	}
	return out;
}

// Before bootstrap only: the walls the defenders built before the castle.
bool NativeSiegeSession::field_walls(const F &data) {
	if (core_.w.mode != BattleState::Mode::PROPOSAL || !field_offer_.is_empty() || data.is_empty()) return BD_NO;
	field_offer_ = data;
	return true;
}

bool NativeSiegeSession::bootstrap(const I &header, const F &rules, const F &layout,
		const I &sections, const F &definitions, const F &actors, const F &siege, const F &garrison, const F &care, const F &spellbook, const F &campaign, const F &access, const F &initial, const I &speech, const F &defense_data) {
	if (core_.w.mode != BattleState::Mode::PROPOSAL) return BD_NO;
	// Maximum keep HP follows the shared rule prefix. Strip it before using the
	// established formation, rider and terrain offsets for the remaining parameters.
	constexpr int64_t keep_capacity_slot = 42;
	if (rules.size() <= keep_capacity_slot) return BD_NO;
	const double capacity = rules[keep_capacity_slot];
	if (!(capacity >= 1.0 && capacity <= 100000.0) || capacity != std::floor(capacity)) return BD_NO;
	F parameters = rules;
	parameters.remove_at(keep_capacity_slot);
	Core fresh;
	fresh.keep_max_hp = int64_t(capacity);
	fresh.field_offer = field_offer_;
	if (!fresh.initialize(header, parameters, layout, sections, definitions, actors, siege, garrison, care, spellbook, campaign, access, initial, speech, defense_data)) return BD_NO;
	core_ = std::move(fresh);
	return true;
}

bool NativeSiegeSession::Core::initialize(const I &h, const F &rules, const F &layout,
		const I &sections, const F &defs, const F &actors, const F &siege, const F &garrison, const F &care, const F &spellbook, const F &campaign, const F &access, const F &initial, const I &speech, const F &defense_data) {
	if (h.size() != 9 || h[8] < 0 || h[8] > 2 || h[0] != OWNER_VERSION || h[1] <= 0 || h[3] <= 0 || h[3] > 100000 ||
			h[4] <= 0 || h[4] > 100000 || h[5] < 1 || h[5] > 100 || h[6] < 1 || h[6] > 100 ||
			(h[7] < 0 || (h[7] & ~int64_t(5)) != 0) || !bounded(rules) ||
			!map.load(layout) || !configure_formations(rules) || !configure_riders(rules, map.west ? 55 : 52) ||
			!water.initialize(rules, (map.west ? 55 : 52) + BattleRiders::WIDTH, map) || (initial.is_empty() && (!map.solids.empty() || !map.blocks.empty())) ||
			(!map.west && (!map.bastions.empty() || (!map.back.empty() && campaign.size() <= 1)))) return BD_NO;
	w.generation = uint64_t(h[1]);
	w.rng_state = uint64_t(h[2]);
	end = h[3];
	night = h[4];
	think = h[5];
	doze = h[6];
	balanced = (h[7] & 1) != 0;
	shared_posts = (h[7] & 4) != 0;
	w.defender_powder = -1;
	auto &r = w.combat;
	r.siege = true;
	r.player_team = 0;
	r.field_min = map.bounds.position;
	r.field_max = map.bounds.get_end();
	r.crit_aim_ticks = int64_t(rules[0]);
	r.crit_aimed = int64_t(rules[1]);
	r.crit_cap = int64_t(rules[2]);
	r.crit_busy = int64_t(rules[3]);
	r.crit_flank = int64_t(rules[4]);
	r.crit_rear = int64_t(rules[5]);
	r.crit_broken = int64_t(rules[6]);
	r.crit_elite_guard = int64_t(rules[7]);
	r.crit_shock = int64_t(rules[8]);
	r.crit_shock_cap = int64_t(rules[9]);
	r.crit_far_share = rules[10];
	r.crit_armor_guard = rules[11];
	r.crit_armor_ignore = rules[12];
	r.shield_projectile_factor = rules[13];
	r.miss_percent = int64_t(rules[14]);
	r.moving_miss_percent = int64_t(rules[15]);
	r.miss_scatter = rules[16];
	max_radius = rules[17];
	wall_rate = rules[18];
	r.guard_damage_factor = rules[19];
	r.arrow_ward_factor = rules[20];
	keep = vec(rules[21], rules[22]);
	radius = rules[23];
	line = rules[24];
	zone = rules[25];
	keep_hp = int64_t(rules[26]);
	required = int64_t(rules[27]);
	repairs = int64_t(rules[28]);
	w.powder_position = vec(rules[29], rules[30]);
	w.powder_hp = int64_t(rules[33]);
	w.siege_rules.powder_damage = int64_t(rules[34]);
	w.siege_rules.powder_reach = rules[35];
	w.siege_rules.fire_reach = rules[36];
	w.siege_rules.spark_reach = rules[37];
	w.siege_rules.spark_chance = rules[38];
	w.combat.fire_damage_tick = int64_t(rules[39]);
	w.combat.fire_ticks = int64_t(rules[40]);
	if (!defense.load(defense_data)) return BD_NO;
	defense.tactics_level = defense.active ? h[8] : 0;
	// A store blown up on an earlier day stays a ruin: the second defense day and every
	// imported (campaign) expedition day may start without it, and so may a yard's
	// night raid after the day that lost it.
	const bool carried = (defense.active && (defense.day == 2 || (defense.day >= 3 && !defense.raid) ||
			(defense.raid && defense.town))) ||
			(!initial.is_empty() && !(campaign.size() == 1 && campaign[0] == 0));
	if (w.powder_hp < (carried ? 0 : 1) || w.siege_rules.powder_damage < 0 || w.siege_rules.powder_reach < 0 ||
			w.combat.fire_damage_tick < 0 || w.combat.fire_ticks < 0 ||
			!bodies.configure(map.bounds, rules[41]) || !anchors.configure(map.bounds, rules[41])) return BD_NO;
	store_radius = rules[31];
	if (radius <= 0 || zone <= 0 || keep_hp <= 0 || keep_hp > keep_max_hp ||
			rules[26] != std::floor(rules[26]) || required <= 0 || repairs < 0 ||
			store_radius <= 0 || !map.bounds.has_point(keep) || !map.bounds.has_point(w.powder_position) ||
			rules[32] != 20 || map.x - line < zone + radius) return BD_NO;
	if (max_radius <= 0 || wall_rate <= 0 || wall_rate > 10 || r.crit_cap > 100 ||
			r.crit_armor_ignore < 0 || r.crit_armor_ignore > 1 || r.crit_armor_guard < 0 ||
			r.shield_projectile_factor <= 0 || r.shield_projectile_factor > 10) return BD_NO;
	if (!walls(sections, !initial.is_empty()) || !load_field_walls(field_offer) || !definitions(defs)) return BD_NO;
	if (defense.active && (!map.west || initial.is_empty() || (defense.reserve_task && !map.bounds.has_point(defense.point)))) return BD_NO;
	if (initial.is_empty()) {
		if (!spawn(actors)) return BD_NO;
	} else {
		if ((map.west != defense.active) || map.back.empty() || garrison.size() != 4 || !import_roster(actors, initial)) return BD_NO;
	}
	if (!emplacements(siege) || !mount(garrison) || !configure_morale(care) || !configure_magic(spellbook) ||
			!configure_expedition(campaign) || !configure_access(access)) return BD_NO;
	if (!initial.is_empty() && (expedition.enabled == defense.active || !restore_roster(initial))) return BD_NO;
	expedition.imported = expedition.enabled && !initial.is_empty();
	if (!initial.is_empty() && initial[0] == ROSTER_EXPEDITION_VEST) {
		// The passive belongs to exactly one imported player captain, not the
		// defender's Rally owner or another company. Morale has now resolved roles.
		if (!expedition.imported || defense.active) return BD_NO;
		int captains = 0;
		for (const auto &s : w.squads) {
			const bool captain = s.team == 1 && s.spirit.role == BattleSpirit::CAPTAIN;
			if (captain) ++captains;
			if (s.hero_vest_armor && !captain) return BD_NO;
		}
		if (captains != 1) return BD_NO;
	}
	if (!talk.load(speech,w) || (talk.active() && !expedition.imported && !defense.active)) return BD_NO;
	if (defense.active) {
		if (turrets.count != int64_t(defense.fixed_towers) || !w.machines.empty() || !w.combat.morale || !wave_setup(defense_data)) return BD_NO;
		if (!initial.is_empty() && initial[0] == ROSTER_DEFENSE_VEST) {
			// wave_setup has validated the town's single-member Rally hero.
			int captains = 0;
			for (const auto &s : w.squads) {
				if (s.team == 0 && s.spirit.role == BattleSpirit::CAPTAIN) ++captains;
				if (s.hero_vest_armor && s.key.id != defense.hero.hero) return BD_NO;
			}
			if (captains != 1) return BD_NO;
		}
	} else if (map.west) {
		if (!w.towers.empty() || !w.machines.empty() || !w.traps.empty() || roster.size() < 2 ||
				w.definitions.back().projectile != 1 || roster.back().team != 0 ||
				rules[52] < 0 || rules[52] > 16 || rules[52] != std::floor(rules[52]) ||
				rules[53] <= 14 || rules[54] < 0) return BD_NO;
		windows = int64_t(rules[52]);
		corner_z = rules[53];
		window_reach = rules[54];
	}
	w.mode = BattleState::Mode::AUTHORITATIVE;
	return BattleEvents(w).ready();
}

// One side-adjusted definition per hire type, not per decision or per soldier.
bool NativeSiegeSession::Core::definitions(const F &data) {
	if (data.is_empty() || data.size() % ROW || data.size() > ROW * 128 || !bounded(data, (1 << 18) - 1)) return BD_NO; // the widest field is TAGS
	for (int64_t i = 0; i < data.size(); i += ROW) {
		const auto *v = data.ptr() + i;
		for (int field : {TEAM, HP, ARMOR, INTERVAL, DAMAGE, BACKUP, KIND, CRIT, TAGS, GUARD, RANKS, COUNT, BOUNTY, CRYSTALS}) {
			const bool levy = field == GUARD && defense.signed_defender_drill() && v[TEAM] == 0;
			if (v[field] < (levy ? -100 : 0) || v[field] != std::floor(v[field])) return BD_NO;
		}
		if (v[TEAM] > 1 || v[HP] <= 0 || v[RADIUS] < 1 || v[RADIUS] > max_radius ||
				v[RANKS] < 1 || v[RANKS] > 128 || v[COUNT] < 1 || v[COUNT] > 128 ||
				v[SPACING] <= 0 || v[SPACING] > 1000 || v[SIGHT] <= 0 || v[INTERVAL] <= 0 || v[REACH] <= 0 ||
				v[CRIT] > 100 || v[MULT] < 1 || v[MULT] > 10 || v[PIERCE] < 0 ||
				v[PIERCE] > 1 || v[SPREAD] < 0 || v[SPREAD] > 1000 ||
				v[WALK] < 1 || v[WALK] > 100 || v[PACE] < 0.1 || v[PACE] > 2 ||
				v[VS_FLYER] < 1 || v[VS_FLYER] > 10 || v[VS_ARMOR] < 1 || v[VS_ARMOR] > 10 || v[VS_POLEARM] < 1 || v[VS_POLEARM] > 10 ||
				v[PROJECTILE_GUARD] <= 0 || v[PROJECTILE_GUARD] > 1) return BD_NO;
		auto &d = w.definitions.emplace_back();
		d.tags = uint64_t(v[TAGS]);
		constexpr uint64_t allowed = BattleEvents::INFANTRY | BattleEvents::RANGED |
				BattleEvents::SHIELD | BattleEvents::ARMORED | BattleEvents::POLEARM |
				BattleEvents::BRACE | BattleEvents::UNDEAD | BattleEvents::GUNPOWDER | BattleEvents::ELITE | BattleEvents::CAVALRY;
		constexpr uint64_t sapper_bit = 1ULL << 11;
		constexpr uint64_t fast_bit = 1ULL << 12;
		const bool sapper = (d.tags & sapper_bit) != 0;
		const bool fast = (d.tags & fast_bit) != 0;
		const bool wild = d.tags & (1ULL << 13);
		const bool saboteur = d.tags & (1ULL << 14);
		const bool burrower = d.tags & (1ULL << 15);
		const bool fear = d.tags & (1ULL << 16);
		const bool grenade = d.tags & (1ULL << 17);
		d.tags &= (1ULL << 11) - 1;
		const bool beast = defense.evacuation.beasts && v[TEAM] == 1 && wild && fear && !fast &&
				!sapper && !burrower && !saboteur && (d.tags == BattleEvents::ARMORED || d.tags == BattleEvents::FLYER);
		if ((wild && burrower) || (fear && !beast && !(d.tags & BattleEvents::UNDEAD))) return BD_NO;
		const bool mounted = d.tags & BattleEvents::CAVALRY;
		if (mounted && (d.tags & (BattleEvents::INFANTRY | BattleEvents::BRACE | BattleEvents::FLYER))) return BD_NO;
		if (v[CHARGE_BONUS] < 0 || v[CHARGE_BONUS] > 10 ||
				(v[CHARGE_BONUS] && !beast && (!mounted || (d.tags & BattleEvents::RANGED)))) return BD_NO;
		d.charge_bonus = v[CHARGE_BONUS];
		d.bounty = int64_t(v[BOUNTY]);
		d.crystals = int64_t(v[CRYSTALS]);
		for (const auto field : {VS_HORSE, VS_FOOT, VS_RANGED}) if (v[field] < 1 || v[field] > 10) return BD_NO;
		if (v[VS_HORSE] > 1) d.bonus_vs.push_back({BattleEvents::CAVALRY,v[VS_HORSE]});
		if (v[VS_FOOT] > 1) d.bonus_vs.push_back({BattleEvents::INFANTRY,v[VS_FOOT]});
		if (v[VS_RANGED] > 1) d.bonus_vs.push_back({BattleEvents::RANGED,v[VS_RANGED]});
		const bool civilian = (script.importing || (defense.evacuation.enabled && i+defense.civilian_tail()*ROW == data.size())) &&
				!v[TEAM] && !v[TAGS] && v[COUNT] == 8;
		if (!civilian && !beast && d.tags != BattleEvents::FLYER && (!(d.tags & (BattleEvents::INFANTRY | BattleEvents::CAVALRY)) || (d.tags & ~allowed))) return BD_NO;
		if ((d.tags & BattleEvents::RANGED) && (v[KIND] < 1 || v[KIND] > 3 || v[SPEED] < 1)) return BD_NO;
		if (!(d.tags & BattleEvents::RANGED) && v[KIND] != 0) return BD_NO;
		if (fear) d.tags |= BattleEvents::FEAR;
		if (grenade) {
			if (!(d.tags & BattleEvents::INFANTRY) || !(d.tags & BattleEvents::RANGED)) return BD_NO;
			d.tags |= BattleEvents::GRENADE | BattleEvents::SPECIALIST;
		}
		if (fast) d.tags |= BattleEvents::FAST;
		if (wild) d.tags |= BattleEvents::WILD;
		if (saboteur) {
			d.tags |= BattleEvents::SABOTEUR | BattleEvents::VITAL;
			if (wild) d.tags |= BattleEvents::SPECIALIST;
		}
		if (burrower) d.tags |= BattleEvents::BURROWER | BattleEvents::VITAL;
		if (sapper) {
			if (!(d.tags & BattleEvents::INFANTRY) || (d.tags & BattleEvents::RANGED)) return BD_NO;
			d.tags |= BattleEvents::SAPPER | BattleEvents::VITAL | BattleEvents::SPECIALIST;
		}
		if (v[VS_FLYER] > 1) d.bonus_vs.push_back({BattleEvents::FLYER, v[VS_FLYER]});
		if (v[VS_ARMOR] > 1) d.bonus_vs.push_back({BattleEvents::ARMORED, v[VS_ARMOR]});
		if (v[VS_POLEARM] > 1) d.bonus_vs.push_back({BattleEvents::POLEARM, v[VS_POLEARM]});
		d.damage = int64_t(v[DAMAGE]);
		d.melee_damage = int64_t(v[BACKUP]);
		d.attack_interval = int64_t(v[INTERVAL]);
		d.projectile = int64_t(v[KIND]);
		d.crit_chance = int64_t(v[CRIT]);
		d.pierce = v[PIERCE];
		d.crit_mult = v[MULT];
		d.spread = v[SPREAD];
		d.speed = v[SPEED];
		d.reach = v[REACH];
		roster.push_back({v[RADIUS], v[SIGHT], int64_t(v[ARMOR]), int64_t(v[HP]),
				int64_t(v[TEAM]), int64_t(v[GUARD]), v[PROJECTILE_GUARD], v[WALK], v[PACE], v[SPACING], int64_t(v[RANKS]), int64_t(v[COUNT])});
	}
	return true;
}

Vector2 NativeSiegeSession::Core::slot(const BattleSquad &s, const Definition &d, size_t files, size_t n) const {
	// An unassigned hire or relief slot has no entry in the active orders table.
	const auto spacing = s.key.id > 0 ? formation_spacing(size_t(s.key.id-1), d) : d.spacing;
	const double lateral = (double(n % files) - double(files - 1) * 0.5) * spacing;
	const Vector2 right(-s.facing.y, s.facing.x);
	return s.anchor + right * real_t(lateral) - s.facing * real_t(double(n / files) * spacing);
}

bool NativeSiegeSession::Core::airborne(const BattleActor &a) const {
	return (w.definitions[size_t(a.def_id)].tags & BattleEvents::FLYER) != 0;
}

bool NativeSiegeSession::Core::spawn(const F &data) {
	// Squad ids and soldier ids are independent, immutable and assigned in
	// hire order. The arena does not move when a formation closes ranks.
	if (data.is_empty() || data.size() % 4 || data.size() > 4 * MAX_ACTORS || !bounded(data)) return BD_NO;
	int teams = 0;
	for (int64_t i = 0; i < data.size(); i += 4) {
		if (data[i] < 0 || data[i] != std::floor(data[i]) || size_t(data[i]) >= roster.size()) return BD_NO;
		const auto &d = roster[size_t(data[i])];
		auto anchor = vec(data[i + 1], data[i + 2]);
		const int64_t count = int64_t(data[i + 3]);
		if (!map.bounds.has_point(anchor) || count <= 0 || count > d.size ||
				double(count) != data[i + 3] || int64_t(w.actors.size()) + count > MAX_ACTORS) return BD_NO;
		teams |= 1 << d.team;
		if (!enlist(size_t(data[i]), anchor, count)) return BD_NO;
	}
	return teams == 3;
}

// Both bootstrap and later reinforcements append to the same stable-ID arenas.
// No pointers into these vectors may survive between steps.
bool NativeSiegeSession::Core::enlist(size_t type, godot::Vector2 anchor, int64_t count, godot::Vector2 facing, int layout) {
	const auto &d = roster[type];
	const bool flying = (w.definitions[type].tags & BattleEvents::FLYER) != 0;
	if (!flying && water.active()) anchor = water.dry(anchor, d.radius);
	anchors.insert_team(anchor, w.squads.size(), d.team);
	auto &s = w.squads.emplace_back();
	s.key = {int64_t(w.squads.size()), w.generation};
	s.hunter = (w.definitions[type].tags & BattleEvents::HUNTER) != 0;
	s.team = d.team;
	s.drill.guard_percent = d.guard;
	s.think_now = true;
	s.anchor = s.previous = anchor;
	s.facing = facing == godot::Vector2() ?
			vec(d.team == 0 || (defense.active && anchor.x < map.rear) ? 1 : -1, 0) : facing.normalized();
	s.projectile_damage_factor = d.projectile_guard;
	auto &o = orders.emplace_back();
	// FormationDef.Kind: 1 = loose files, 2 = turtle.
	if (layout == 1 || layout == 2) {
		o.layout = layout;
		s.projectile_damage_factor = layouts[size_t(layout)].cover;
	}
	o.files = size_t((count + d.ranks - 1) / d.ranks);
	for (size_t n = 0; n < size_t(count); ++n) {
		auto pos = slot(s, d, o.files, n);
		if (!flying && water.active()) pos = water.step(anchor, pos.clamp(w.combat.field_min, w.combat.field_max), d.radius);
		if (facing != godot::Vector2()) pos = pos.clamp(w.combat.field_min, w.combat.field_max);
		else if (!map.bounds.has_point(pos)) {
			// A group anchored at the field's edge keeps its files inside it (it used to abort).
			const godot::Vector2 margin(real_t(d.radius), real_t(d.radius));
			pos = pos.clamp(map.bounds.position + margin, map.bounds.get_end() - margin);
			if (!map.bounds.has_point(pos)) return BD_NO;
		}
		if (const auto wall = map.half + d.radius; std::abs(double(pos.x) - map.x) < wall) {
			// A column at a side wall gathers on open ground past the corner, where the front's
			// line has no masonry: its files close up on the squad's side of that line.
			if (facing.y == 0) return BD_NO;
			pos.x = real_t(map.x + (anchor.x < map.x ? -wall : wall));
		}
		for (const auto &box : map.ring) if (box.grow(real_t(d.radius)).has_point(pos)) return BD_NO;
		max_body_radius = std::max(max_body_radius, d.radius);
		bodies.insert_team(pos, w.actors.size(), d.team);
		const BattleKey key{int64_t(w.actors.size()) + 1, w.generation};
		s.members.push_back(key);
		auto &a = w.actors.emplace_back();
		a.key = key;
		a.squad_id = s.key.id;
		a.position = pos;
		a.team = d.team;
		a.def_id = int64_t(type);
		a.hp = a.max_hp = d.hp;
		a.radius = d.radius;
		a.armor = d.armor;
		a.alive = true;
		motion.emplace_back().previous = pos;
	}
	return true;
}

bool NativeSiegeSession::undo(int64_t generation) {
	if (generation <= 0 || core_.w.generation != uint64_t(generation)) return BD_NO;
	if (!armed_) return !core_.w.aborted; // refused before anything changed
	core_ = spare_;
	armed_ = false;
	return true;
}

bool NativeSiegeSession::step(int64_t generation, int64_t tick, const I &commands) {
	const auto &w = core_.w;
	armed_ = false;
	// Never consume a command or make an unsupported purchase on
	// the refused tick.
	if ((core_.raid_hire_state.enabled && core_.morale.types != core_.roster.size()) ||
			(core_.defense.active && (!core_.defense.ready || !core_.defense_order(commands))) ||
			generation <= 0 || w.generation != uint64_t(generation) ||
			w.mode != BattleState::Mode::AUTHORITATIVE || w.aborted ||
			messages_.size() >= DISPLAY_HIGH_WATER ||
			core_.winner == 1 || (core_.winner == 0 && (w.supplies >= 0 || w.tick >= core_.night_end)) || tick != w.tick + 1) {
		++rejected_;
		return BD_NO;
	}
	if (!commands.is_empty()) {
		spare_ = core_; // keeps its storage: no allocation once the battle has its size
		armed_ = true;
	}
	auto &d = core_.defense;
	// World applies orders before the director buys troops. A gate order can
	// invalidate even the opening plan cached at bootstrap. Preview the same
	// latch transition on the planning map; a refused plan must not consume
	// the command, mutate the live gate or increment the passage revision.
	const auto gate = d.active ? Core::gate_packet(commands) : I{};
	// Gold given to the enemy counts from this very tick: also in the wave it plans now.
	const auto gift = d.active ? Core::trial_gift(commands) : 0;
	d.budget += gift;
	d.ceiling += gift;
	const auto refuse = [&]() {
		d.budget -= gift;
		d.ceiling -= gift;
		++rejected_;
		return false;
	};
	if (d.active && !core_.script.exact && (d.waves || !gate.is_empty() || gift) && d.waves < d.wave_count && d.next == tick) {
		DefensePlan plan;
		const auto wave = [&](const siege_shadow::Map &ground) {
			if (plan.make(d,w,ground)) return true;
			// Never replace Hard Story tactics with the legacy plain plan.
			if (d.hard_story || d.ordered_faction_ruses) return false;
			plan = {};
			plan.plain = true;
			return plan.make(d,w,ground);
		};
		if (!gate.is_empty()) {
			auto preview = core_.map;
			if (gate.size() == 2) core_.preview_gate(gate,preview);
			else {
				// ORDER_LIST takes effect in its given order. Keep both latch bits
				// between commands: OPEN + RAISE changes neither passability alone
				// when the leaves and the grate initially both block the gate.
				auto pending = core_.latches;
				bool ring_changed = false;
				for (int64_t i=0;i<gate.size();i+=2) {
					const auto op = gate[i], id = gate[i+1];
					auto &latch = pending[size_t(id)];
					if (!core_.gate_change(id,op==OPEN || op==CLOSE,op==OPEN || op==RAISE,latch)) continue;
					auto &part = curtain::segment(preview,size_t(id));
					const bool passable = latch.leaves && latch.raised;
					ring_changed |= part.open != passable && size_t(id) >= preview.front.size();
					part.open = passable;
				}
				if (ring_changed) preview.rebuild_ring();
			}
			if (!wave(preview)) return refuse();
		} else if (!wave(core_.map)) return refuse();
		// A field that is full takes fewer newcomers: it never ends the battle.
		Core::trial_trim(d,core_.roster,plan,MAX_ACTORS-Core::TRIAL_ROOM-int64_t(w.actors.size()));
		size_t count = w.actors.size();
		for (const auto &e : plan.entries) {
			if (e.engine) continue;
			const auto type = d.troops[size_t(e.kind)].type;
			if (type < 0) return refuse();
			count += size_t(core_.roster[size_t(type)].size);
		}
		if (count>MAX_ACTORS) return refuse();
		d.wave = std::move(plan);
	}
	if (!(core_.winner == 0 ? core_.night_step(commands) : core_.advance(commands))) {
		return refuse();
	}
#ifdef DEBUG_ENABLED
	if (fail_next_ && (dead_ || !commands.is_empty())) {
		fail_next_ = dead_;
		core_.w.aborted = true;
		return refuse();
	}
#endif
	armed_ = false;
	if (!commands.is_empty()) {
		const auto op = commands[0];
		const bool wide = (op >= MOVE && op <= RETREAT) || op == ADVANCE_ENGINE || op == BUILD_CAMP || op == MOUNT;
		const auto support = core_.expedition_support_count(commands, tick);
		committed_commands_ += support > 0 ? support : (op == SQUAD_BATCH ? commands[1] :
				(op == TRIAL ? commands.size() / 4 : op == DEFENSE_PAIR ? 2 : op == ORDER_LIST ? commands[1] : (op >= LINE_MOVE ? 1 : commands.size() / (wide ? 4 : 2))));
	}
	if (w.publish) publish_events();
	event_count_ += int64_t(w.events.size());
	for (const auto &e : w.events) {
		if (e.kind == BattleEvents::DIED && (e.source_team == 0 || e.source_team == 1)) {
			++lost_[e.source_team];
		}
	}
	return true;
}

// Read-only publication. Float/double fields use raw IEEE bits, not the rounded
// checksum used by replays. Old snapshots cannot mutate or alias the owner.
NativeSiegeSession::I NativeSiegeSession::snapshot() const {
	I out;
	const auto &c = core_;
	const auto &w = c.w;
	if (w.mode != BattleState::Mode::AUTHORITATIVE || w.aborted) return out;
	std::vector<int64_t> values;
	values.reserve(20 + w.actors.size() * 33 + (w.events.size() + w.projectiles.size()) * 14);
	const auto put = [&](std::initializer_list<int64_t> list) {
		values.insert(values.end(), list);
	};
	put({owner_version(), int64_t(w.generation), w.tick, int64_t(w.rng_state), c.winner,
			c.winner < 0 ? 0 : (c.winner == 0 && w.supplies < 0 && w.tick < c.night_end ? 1 : 2), c.night_end, c.latches[size_t(c.gate)].leaves, c.latches[size_t(c.gate)].raised,
			c.keep_hp, c.held, c.night_repair, w.powder_hp, w.powder_heat,
			int64_t(c.map.pieces())});
	for (const auto &s : w.sections) if (!s.field) put({s.hp, s.heat_until});
	for (const auto &wall : c.ramparts.walls) {
		const auto &half = w.sections[wall.section];
		if (half.hp > 0) put({wall.id, half.hp, half.max_hp, wall.level});
	}
	const auto count = values.size();
	values.push_back(0);
	int64_t live = 0;
	for (size_t i = 0; i < w.actors.size(); ++i) {
		const auto &b = w.actors[i];
		if (!b.alive) continue;
		const auto group = size_t(b.squad_id - 1);
		const auto &s = w.squads[group];
		const auto &o = c.orders[group];
		const auto &m = c.motion[i];
		++live;
		put({b.key.id, b.team, b.hp, b.max_hp, b.squad_id, bits(b.position.x), bits(b.position.y),
				bits(b.z), bits(b.velocity.x), bits(b.velocity.y), b.target_id, b.run_ticks, b.still_ticks,
				b.cooldown_ticks, b.engaged_ticks, m.withdrawal ? m.withdrawal : (m.attacking ? 2 : (m.moving ? 1 : (m.bracing ? 3 : 0))), s.key.id, bits(s.anchor.x),
				bits(s.anchor.y), bits(s.facing.x), bits(s.facing.y), o.target, s.thought_tick,
				s.updated_pass, s.think_now, s.settled, s.contact_until, s.shock, o.hold_fire ? 2 : (o.volley ? 1 : 0),
			o.mode, o.seeking ? 3 : (o.retreat ? 4 : (o.focus > 0 ? 2 : (o.marching ? 1 : 0))), bits(s.previous.x), bits(s.previous.y), b.slow_until, bits(b.slow_factor)});
	}
	values[count] = live;
	put({int64_t(w.projectiles.size())});
	for (const auto &p : w.projectiles) {
		put({p.key.id, p.source.id, p.team, p.kind, p.launch_tick, p.arrive_tick, p.crit_aim,
				bits(p.origin.x), bits(p.origin.y), bits(p.target.x), bits(p.target.y),
				bits(p.origin_height), bits(p.target_height), bits(p.arc_height)});
	}
	put({int64_t(w.corpses.size())});
	for (const auto &body : w.corpses) put({body.team, body.tick, bits(body.position.x), bits(body.position.y)});
	put({int64_t(w.events.size())});
	for (const auto &e : w.events) {
		put({e.kind, e.source.id, e.source_team, e.target.id, e.amount, bits(e.origin.x),
				bits(e.origin.y), bits(e.position.x), bits(e.position.y), bits(e.source_z),
				bits(e.target_z), e.ranged, e.critical, e.projectile_kind});
	}
	put({int64_t(w.towers.size())});
	for (const auto &t : w.towers) {
		put({t.key.id, t.section, t.look, t.hp, t.struck_until, t.heat_until, t.ready_at, t.aim});
	}
	if (std::any_of(w.towers.begin(), w.towers.end(), [](const auto &t) { return t.focus_engine > 0; })) {
		put({0x42415454}); // A pending, explicit battery order is part of the replay proof.
		for (const auto &t : w.towers) put({t.focus_engine});
	}
	put({int64_t(w.machines.size())});
	for (const auto &m : w.machines) {
		put({m.key.id, m.look, m.target_section, bits(m.position.x), bits(m.position.y), m.phase,
				m.hp, m.ready_at, m.heat_until, m.shots, m.slow_until, m.marked_until, m.ordered,
				bits(m.march_x), bits(m.march_speed), m.bearers, m.moved_at, m.aim.generation ? m.aim.id : 1 << 30,
				m.aim_moves});
	}
	put({int64_t(w.traps.size())});
	for (const auto &t : w.traps) put({t.key.id, t.hp, t.ready_at, t.heat_until, t.hp == 0});
	put({int64_t(w.salvos.size())});
	for (const auto &p : w.salvos) {
		put({p.kind, p.team, bits(p.origin.x), bits(p.origin.y), bits(p.point.x), bits(p.point.y),
				p.start, p.due, p.section.id, p.target.id, p.damage, bits(p.radius), p.bounces, p.lob, p.arrow,
				p.effect, bits(p.elevation), p.skewer, bits(p.skewer_from.x), bits(p.skewer_from.y),
				bits(p.pierce), p.shock, p.look, bits(p.weapon_side), int64_t(p.bonus_vs.size())});
		for (const auto &bonus : p.bonus_vs) put({int64_t(bonus.mask), bits(bonus.factor)});
	}
	for (const auto &a : w.actors) if (a.alive) put({c.public_section(w.squads[size_t(a.squad_id - 1)].wall_section)});
	for (size_t i = 0; i < w.actors.size(); ++i) {
		if (!w.actors[i].alive) continue;
		const auto &m = c.motion[i];
		put({bits(m.shoved.x), bits(m.shoved.y), bits(m.carry.x), bits(m.carry.y),
				bits(m.later.x), bits(m.later.y), bits(m.last.x), bits(m.last.y)});
	}
	if (!c.map.back.empty()) {
		for (int j = 0; j < 4; ++j) put({c.corner_ready[j], c.corner_shot[j]});
	}
	if (!c.map.back.empty() || c.water.river()) {
		for (const auto &s : w.sections) if (s.flammable_gate && (s.front || c.map.west)) {
			const auto &l = c.latches[size_t(s.key.id)];
			put({s.key.id, l.leaves, l.raised});
		}
	}
	if (!c.map.back.empty()) {
		for (const auto &a : w.actors) if (a.alive) {
			const auto &modules = w.squads[size_t(a.squad_id - 1)].wall_modules;
			values.push_back(int64_t(modules.size()));
			for (auto id : modules) values.push_back(c.public_section(id));
		}
	}
	if (w.combat.morale) {
		put({c.morale.routed_since[0],c.morale.routed_since[1]});
		for (const auto &a : w.actors) if (a.alive) values.push_back(a.withdrawing);
		for (const auto &s : w.squads) {
			const auto &m = s.spirit;
			if (!s.members.empty()) put({s.key.id,m.resolve,m.led,s.routed,m.broken,m.routed_at,m.calm,m.rallies,m.rally_until,m.alarm});
		}
		for (const auto &s : w.squads) if (s.spirit.escaped) put({s.key.id,s.spirit.escaped});
		for (const auto &a : w.actors) if (a.alive) values.push_back(a.cursed_until);
		for (const auto &s : w.squads) if (!s.members.empty()) put({s.surge_at,s.surge_until,s.support_ready,s.melee_ticks,s.recharge_until,bits(s.recharge_point.x),bits(s.recharge_point.y)});
	}
	if (w.combat.rewards) put({w.supplies,w.powder_spent,w.warehouse_lost,w.kills,w.bounty,w.crystals,w.shooter_gold});
	if (c.expedition.enabled) {
		const auto &e = c.expedition;
		const auto &camp = c.camp_works;
		put({w.defender_powder, camp.spent, camp.stock});
		for (auto id : camp.ids) values.push_back(id);
		put({e.bought, e.gold - e.spent, e.spent, e.room - int64_t(e.hired.size()), int64_t(e.hired.size())});
		values.insert(values.end(), e.hired.begin(), e.hired.end());
		for (const auto i : e.patrols) put({int64_t(i + 1), w.squads[i].members.empty() ? -1 : c.orders[i].task});
	}
	if (c.expedition.enabled) {
		for (const auto &part : w.sections) put({part.captured ? 1 : 0});
		for (size_t j = 0; j < w.squads.size(); ++j) {
			const auto &s = w.squads[j];
			if (!s.members.empty()) put({s.climb_machine, s.climb_at, s.wall_since, c.orders[j].wall_place, s.engine_ready});
		}
	}
	if (c.relief_deadline) put({c.relief_deadline, c.relief_complete, int64_t(c.relief.size())});
	c.defense.record(values);
	if (c.defense.raid) put({w.combat.smoke_until,bits(w.combat.smoke.x),bits(w.combat.smoke.y)});
	if (c.defense.active) {
		const auto &q = c.defense.incident;
		put({w.find.amount,w.find.ready,q.fallen,q.lost,q.king_at,q.arrived});
		if (c.defense.well.enabled) put({c.defense.well.taint, c.defense.well.lost()});
		if (c.defense.evacuation.enabled) put({c.defense.evacuation.started,c.defense.evacuation.escaped});
		if (c.defense.ram_objective) {
			const auto id = c.defense.boss_engine;
			put({id, id > 0 && size_t(id) <= w.machines.size() && w.machines[size_t(id-1)].phase < BattleMachine::SPENT});
		}
		if (c.defense.marshal.enabled) {
			const auto &chief = c.defense.marshal;
			const bool alive = chief.squad > 0 && !w.squads[size_t(chief.squad-1)].members.empty();
			put({chief.squad,alive,alive && chief.enraged});
		}
		// The stable company snapshot has two reserved fields even
		// when no barn exists; display and receipts omit that objective.
		if (c.defense.barn.gold || c.defense.company.enabled) put({c.defense.barn.gold,c.defense.barn.taken});
		if (c.defense.company.enabled) {
			const auto &d = c.defense;
			put({d.waves ? d.company.count : 0});
			if (d.waves) {
				for (int i=0; i<d.company.count; ++i) put({d.company.picks[size_t(i)],i/2});
			}
			const auto amount = values.size();
			put({0});
			for (const auto &a : d.company.slots) {
				if (a.captain <= 0 || w.squads[size_t(a.captain-1)].members.empty()) continue;
				++values[amount];
				put({a.captain,a.escort,a.cry_ready});
			}
		} else if (c.defense.oathbound()) {
			const auto &d = c.defense;
			put({d.waves ? (d.war_first ? 31 : 13) : 0});
			for (int slot=0; slot<2; ++slot) {
				const auto &officer = d.officer(slot);
				const bool alive = officer.captain > 0 && !w.squads[size_t(officer.captain-1)].members.empty();
				put({alive ? officer.captain : -1,alive ? officer.escort : -1,alive ? officer.cry_ready : 0});
			}
		}
		if (c.defense.hard_story || c.defense.single_officer_templates) {
			const auto &d = c.defense;
			const auto &officer = d.drill;
			const bool alive = officer.captain > 0 && !w.squads[size_t(officer.captain-1)].members.empty();
			put({d.waves ? d.single_officer_kind()+1 : 0,alive ? officer.captain : -1,
				alive ? officer.escort : -1,alive ? officer.cry_ready : 0});
		}
		if (c.defense.ordered_ruses()) {
			const auto &d = c.defense;
			put({d.waves ? d.wave.reserve_gold : 0, d.veteran.last_release_at});
			const auto ruse = !d.waves ? 0 : d.wave.reserve_at ? 3 : d.wave.split_lane<0 ? 0 : d.wave.wheel ? 1 : 2;
			put({ruse});
			if (ruse) {
				if (ruse != 3) put({d.split.origin,d.wave.split_lane,d.split.target < 0});
				put({int64_t(d.split.soldiers.size())});
				for (auto i : d.split.soldiers) values.push_back(w.squads[i].key.id);
				put({int64_t(d.split.machines.size())});
				for (auto i : d.split.machines) values.push_back(w.machines[i].key.id);
			}
		} else if (!c.defense.barn.armed || c.defense.drill.cry_ticks) {
			const auto &drill = c.defense.drill;
			const bool alive = drill.captain > 0 && !w.squads[size_t(drill.captain-1)].members.empty();
			const auto planned = w.tick > 0 && drill.kind >= 0 ? (drill.cry_ticks ? 3 : drill.bulwark_rallies ? 2 : 1) : 0;
			put({planned, alive ? drill.captain : -1, alive ? drill.escort : -1});
			if (c.defense.veteran.reserve_delay)
				put({w.tick ? c.defense.wave.reserve_gold : 0, c.defense.veteran.last_release_at});
			// A cold typed roster has not published its roll. Reserve the same zero
			// slot for every role until its officer actually enters the field.
			if (c.defense.typed_barn_officer() || drill.cry_ticks || c.defense.evacuation.enabled || c.defense.single_officer_templates)
				put({alive ? drill.cry_ready : 0});
			if (c.defense.oaths == 1) {
				const auto &d = c.defense;
				const bool split = d.waves && d.wave.split_lane >= 0;
				put({split});
				if (split) {
					put({d.split.origin,d.wave.split_lane,d.split.target < 0,int64_t(d.split.soldiers.size())});
					for (auto i : d.split.soldiers) values.push_back(w.squads[i].key.id);
					values.push_back(int64_t(d.split.machines.size()));
					for (auto i : d.split.machines) values.push_back(w.machines[i].key.id);
				}
			}
		}
		for (size_t i = 0; i < w.squads.size(); ++i) {
			const auto &s = w.squads[i];
			if (s.team || s.members.empty()) continue;
			const auto &m = c.orders[i].wave;
			put({m.grace_until,m.royal});
			if (m.royal) put({bits(m.marker.x),bits(m.marker.y),bits(m.pace)});
		}
	}
	if (!c.defense.yard.empty()) {
		for (const auto &b : c.defense.yard) put({b.name,bits(b.point.x),bits(b.point.y),b.hp});
		values.push_back(int64_t(c.defense.sabotaged.size()));
		for (const auto name : c.defense.sabotaged) values.push_back(name);
	}
	if (c.defense.hollow) values.push_back(c.front_abilities.raised);
	if (!c.defense.horde && (c.front_abilities.tunnel_ticks || c.defense.barons())) {
		values.push_back(c.front_abilities.raised);
		for (const auto &n : w.notices) {
			if (n.kind == BattleNotice::TUNNEL) put({1, n.section + 1});
			if (n.kind == BattleNotice::RAISED) put({2, 0});
		}
		values.push_back(0);
	}
	if (c.front_abilities.tunnel_ticks || c.defense.barons()) {
		for (size_t i=0;i<w.squads.size();++i) if (!w.squads[i].members.empty())
			put({c.orders[i].tunnel_open, c.orders[i].tunnel_ready});
	}
	c.talk.record(w,values);
	std::vector<int64_t> frontages;
	for (size_t i=0;i<w.squads.size();++i) {
		if (w.squads[i].members.empty()) continue;
		const auto &o = c.orders[i];
		if (o.frontage) frontages.insert(frontages.end(),{w.squads[i].key.id,0,int64_t(o.frontage)});
		for (size_t k=0;k<o.next.size();++k)
			if (o.next[k].frontage) frontages.insert(frontages.end(),{
					w.squads[i].key.id,int64_t(k+1),int64_t(o.next[k].frontage)});
	}
	// Existing proofs are unchanged until an actual resized line is issued.
	if (!frontages.empty()) {
		put({0x46524f4e,int64_t(frontages.size()/3)});
		values.insert(values.end(),frontages.begin(),frontages.end());
	}
	int64_t walkers = 0;
	for (const auto &s : w.squads) if (!s.members.empty() && !s.wall_walk_path.empty()) ++walkers;
	// No impact on old proofs: only an actual in-flight wall transfer
	// includes the deterministic corridor and the authored destination.
	if (walkers) {
		put({0x57414c4b,walkers});
		for (const auto &s : w.squads) {
			if (s.members.empty() || s.wall_walk_path.empty()) continue;
			put({s.key.id,s.wall_walk_target,bits(s.wall_walk_end.x),bits(s.wall_walk_end.y),int64_t(s.wall_walk_path.size())});
			values.insert(values.end(),s.wall_walk_path.begin(),s.wall_walk_path.end());
		}
	}
	if (w.tick > 0 && c.script.enabled) {
		for (const auto &m : c.script.marches) values.push_back(m.squads);
		for (const auto value : c.script_record()) values.push_back(value);
		if (c.script.exact) {
			put({0x4558504c}); // exact plan, old recordings keep the original proof
			for (const auto value : c.script_plan_record()) values.push_back(value);
			for (size_t i=0;i<w.squads.size();++i) {
				const auto &order = c.orders[i].wave;
				if (!order.script_stage_until || w.squads[i].members.empty()) continue;
				put({w.squads[i].key.id,order.script_stage_until,bits(order.marker.x),bits(order.marker.y)});
			}
		}
	}
	if (w.tick > 0 && !c.player_officer_links.empty()) {
		put({0x4f464652,int64_t(c.player_officer_links.size())});
		for (const auto &link : c.player_officer_links) {
			const auto &s = w.squads[link.company];
			put({link.identity, int64_t(link.figure)+1, int64_t(link.company)+1,
					link.live_resolve, link.live_steady, link.live_damage, link.live_guard,
					link.rally_used, s.officer_aim_used, s.officer_charge_used});
		}
	}
	// No marker for an ordinary roster or a fallen hero.
	for (const auto &s : w.squads)
		if (!s.members.empty() && s.hero_vest_armor) put({0x56455354,s.key.id,s.hero_vest_armor});
	out.resize(int64_t(values.size()));
	std::memcpy(out.ptrw(), values.data(), values.size() * sizeof(int64_t));
	return out;
}

Dictionary NativeSiegeSession::frame() const {
	const auto &w = core_.w;
	Dictionary result;
	if (w.mode == BattleState::Mode::PROPOSAL) return result;
	result["version"] = owner_version();
	result["generation"] = int64_t(w.generation);
	result["tick"] = w.tick;
	result["aborted"] = w.aborted;
	result["rejected"] = rejected_;
	if (w.aborted) return result;
	result["winner"] = core_.winner;
	result["commands"] = committed_commands_;
	result["events"] = event_count_;
	result["defenders_lost"] = lost_[0];
	result["attackers_lost"] = lost_[1];
	const auto data = snapshot();
	result["snapshot"] = data;
	result["snapshot_hash"] = int64_t(Variant(data).hash());
	if (core_.defense.active && w.tick == 0) {
		result["defense_display"] = 1;
		result["defense_revision"] = 1; // Respect SquadCadence on sapper continuations.
		if (core_.defense.ready) result["first_wave"] = core_.defense.wave.trace();
	}
	return result;
}
} // namespace blackday
