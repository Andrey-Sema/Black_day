#pragma once

#include "siege_geometry.hpp"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace blackday {

// Owned by one world. Only its simulation owner reads/writes this mirror.
// Version 2: the mirror also keeps each body's pace and reach and steps the soldiers of one
// squad (soldiers(), native_soldiers.cpp: UnitAI.update of the open field, bit for bit).
// Version 3: it also keeps the soldier fields that seldom change outside the kernel (cooldown,
// target, slot, flanking...), refreshed only for soldiers GDScript marked (soldier_dirty).
class NativeTargets : public godot::RefCounted {
	GDCLASS(NativeTargets, godot::RefCounted)

public:
	static constexpr int64_t kFallback = -2;
	// Per-body flags (TargetMirror in GDScript writes the same bits).
	static constexpr uint8_t kFlagPresent = 1;
	static constexpr uint8_t kFlagAlive = 2;
	static constexpr uint8_t kFlagSaboteur = 4;
	static constexpr uint8_t kFlagCavalry = 8;
	static constexpr uint8_t kFlagRanged = 16;
	static constexpr uint8_t kFlagBrace = 32;
	static constexpr uint8_t kFlagFlyer = 64;
	int64_t version() const { return 4; }
	bool configure(double cell_size);
	void set_simd(bool enable);
	bool move_body(int64_t id, const godot::Vector2 &position);
	int64_t move_bodies(const godot::PackedInt64Array &ids, const godot::PackedVector2Array &positions);
	bool sync(const godot::PackedInt64Array &ids, const godot::PackedVector2Array &positions,
			const godot::PackedFloat64Array &radii, const godot::PackedFloat64Array &heights,
			const godot::PackedInt64Array &teams, const godot::PackedByteArray &flags,
			const godot::PackedFloat64Array &speeds, const godot::PackedFloat64Array &reaches);
	int64_t nearest(const godot::Vector2 &position, double radius, double reach,
			double max_radius, int64_t team, bool prioritize_saboteur) const;
	bool configure_soldiers(const godot::PackedFloat64Array &constants);
	godot::PackedFloat64Array soldiers(const godot::PackedFloat64Array &input, int64_t start);
	// What the mirror holds for one body (tests compare it with the SimUnit):
	// [x, y, filled, cooldown, engaged, target, slot, phase, withdrawing, slow factor,
	// slow until, blocked, blocked gap, flank until, flank side]; empty when not mirrored.
	godot::PackedFloat64Array body(int64_t id) const;

protected:
	static void _bind_methods();
	const siege_shadow::Map *active_siege() const { return siege_ready_ ? &siege_map_ : nullptr; }

	// Optional interface: v3 field callers and their packet layout remain untouched.
	int64_t siege_version() const { return 1; }
	bool install_siege(const godot::PackedFloat64Array &state);
	godot::PackedFloat64Array siege_soldiers(const godot::PackedFloat64Array &input,
			int64_t start, bool balance, bool east_buildings, double slack);

private:
	siege_shadow::Map siege_map_{};
	bool siege_ready_ = false;
	template <bool Siege>
	godot::PackedFloat64Array step_members(const godot::PackedFloat64Array &input,
			int64_t start, bool balance, bool east_buildings, double slack);
	template <bool Siege>
	int64_t pick(const godot::Vector2 &position, double radius, double reach,
			double max_radius, int64_t team, bool prioritize_saboteur) const;

	using Slot = uint32_t;

	// UnitAI, Flanking, Movement and SimUnit.State constants (read from GDScript once).
	struct SoldierRules {
		bool ready = false;
		double leash = 0.0;
		int64_t retarget_period = 1;
		double backup_reach = 0.0;
		double catch_up_speed = 1.0;
		double catch_up_gap = 1.0;
		double slot_rest = 0.0;
		double slot_yield = 0.0;
		double sticky_reach = 0.0;
		int64_t settled_ticks = 0;
		int64_t tick_rate = 1;
		int64_t flank_blocked_ticks = 0;
		int64_t flank_ticks = 0;
		int64_t flank_cooldown_ticks = 0;
		double flank_leash = 0.0;
		double flank_search = 0.0;
		double flank_sidestep = 0.0;
		int64_t state_idle = 0;
		int64_t state_moving = 0;
		int64_t state_attacking = 0;
		int64_t state_bracing = 0;
		int64_t state_dead = 0;
		int64_t state_fled = 0;
	};
	SoldierRules rules_;
	godot::PackedFloat64Array soldier_out_;

	// Soldier fields kept between ticks (filled from GDScript when the soldier is marked).
	struct SoldierRow {
		bool filled = false;
		bool withdrawing = false;
		int64_t cooldown = 0;
		int64_t engaged = 0;
		int64_t target = -1;
		int64_t slot_index = 0;
		int64_t phase = 0;
		double slow_factor = 1.0;
		int64_t slow_until = 0;
		int64_t blocked = 0;
		double blocked_gap = 0.0;
		int64_t flank_until = 0;
		int64_t flank_side = 1;
	};
	std::vector<SoldierRow> soldier_rows_;

	bool find_slot(int64_t id, Slot &out) const;
	void place(Slot slot, const godot::Vector2 &position);

	double cell_size_ = 0.0;
	bool simd_ = false;
	std::vector<float> x_;
	std::vector<float> y_;
	std::vector<double> radii_;
	std::vector<double> heights_;
	std::vector<double> speeds_;
	std::vector<double> reaches_;
	std::vector<int64_t> ids_;
	std::vector<int64_t> teams_;
	std::vector<uint8_t> flags_;
	std::vector<uint64_t> cells_;
	std::vector<size_t> bucket_indices_;
	std::vector<Slot> free_;
	std::unordered_map<int64_t, Slot> slots_;
	std::unordered_map<uint64_t, std::vector<Slot>> buckets_;

	static uint64_t key(int64_t x, int64_t y);
	bool coordinate(float position, int64_t &out) const;
	void unlink(Slot slot);
	Slot add_slot();
};

} // namespace blackday
