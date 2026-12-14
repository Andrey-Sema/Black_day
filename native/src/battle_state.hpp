#pragma once
#include <godot_cpp/variant/vector2.hpp>

#include <cstdint>
#include <vector>

namespace blackday {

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
};

struct BattleSection {
	BattleKey key;
	int64_t hp = 0;
	int64_t max_hp = 0;
	uint32_t flags = 0;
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
};

// Plain data, no Node, Callable, Object or thread access. Mutating systems receive
// one reference from the owner. Ordered vectors, never hash iteration, drive effects.
struct BattleState {
	int64_t tick = 0;
	uint64_t rng_state = 0, rng_inc = (1442695040888963407ULL << 1) | 1;
	std::vector<BattleActor> actors;
	std::vector<BattleSection> sections;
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
