#pragma once
#include "battle_state.hpp"
#include "battle_grid.hpp"
#include "separation_kernel.hpp"
#include "siege_geometry.hpp"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace blackday {

// Stage 5. This is intentionally not a NativeTargets subclass: a running simulation
// cannot be written to via the proposal/mirror API, even by accident.
class NativeSiegeSession : public godot::RefCounted {
	GDCLASS(NativeSiegeSession, godot::RefCounted)
	using F = godot::PackedFloat64Array;
	using I = godot::PackedInt64Array;
public:
	int64_t owner_version() const { return 5; }
	bool bootstrap(const I &header, const F &rules, const F &layout, const I &sections,
			const F &definitions, const F &actors, const F &siege, const F &garrison);
	bool step(int64_t generation, int64_t tick, const I &commands);
	I snapshot() const;
	godot::Dictionary frame() const;

protected:
	static void _bind_methods();

private:
	struct Definition {
		double radius, sight;
		int64_t armor, hp, team, guard;
		double projectile_guard, speed, pace, spacing;
		int64_t ranks, size;
	};
	enum Command { OPEN = 1, CLOSE, RAISE, LOWER, FREE_FIRE, HOLD_FIRE, TOGGLE_REPAIR, MARCH_KEEP, MOVE };
	struct Orders {
		bool direct = false;
		godot::Vector2 destination, facing, turn;
		int64_t target = -1;
		bool hold_fire = false;
		bool marching = false, every_tick = false;
		int64_t mode = 0;
		size_t files = 1;
	};
	struct Motion {
		godot::Vector2 previous, carry, later, last, shoved;
		bool attacking = false, moving = false, squeezing = false;
	};
	struct Core {
		BattleState w;
		siege_shadow::Map map{};
		std::vector<Definition> roster;
		std::vector<Orders> orders;
		std::vector<Motion> motion;
		int64_t end = 0, night = 0, night_end = 0, winner = -1, gate = -1;
		godot::Vector2 keep;
		int64_t keep_hp = 0, held = 0, required = 0, repairs = 0;
		double radius = 0, line = 0, zone = 0, store_radius = 0;
		int64_t think = 0, doze = 0;
		double max_radius = 0, wall_rate = 0;
		bool night_repair = true;
		bool wake = false;
		bool balanced = false;
		struct Latch { bool leaves = false, raised = true; };
		std::vector<Latch> latches;
		bool walls(const I &hp);
		bool corner_fire();
		int64_t windows = 0, corner_ready[4] = {}, corner_shot[4] = {-1,-1,-1,-1};
		double corner_z = 0, window_reach = 0;
		bool valid_gate(int64_t id) const;
		bool occupied(const BattleSection &s) const;
		void operate_gate(int64_t id, bool door, bool opening);
		void set_standing(BattleSection &s, bool standing);
		bool at_keep(const BattleActor &a) const;
		BattleSection *near_wall(godot::Vector2 point, double reach, godot::Vector2 &face);
		bool reserve_pair(BattleSquad &sq, BattleActor &actor, size_t primary);

		bool initialize(const I &header, const F &rules, const F &layout, const I &sections,
				const F &definitions, const F &actors, const F &siege, const F &garrison);
		bool emplacements(const F &data);
		bool warfare();
		bool mount(const F &data);
		bool dismount(BattleSquad &squad, BattleSection &section);
		void idle_engine_fire(size_t i);
		double wall_reach = 0, troop_factor = 0, arrow_travel = 0;
		bool hardware(const F &data, int64_t cursor);
		double watch_aura = 0, countermine = 0;
		godot::Vector2 watch;
		bool definitions(const F &data);
		bool spawn(const F &data);
		bool advance(const I &commands);
		void think_squad(size_t index);
		bool soldiers(size_t squad);
		bool soldier(size_t index, godot::Vector2 slot, int64_t elapsed);
		godot::Vector2 slot(const BattleSquad &s, const Definition &d, size_t files, size_t n) const;
		void compact();
		BattleActor *first(int64_t squad_id);
		bool clear_lane(int64_t id);
		bool direct_route(int64_t id, godot::Vector2 point);
		void turn(size_t index, godot::Vector2 previous);
		void march(size_t index, bool decide);
		bool move_anchor(size_t index, godot::Vector2 point, double stop);
		bool follow(size_t index, godot::Vector2 slot);
		bool assault(size_t index);
		bool night_step(const I &commands);
		void blow(const BattleActor &a, godot::Vector2 point);
		int64_t choose(const BattleActor &a, int64_t target);
		BattleActor *alive(int64_t id);
		BattleGrid bodies, anchors;
		separation::Scratch push_scratch;
		std::vector<godot::Vector2> pushes;
		double max_body_radius = 0;
		bool separate();
		bool wall_damage(BattleKey key, int64_t amount);
	};
	Core core_;
	int64_t committed_commands_ = 0, event_count_ = 0, rejected_ = 0;
	int64_t lost_[2] = {0, 0};
};
} // namespace blackday
