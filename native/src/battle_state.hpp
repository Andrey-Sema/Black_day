#pragma once
#include "battle_morale.hpp"
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/rect2.hpp>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <vector>

namespace blackday {
// Hard ceilings of one battle. Raised above the GDScript simulation's:
// SiegeSession.MAX_UNITS and SiegeSession.Defense.Town.MAX_SITES mirror them.
// MAX_ACTORS counts everyone who ever took the field, the fallen included: 3000 men who
// fight at once and the waves of a long day.
constexpr int64_t MAX_ACTORS = 16000;
// Far above what a battle needs: they only stop a broken packet (docs/CORE_SANDBOX.md).
constexpr int64_t MAX_MACHINES = 64; // at the start; SiegeSession.MAX_MACHINES
constexpr int64_t MAX_WALLS = 2048;
constexpr int64_t MAX_ORDER = 4 * MAX_ACTORS; // numbers in one order
constexpr int64_t MAX_YARD_SITES = 128;

// Where the owner last said no: every `return BD_NO;` leaves its place here, so the last ones
// spell the way out of a refused bootstrap or tick (NativeSiegeSession::last_refusal). They are
// notes for a report, never read by a rule.
struct RefusalTrail {
	static constexpr uint32_t SIZE = 64;
	static inline std::atomic<uint32_t> head{0};
	static inline std::atomic<const char *> places[SIZE]{};

	// Optional trace of one synchronous admission call. Do not clear the shared ring:
	// another battle may be ticking. Capture observes only the calling thread.
	static constexpr uint32_t CAPTURE_SIZE = 8;
	struct Capture {
		int64_t ticket;
		uint32_t count;
		const char *places[CAPTURE_SIZE];
	};
	static inline std::atomic<int64_t> capture_ticket{0};
	static inline thread_local Capture capture{};

	static bool note(const char *place) {
		if (capture.ticket) capture.places[capture.count++ % CAPTURE_SIZE] = place;
		const auto at = head.load(std::memory_order_relaxed);
		places[at % SIZE].store(place, std::memory_order_relaxed);
		head.store(at + 1, std::memory_order_relaxed);
		return false;
	}
};
#define BD_TEXT_OF(x) #x
#define BD_TEXT(x) BD_TEXT_OF(x)
#define BD_NO (::blackday::RefusalTrail::note(__FILE__ ":" BD_TEXT(__LINE__)))

// Simulation ids are stable, storage slots need not be. A deferred command or event
// never resolves an old id against its replacement.
struct BattleKey {
	int64_t id = -1;
	uint64_t generation = 0;

	bool operator==(const BattleKey &other) const {
		return id == other.id && generation == other.generation;
	}
	bool operator!=(const BattleKey &other) const { return !(*this == other); }
};

// Immutable, side-adjusted definitions, indexed by def_id. Tag bits are assigned once
// at load time; never derive them from unordered table iteration.
struct BattleDefinition {
	int64_t attack_interval = 0;
	int64_t damage = 0, melee_damage = 0, projectile = 0, crit_chance = 0;
	int64_t bounty = 0, crystals = 0;
	double pierce = 0, crit_mult = 1, spread = 0, speed = 0, reach = 0, charge_bonus = 0;
	uint64_t tags = 0;
	struct Bonus { uint64_t mask; double factor; };
	std::vector<Bonus> bonus_vs;
	bool lucky = false;
};

struct BattleCombatRules {
	int64_t smoke_until = 0;
	double smoke_radius = 0, smoke_spread = 0;
	godot::Vector2 smoke;
	int64_t bearer_armor = 0;
	double bearer_health = 0;
	int64_t crit_aim_ticks = 0, crit_aimed = 0, crit_cap = 0, crit_busy = 0, crit_flank = 0;
	int64_t crit_rear = 0, crit_broken = 0, crit_elite_guard = 0, crit_shock = 0, crit_shock_cap = 0;
	int64_t powder_cost = 0, crystal_cap = 0, supply_armor = 0, player_team = 0;
	int64_t charge_shock = 0, charge_shock_cap = 0;
	double crit_far_share = 0, crit_armor_guard = 0, crit_armor_ignore = 0, guard_damage_factor = 1;
	double mounted_guard_factor = 1, arrow_ward_factor = 1, shield_projectile_factor = 1;
	double cavalry_missile_factor = 1;
	godot::Vector2 field_min, field_max;
	double ward_range = 0, ward_damage_factor = 1, frost_slow = 1;
	double fire_radius = 0, grenade_radius = 0, mage_radius = 0;
	int64_t frost_ticks = 0, curse_ticks = 0, curse_shock = 0, curse_shock_cap = 0;
	int64_t fire_damage = 0, fire_warded = 0, grenade_damage = 0, mage_damage = 0, mage_warded = 0;
	int64_t surge_shots = 1, patriarch_volley = 1, patriarch_splash_percent = 100;
	int64_t miss_percent = 0, moving_miss_percent = 0;
	double miss_scatter = 0;
	double wind_max = 0, wind_share = 0, rain_misfire = 0;
	bool guarded = false; // the test mode: the player's men, walls and keep take no harm
	int64_t wall_guard = 0, tower_repair_lock = 0, fire_damage_tick = 0, fire_ticks = 0;
	double sapper_factor = 1, mine_crowd = 0;
	int64_t mine_cost = 0;
	bool siege = false;
	bool aim_lead = true, morale = false, rewards = false;
	int64_t hero_ward = 100, hero_cleave = 0, hero_targets = 0;
	int64_t hero_targets_taught = 0; // the doctrine's extra foes in our champions' sweep
	double hero_reach = 0;
};

struct BattleSiegeRules {
	int64_t powder_damage = 0, tower_rate = 0, engine_rate = 0, tower_boost = 0;
	int64_t tower_miss = 0, frost_ticks = 0;
	double fire_reach = 0, powder_reach = 0, spark_reach = 0, spark_chance = 0;
	double arcane_ward = 1, warehouse_factor = 1, crack_chance = 0, crack_share = 0, jam_chance = 0;
	double ram_bonus = 1; // the share of a tower's extra damage to engines that a ram takes
	double frost_slow = 1, frost_shatter = 1, skewer_length = 0, skewer_width = 0;
	double engine_pace = 1, engine_aim_reach = 1;
	int64_t engine_aim_moves = 0;
};

struct BattleDrill {
	int64_t damage_percent = 0, flat_damage = 0, guard_percent = 0, armor = 0, aim_percent = 0;
	int64_t crit = 0, powder_save = 0, school_crit = 0, shot_percent = 0, kill_gold = 0;
	int64_t extra_reach = 0, undead_ward = 0;
	// A book of the art of war: the morale blows are this many percent weaker (TownDrill).
	int64_t steady = 0;
	int64_t engine_percent = 0; // blows and shots at engines (BowSchool.engine_damage)
};

struct BattleActor {
	BattleKey key;
	int64_t squad_id = -1;
	int64_t def_id = -1;
	int64_t hp = 0;
	int64_t max_hp = 0;
	int64_t armor = 0;
	int64_t team = -1;
	bool alive = false;
	godot::Vector2 position;
	double z = 0;
	int64_t engaged_ticks = 0;
	double radius = 0;
	godot::Vector2 velocity;
	int64_t target_id = -1, run_ticks = 0, still_ticks = 0, cursed_until = 0;
	bool withdrawing = false, campaign_officer = false;
	int64_t slow_until = 0, cooldown_ticks = 0;
	double slow_factor = 1;
};

struct BattleSection {
	BattleKey key;
	int64_t hp = 0;
	int64_t max_hp = 0;
	uint32_t flags = 0;
	godot::Vector2 center, band;
	double deep = 0; // of a ring module: its masonry behind the curtain (siege_shadow::Segment)
	uint8_t occupation = 0;
	bool captured = false, horizontal = false, field = false;
	int64_t tower_bonus = 0, heat_until = 0;
	bool flammable_gate = false, front = true, open_gate = false;
	bool closed = false; // the castle's own tower stands at the parapet: no ladder reaches the walk
	bool bare = false; // the tower takes the whole walk: no places either
	bool no_ladder() const { return tower_bonus || closed; }
	bool built_over() const { return tower_bonus || bare; }
};

struct BattleSquad {
	BattleKey key;
	godot::Vector2 anchor, previous, facing;
	int64_t straggler_wait = 0;
	int64_t thought_pass = -1;
	int64_t thought_tick = -1;
	int64_t updated_pass = -1;
	bool settled = false, think_now = false;
	int64_t contact_until = -1, shock = 0;
	int64_t guard_until = 0;
	double projectile_damage_factor = 1;
	bool routed = false;
	BattleSpirit spirit;
	int64_t surge_until = 0, team = -1;
	int64_t melee_ticks = 0, recharge_until = 0;
	godot::Vector2 recharge_point;
	int64_t surge_at = 0, support_ready = 0;
	bool hunter = false;
	BattleDrill drill;
	int64_t officer_aim = 0, officer_engine = 0, officer_charge = 0;
	bool officer_aim_used = false, officer_charge_used = false;
	int64_t hero_bonus = 0, veteran_resolve = 0;
	int64_t hero_vest_armor = 0; // paid steel vest, not unit armor or drill
	int64_t hero_aura_reach = 100; // percent of the common reach: a paragon commands further
	int64_t hero_aura = 0; // Leadership.aura_of: the resolve a legend lends to allies in reach
	// A named squad's grade from its experience (SimSquad.veteran_grade, 0..3) and the morale
	// support it brings (grade x morale.veteran_support).
	int64_t veteran_grade = 0, veteran_support = 0;
	int64_t wall_section = -1;
	int64_t carried_engine = -1;
	int64_t climb_machine = -1, climb_at = 0, wall_since = 0, engine_ready = 0;
	std::vector<int64_t> wall_modules, wall_walk_path;
	int64_t wall_walk_target = -1;
	godot::Vector2 wall_walk_end;
	bool shared_wall_slots = false;
	std::vector<BattleKey> members;
};

struct BattleMachine {
	enum Phase { APPROACH, WORK, ACCESS, SPENT, DESTROYED };
	BattleKey key;
	godot::Vector2 position;
	int64_t hp = 0, slow_until = 0, heat_until = 0, bearers = -1;
	double cover = 1;
	Phase phase = APPROACH;
	bool wood = false;
	enum Action { ACCESS_WORK, RAM, DIG, BLAST, GATE_BLAST, LOB, BOLT, BALL, CAMP };
	Action action = CAMP;
	int64_t target_section = -1, marked_until = 0, moved_at = 0, ready_at = 0, shots = 0;
	int64_t period = 0, damage = 0, tower_damage = 0, flight = 0, look = 0;
	double speed = 0, reach = 0, march_speed = 1;
	BattleKey aim;
	godot::Vector2 goal, waypoint;
	bool rolling_via = false;
	bool ordered = false;
	int64_t aim_moves = 0;
	double march_x = 0;
};

struct BattleTower {
	BattleKey key;
	int64_t section = -1, hp = 0, struck_until = 0, heat_until = 0;
	bool inset = false, wood = false;
	godot::Vector2 position;
	enum Mode { RAPID, PIERCE, BALL, SPLASH, SKEWER, CATAPULT, TAR, FROST, FIRE, MAGIC, SUPPORT, WATCH, HEAL, REPAIR };
	Mode mode = SUPPORT;
	bool rotating = false, gun = false, on_field = false, masked = false, sector = false;
	int64_t base_damage = 0, damage = 0, period = 0, powder = 0, ready_at = 0, shock = 0, look = 0, aim = 0;
	int64_t focus_engine = -1; // An explicit priority for the next actual firing attempt.
	double reach = 0, splash = 0, pierce = 1, arc_cos = -1;
	double engine_bonus = 1, engine_factor = 1, spotting_power = 0, spotting_reach = 0;
	godot::Vector2 facing, outward;
	std::vector<BattleDefinition::Bonus> bonus_vs;
	int64_t max_hp = 0;
	double footing = 0; // side of the ground a free-standing tower takes, 0 on a wall
	bool built = false; // a free-standing tower the player raised, not one of the castle's

	godot::Rect2 ground() const {
		const auto half = godot::real_t(footing / 2);
		return {position - godot::Vector2(half, half), godot::Vector2(half * 2, half * 2)};
	}
};

struct BattleTrap {
	enum Mode { STAKES, TAR, MOAT, MINE, WARD, CALTROPS };
	BattleKey key;
	Mode mode = STAKES;
	int64_t hp = 0, ready_at = 0, heat_until = 0, period = 0, damage = 0;
	int64_t section = 0; // the wall section it lies before, for messages
	godot::Vector2 position;
	double reach = 0, speed = 1;
	bool wood = false, field = false;
};

struct BattleSalvo {
	enum Kind { AREA, WALL, TOWER, MACHINE, RICOCHET };
	enum Effect { NONE, TAR, FROST, FIRE };
	Kind kind = AREA;
	Effect effect = NONE;
	BattleKey target, section;
	godot::Vector2 origin, point, skewer_from;
	int64_t team = 0, start = 0, due = 0, damage = 0, shock = 0, look = 0;
	double pierce = 1, radius = 0, elevation = 0, weapon_side = 0;
	bool bounces = false, lob = false, arrow = false, skewer = false;
	std::vector<BattleDefinition::Bonus> bonus_vs;
};

struct BattleNotice {
	enum Kind { BREACH, CAPTURE, RETAKE, TOWER_FELL, DISARMED, FILLED, EXPLODED, IGNITED,
		ENGINE_FIRE, STORE_FIRE, STORE_SPARK, STORE_EXPLODED, CRACK, JAM, DEPLOYED, STRUCK, DUST, COUNTERMINE,
		TUNNEL, RAISED, GATE_OCCUPIED, DEFENDER_RALLIED,
		CASTLE_VASSAL, CASTLE_GOLD, CASTLE_CAVALRY, CASTLE_GUARD, NO_WALL_ROOM,
		FIELD_WALL_FELL, FIELD_RAMS, SHIELD_BREAK, SIDE_ASSAULT, SIDE_TURN,
		QUARRY_FIRES, MERCENARIES_LEFT, FIELD_TOWER_FELL, TURRET_FELL,
		TOWER_BLASTED, TOWER_SILENCED, CASTLE_BLASTED,
		EVACUATE, SQUAD_AWAY, GENERAL_ARRIVES, KEEP_LOST, RAID_HIRE_REFUSED };
	Kind kind;
	int64_t section;
};

struct BattleCorpse {
	godot::Vector2 position;
	int64_t def_id = -1, team = -1, tick = 0;
};

struct BattleProjectile {
	BattleKey key, source;
	int64_t team = -1, def_id = -1, kind = 0, launch_tick = 0, arrive_tick = 0, crit_aim = 0;
	godot::Vector2 origin, target;
	double origin_height = 0, target_height = 0, arc_height = 0;
	int64_t drill_percent = 0, drill_flat = 0, school_shot_percent = 0, school_kill_gold = 0;
};

struct BattleEvent {
	int64_t tick = 0;
	uint64_t sequence = 0;
	uint32_t kind = 0;
	BattleKey source, target;
	int64_t amount = 0;
	godot::Vector2 position;
	int64_t source_team = -1;
	godot::Vector2 origin;
	double source_z = 0, target_z = 0;
	bool ranged = false, critical = false;
	int64_t projectile_kind = 0;
	int64_t text_id = -1, plain_id = -1, priority = 0;
	bool wink = false;
};

// Plain data, no Node, Callable, Object or thread access. Mutating systems receive
// one reference from the owner. Ordered vectors, never hash iteration, drive effects.
struct BattleFind {
	int64_t chance = 0, low = 0, high = 0, cap = 0, cooldown = 0;
	int64_t amount = 0, ready = 0;
};

// DangerMap.observe_fire: one decaying entry per observed cell. Disabled
// outside director-owned defense. No enemy handles or per-shot allocations.
struct BattlePressure {
	struct Cell { int x, y; int64_t tick, points; };
	std::vector<Cell> recent;
	bool enabled = false;
	double front = 0;
	void observe(const BattleActor &victim, int64_t damage, int64_t tick);
};

inline void BattlePressure::observe(const BattleActor &victim,int64_t damage,int64_t tick) {
	const int x = int(std::floor(victim.position.x/64)), y = int(std::floor(victim.position.y/64));
	const auto hp = std::max<int64_t>(1,victim.max_hp);
	const auto points = std::clamp<int64_t>((8*damage+hp-1)/hp,1,3);
	for (auto &entry : recent) {
		if (entry.x != x || entry.y != y) continue;
		const auto left = std::max<int64_t>(0,entry.points-(tick-entry.tick)/20);
		entry.tick = tick;
		entry.points = std::min<int64_t>(18,left+points);
		return;
	}
	recent.push_back({x,y,tick,points});
}

struct BattleState {
	BattleFind find;
	BattlePressure pressure;
	// Proposal contexts cannot mutate combat. Only a fresh owner may select a
	// different mode at bootstrap, never half-way through SimWorld dispatch.
	enum class Mode : uint8_t { PROPOSAL, SHADOW, AUTHORITATIVE };
	Mode mode = Mode::PROPOSAL;
	uint64_t generation = 1;
	int64_t tick = 0;
	uint64_t rng_state = 0, rng_inc = (1442695040888963407ULL << 1) | 1;
	BattleCombatRules combat;
	BattleSiegeRules siege_rules;
	godot::Vector2 powder_position;
	int64_t powder_hp = 0, powder_heat = 0, defender_powder = 0;
	bool warehouse_lost = false;
	std::vector<BattleSalvo> salvos;
	std::vector<BattleDefinition> definitions;
	std::vector<BattleActor> actors;
	std::vector<BattleSection> sections;
	std::vector<BattleMachine> machines;
	std::vector<BattleTower> towers;
	std::vector<BattleTrap> traps;
	std::vector<BattleNotice> notices;
	// Optional display journal: preserve each notice's exact position between
	// combat events, not just the six messages kept for the in-game journal.
	struct NoticeAt { size_t offset; BattleNotice value; };
	bool publish = false;
	std::vector<NoticeAt> pending_notices;
	int64_t notice_count = 0;
	bool aborted = false;
	std::vector<BattleSquad> squads;
	std::vector<BattleEvent> events;
	std::vector<BattleCorpse> corpses;
	std::vector<BattleProjectile> projectiles;
	int64_t powder_spent = 0, kills = 0, bounty = 0, shooter_gold = 0, crystals = 0;
	int64_t next_projectile_id = 1;
	int64_t supplies = 0;
	uint64_t shape_revision = 0, passage_revision = 0, works_revision = 0, occupancy_revision = 0;
};

} // namespace blackday
