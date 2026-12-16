// Black Day native sprite kernels (docs/CPP_MODULES.md, section 10): the per-frame work of
// SoldierArt.glide and the per-tick SoldierArt._regroup (SoldierArtNative is the GDScript side). View code: it must look the
// same as the GDScript version, but it never feeds the simulation, so it is not bound by the
// determinism rules of the simulation kernels (no checksum depends on it).
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/rect2.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/transform2d.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace blackday {

class NativeSprites : public godot::RefCounted {
	GDCLASS(NativeSprites, godot::RefCounted)

public:
	// The constants of WallCrossing, SoldierArt and SliceRig, handed over once (the GDScript
	// constants stay the only place they are written).
	void setup(const godot::Transform2D &projection, double height, double jump,
			double climb_ticks, double stagger_ticks, int64_t max_stagger_slots, double lift,
			double smooth_lag, int64_t walk_pose, int64_t frames);
	// The constants of SoldierGait and SoldierFacing.
	void setup_motion(double walk_speed_sq, int64_t hold_ticks, int64_t turn_ticks,
			double walk_share, double sideways, double squad_deadzone, double target_deadzone);
	// The poses of SliceRig and the rules of SoldierArt._unit_frame.
	void setup_frames(int64_t idle, int64_t walk, int64_t ready, int64_t attack, int64_t reload,
			int64_t hit, int64_t gallop_row, int64_t hit_ticks, int64_t attack_ticks,
			double run_threshold, int64_t bracing_state, int64_t attacking_state);
	// The low-pass of SoldierArt.glide (SMOOTH_RATE, SMOOTH_SPEED_GAIN, SPEED_FLOOR).
	void setup_smoothing(double rate, double speed_gain, double speed_floor);
	// Forgets every soldier (WallCrossing.reset and a new battle).
	void reset();
	// One frame: begin_frame, glide_batch per atlas, end_frame.
	void begin_frame();
	// SoldierArt.glide for one atlas: places the batch's soldiers after the first [count]
	// sprites already in [buffer] (the corpses) and returns the new buffer; the number of
	// sprites in it is placed_count(). Every soldier's drawn foot goes into [drawn]. [delta]
	// is the frame time (0: no smoothing), [follow] and [settle] the resting low-pass and the
	// steady-speed low-pass of this frame, as SoldierArt.glide works them out.
	godot::PackedFloat32Array glide_batch(const godot::PackedFloat32Array &buffer, int64_t count,
			const godot::Vector2 &center, const godot::PackedInt32Array &ids,
			const godot::PackedColorArray &frames, const godot::PackedFloat32Array &facings,
			const godot::PackedVector2Array &starts, const godot::PackedVector2Array &ends,
			const godot::PackedFloat32Array &heights, const godot::PackedInt32Array &slots,
			const godot::PackedInt32Array &teams, const godot::PackedFloat32Array &sizes,
			double alpha, double now, double delta, double follow, double settle, int64_t tick,
			godot::Dictionary drawn);
	int64_t placed_count() const { return placed_; }
	// WallCrossing.prune: forgets the soldiers not drawn this frame.
	void end_frame();
	bool climbing(int64_t id) const { return climbs_.count(id) != 0; }

	// SoldierArt._regroup over the soldiers gathered once per tick (one entry per world unit,
	// in the world's order): advances the walk-cycle hold and the drawn side when [advance]
	// (SoldierGait, SoldierFacing; [fresh] = a new world), then picks the soldiers inside
	// [cull] and returns, per atlas, their gather indices back to front (at most [limit]).
	// [alongs] is the gap along the field to the target of an attacking soldier (NAN: none),
	// [squad_facings] the x of his squad's facing (NAN: no squad), [batches] his atlas (-1:
	// drawn elsewhere).
	godot::Array regroup(const godot::PackedInt32Array &ids, const godot::PackedVector2Array &positions,
			const godot::PackedFloat64Array &heights, const godot::PackedVector2Array &velocities,
			const godot::PackedFloat64Array &speeds, const godot::PackedFloat64Array &alongs,
			const godot::PackedFloat64Array &squad_facings, const godot::PackedInt32Array &batches,
			const godot::Rect2 &cull, int64_t batch_count, int64_t limit, bool advance, bool fresh);
	// Per gathered soldier after regroup(): walk-cycle hold and drawn side (+1/-1).
	godot::PackedInt32Array holds() const { return holds_; }
	godot::PackedInt32Array sides() const { return sides_; }
	// The batch arrays of SoldierArt (ids, starts, ends, heights, slots, teams, sizes,
	// facings, frames) for the gathered soldiers at [order]. The frames are
	// SoldierArt._unit_frame: [kinds] holds per soldier kCavalry/kRanged/kElite bits,
	// [flashes] and [strikes] are SoldierArt's timers (id -> until tick).
	godot::Array select(const godot::PackedInt32Array &order, const godot::PackedInt32Array &ids,
			const godot::PackedVector2Array &starts, const godot::PackedVector2Array &ends,
			const godot::PackedFloat64Array &heights, const godot::PackedInt32Array &slots,
			const godot::PackedInt32Array &teams, const godot::PackedFloat32Array &sizes,
			const godot::PackedVector2Array &velocities, const godot::PackedFloat64Array &speeds,
			const godot::PackedInt32Array &states, const godot::PackedInt32Array &run_ticks,
			const godot::PackedInt32Array &cooldowns, const godot::PackedInt32Array &intervals,
			const godot::PackedByteArray &kinds, const godot::Dictionary &flashes,
			const godot::Dictionary &strikes, int64_t tick);

	// regroup() and select() for every atlas in one call (the camera-only regroup and the one
	// of a new tick alike): per atlas, kRegroupColumns entries in a row: the [units] regroup()
	// picks, back to front (an array typed like [units], the world's), then the nine arrays of
	// select() for them. [ends] are the positions regroup() culls and sorts by.
	godot::Array regroup_select(const godot::Array &units, const godot::PackedInt32Array &ids,
			const godot::PackedVector2Array &starts, const godot::PackedVector2Array &ends,
			const godot::PackedFloat64Array &heights, const godot::PackedVector2Array &velocities,
			const godot::PackedFloat64Array &speeds, const godot::PackedFloat64Array &alongs,
			const godot::PackedFloat64Array &squad_facings, const godot::PackedInt32Array &batches,
			const godot::PackedInt32Array &slots, const godot::PackedInt32Array &teams,
			const godot::PackedFloat32Array &sizes, const godot::PackedInt32Array &states,
			const godot::PackedInt32Array &run_ticks, const godot::PackedInt32Array &cooldowns,
			const godot::PackedInt32Array &intervals, const godot::PackedByteArray &kinds,
			const godot::Dictionary &flashes, const godot::Dictionary &strikes,
			const godot::Rect2 &cull, int64_t batch_count, int64_t limit, bool advance, bool fresh,
			int64_t tick);
	// Experiment (SoldierArtNative.stage_ahead, off in the game): regroup_select(advance = true)
	// computed on the simulation worker, on the live gait and facing, without changing them.
	// The packet is returned; adopt_staged() makes its state live on the main thread, and
	// fails (the caller regroups itself) when any regroup or reset came in between.
	godot::Array stage_select(const godot::Array &units, const godot::PackedInt32Array &ids,
			const godot::PackedVector2Array &starts, const godot::PackedVector2Array &ends,
			const godot::PackedFloat64Array &heights, const godot::PackedVector2Array &velocities,
			const godot::PackedFloat64Array &speeds, const godot::PackedFloat64Array &alongs,
			const godot::PackedFloat64Array &squad_facings, const godot::PackedInt32Array &batches,
			const godot::PackedInt32Array &slots, const godot::PackedInt32Array &teams,
			const godot::PackedFloat32Array &sizes, const godot::PackedInt32Array &states,
			const godot::PackedInt32Array &run_ticks, const godot::PackedInt32Array &cooldowns,
			const godot::PackedInt32Array &intervals, const godot::PackedByteArray &kinds,
			const godot::Dictionary &flashes, const godot::Dictionary &strikes,
			const godot::Rect2 &cull, int64_t batch_count, int64_t limit, bool fresh,
			int64_t tick);
	bool adopt_staged();
	static constexpr int64_t kSelectColumns = 9;
	static constexpr int64_t kRegroupColumns = kSelectColumns + 1;

	// 6: regroup_select. SoldierArtNative still drives a version 5 library with regroup and
	// select (NativeSprites.MIN_VERSION there).
	int64_t version() const { return 6; }

protected:
	static void _bind_methods();

private:
	using Map = std::unordered_map<int64_t, int32_t>;
	using Lists = std::vector<std::vector<int32_t>>;
	// Where pick() reads the previous tick's state and writes this tick's.
	struct Grouping {
		const Map *gait_before;
		const Map *facing_before;
		Map *gait;
		Map *facing;
		godot::PackedInt32Array *holds;
		godot::PackedInt32Array *sides;
		Lists *picked;
	};

	// The gathered columns select() reads, by soldier.
	struct Inputs {
		const int32_t *id;
		const godot::Vector2 *start;
		const godot::Vector2 *end;
		const double *height;
		const int32_t *slot;
		const int32_t *team;
		const float *size;
		const godot::Vector2 *velocity;
		const double *speed;
		const int32_t *state;
		const int32_t *run;
		const int32_t *cooldown;
		const int32_t *interval;
		const uint8_t *kind;
	};

	// regroup() up to its lists: gait and facing, culling, depth order, limit (into [into]).
	bool pick(const godot::PackedInt32Array &ids, const godot::PackedVector2Array &positions,
			const godot::PackedFloat64Array &heights, const godot::PackedVector2Array &velocities,
			const godot::PackedFloat64Array &speeds, const godot::PackedFloat64Array &alongs,
			const godot::PackedFloat64Array &squad_facings, const godot::PackedInt32Array &batches,
			const godot::Rect2 &cull, int64_t batch_count, int64_t limit, bool advance, bool fresh,
			const Grouping &into) const;
	// The live state for pick(); a new tick moves this tick's maps to the previous ones.
	Grouping live(bool advance);
	bool same_lengths(const godot::Array &units, const godot::PackedInt32Array &ids,
			const godot::PackedVector2Array &starts, const godot::PackedInt32Array &slots,
			const godot::PackedInt32Array &teams, const godot::PackedFloat32Array &sizes,
			const godot::PackedInt32Array &states, const godot::PackedInt32Array &run_ticks,
			const godot::PackedInt32Array &cooldowns, const godot::PackedInt32Array &intervals,
			const godot::PackedByteArray &kinds) const;
	// regroup_select()'s result for the lists [picked].
	godot::Array packet(const godot::Array &units, const Lists &picked, const Inputs &in,
			const godot::PackedInt32Array &holds, const godot::PackedInt32Array &sides,
			const godot::Dictionary &flashes, const godot::Dictionary &strikes,
			int64_t tick) const;
	static godot::PackedInt32Array order_of(const int32_t *at, int64_t count);
	// select() for the soldiers at [at]: its kSelectColumns arrays into [result] from [out].
	void write_columns(godot::Array &result, int64_t out, const int32_t *at, int64_t count,
			const Inputs &in, const godot::PackedInt32Array &holds,
			const godot::PackedInt32Array &sides, const godot::Dictionary &flashes,
			const godot::Dictionary &strikes, int64_t tick) const;

	struct Climb {
		godot::Vector2 from;
		double start = 0.0;
	};

	godot::Vector2 position_of(int64_t id, const godot::Vector2 &target, double now);
	godot::Vector2 place(int64_t id, int64_t slot, const godot::Vector2 &target, double now);
	godot::Vector2 smooth(const godot::Vector2 &shown_at, const godot::Vector2 &target,
			double follow) const;
	godot::Vector2 follow_step(const godot::Vector2 &shown_at, const godot::Vector2 &target,
			const godot::Vector2 &speed, double delta, double resting) const;

	godot::Transform2D projection_;
	double height_ = 0.75;
	double jump_ = 48.0;
	double climb_ticks_ = 9.0;
	double stagger_ticks_ = 0.7;
	int64_t max_stagger_slots_ = 14;
	double lift_ = 26.0;
	double smooth_lag_ = 8.0;
	int64_t walk_pose_ = 1;
	int64_t frames_ = 8;

	std::unordered_map<int64_t, godot::Vector2> last_;
	std::unordered_map<int64_t, Climb> climbs_;
	// Feet drawn in the previous and the current frame (swapped, never copied).
	std::unordered_map<int64_t, godot::Vector2> drawn_before_;
	std::unordered_map<int64_t, godot::Vector2> drawn_now_;
	// Where each soldier was meant to be drawn and his steady speed (SoldierArt._aims and
	// _speeds), previous and current frame.
	std::unordered_map<int64_t, godot::Vector2> aims_before_;
	std::unordered_map<int64_t, godot::Vector2> aims_now_;
	std::unordered_map<int64_t, godot::Vector2> speeds_before_;
	std::unordered_map<int64_t, godot::Vector2> speeds_now_;
	double smooth_rate_ = 12.0;
	double speed_gain_ = 1.5;
	double speed_floor_ = 10.0;
	int64_t placed_ = 0;

	double walk_speed_sq_ = 28.0;
	int64_t hold_ticks_ = 5;
	int64_t turn_ticks_ = 4;
	double walk_share_ = 0.4;
	double sideways_ = 0.5;
	double squad_deadzone_ = 0.3;
	double target_deadzone_ = 2.0;
	// Walk-cycle hold and facing state per soldier id, this tick and the one before.
	std::unordered_map<int64_t, int32_t> gait_;
	std::unordered_map<int64_t, int32_t> gait_before_;
	std::unordered_map<int64_t, int32_t> facing_;
	std::unordered_map<int64_t, int32_t> facing_before_;
	int64_t pose_idle_ = 0;
	int64_t pose_walk_ = 1;
	int64_t pose_ready_ = 2;
	int64_t pose_attack_ = 3;
	int64_t pose_reload_ = 4;
	int64_t pose_hit_ = 5;
	int64_t gallop_row_ = 7;
	int64_t hit_ticks_ = 6;
	int64_t attack_ticks_ = 10;
	double run_threshold_ = 0.6;
	int64_t bracing_state_ = 3;
	int64_t attacking_state_ = 2;
	godot::PackedInt32Array holds_;
	godot::PackedInt32Array sides_;
	Lists picked_;
	// stage_select()'s state, adopted whole or dropped.
	Map staged_gait_;
	Map staged_facing_;
	godot::PackedInt32Array staged_holds_;
	godot::PackedInt32Array staged_sides_;
	Lists staged_picked_;
	// Counts the changes of the live state; a packet is staged from one of them.
	int64_t advances_ = 0;
	int64_t staged_from_ = -1;
};

} // namespace blackday
