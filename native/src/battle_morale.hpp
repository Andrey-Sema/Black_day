#pragma once
#include <godot_cpp/variant/vector2.hpp>
#include <cstdint>
#include <vector>

namespace blackday {

// Per-squad fields live on BattleSquad, not on a mirror or in the UI.
struct BattleSpirit {
	enum Role { ORDINARY, MEDIC, STANDARD, DRUMMER, CAPTAIN };
	int64_t role = ORDINARY, baseline = 0, initial = 0, resolve = 100;
	int64_t routed_at = 0, calm = 0, rallies = 0, rally_until = 0;
	int64_t command = 0, alarm = 0, post = -1, escaped = 0;
	bool led = false, broken = false, returning = false;
	bool immune = false; // SimSquad.morale_immune: Ferdinand's Guard never assesses
	godot::Vector2 post_point;
};

struct SpiritRules {
	// Same order as siege_session_morale.gd. Rule counts and type-specific
	// slots are validated before ownership of the first tick is acquired.
	int64_t check_ticks = 0;
	int64_t base = 0;
	double support_range = 0;
	int64_t wound_percent = 0;
	int64_t loss_weight = 0;
	int64_t wound_penalty = 0;
	int64_t pressure_cap = 0;
	int64_t support_cap = 0;
	int64_t shock_decay = 0;
	int64_t rout_resolve = 0;
	int64_t rally_support = 0;
	int64_t hero_support = 0;
	int64_t banner_support = 0;
	int64_t drum_support = 0;
	double drum_range = 0;
	double flank_range = 0;
	int64_t flank_pressure = 0, fear_pressure = 0, undead_fear_pressure = 0;
	int64_t attacker_resolve_percent = 0;
	int64_t rally_ticks = 0;
	double rally_distance = 0;
	int64_t rally_support_pace = 0;
	int64_t rally_grace_ticks = 0;
	int64_t rally_limit = 0;
	int64_t rally_attackers = 0;
	int64_t attacker_rally_percent = 0;
	int64_t broken_resolve = 0;
	int64_t medic_interval_ticks = 0;
	double medic_range = 0;
	int64_t medic_heal = 0;
	double leader_loss_range = 0, chain_share = 1;
	int64_t leader_loss_shock = 0;
	int64_t leader_kill_relief = 0;
	double legend_aura_range = 0;
	int64_t command_damage_percent = 0;
	int64_t command_resolve = 0;
	int64_t barons_pay_ticks = 0;
	int64_t barons_pay_resolve = 0;
	double weakened_pull = 0;
	double routed_push = 0;
	double guard_reach = 0;
	double guard_threat = 0;
	double wild_pace = 0;
	int64_t rout_victory = 0;
	std::vector<double> fit;
	size_t types = 0;
	double omen_chance = 0;
	int64_t omen_shock = 0, volley_shock = 0, volley_cap = 0;
	bool barons = false;
	int64_t routed_since[2] = {-1,-1};
};
} // namespace blackday
