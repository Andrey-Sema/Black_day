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
#include <godot_cpp/variant/vector2i.hpp>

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
	// WallVeil: outer faces of the northern wall's modules from [from] on, [step] apart; the
	// soldiers on the ground less than [depth] behind one get 2 more in their frame's b.
	void veil(double from, double step, double depth, const godot::PackedFloat32Array &faces);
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
	// Soldiers on a ladder in the last frames.
	int64_t climbers() const { return int64_t(climbs_.size()); }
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
	static constexpr int64_t kSelectColumns = 9;
	static constexpr int64_t kRegroupColumns = kSelectColumns + 1;

	// SoldierViews.style (soldiers seen from the front and the back): the rules' constants...
	void setup_views(double enter_slope, double leave_slope, int64_t turn_ticks, int64_t hit_row);
	// ...once per tick (or a new world: [fresh]) where each gathered soldier looks...
	bool views_tick(const godot::PackedInt32Array &ids, const godot::PackedVector2Array &headings,
			bool fresh);
	// ...and per atlas with such rows: [frames, facings, views] of its soldiers. [rows] are the
	// first rows of the two views (-1: none), [hits] whether they have a hit row. Empty when the
	// columns do not fit; the script does it then.
	godot::Array view_batch(const godot::PackedInt32Array &ids, const godot::PackedColorArray &frames,
			const godot::PackedFloat32Array &facings, const godot::Vector2i &rows,
			const godot::Vector2i &hits, int64_t attack2_row);

	// 6: regroup_select. SoldierArtNative still drives a version 5 library with regroup and
	// select (NativeSprites.MIN_VERSION there).
	// 8: veil.
	// 9: front and back views; gather_rows takes 9 numbers a squad and returns 18 columns.
	int64_t version() const { return 9; }
	// Read the already published siege rows, never the live combat arena.
	godot::Array gather_rows(const godot::PackedFloat64Array &actors,
			const godot::PackedFloat64Array &groups, const godot::PackedFloat32Array &deck) const;
	void stream_frame(bool gpu) { begin_frame(); gpu_ = gpu; }
	// A negative result means the active records match the previous buffer.
	int64_t stream_count() const { return changed_ ? placed_ : -1 - placed_; }

protected:
	static void _bind_methods();

private:
	// SoldierViews' packed state of a soldier, by id, and the tick (a count of views_tick) it is
	// of; where he is among the gathered.
	struct Seen {
		int32_t state = 0;
		int32_t at = -1;
		int64_t stamp = -2, listed = -2;
	};
	static constexpr int32_t kMaxSeen = 1 << 22;
	std::vector<Seen> looks_;
	std::vector<godot::Vector2> headings_;
	int64_t view_stamp_ = 0;
	double enter_slope_ = 0, leave_slope_ = 0;
	int64_t view_turn_ticks_ = 1, view_hit_row_ = 0;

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

	// regroup() up to its lists: gait and facing, culling, depth order, limit (in picked_).
	bool pick(const godot::PackedInt32Array &ids, const godot::PackedVector2Array &positions,
			const godot::PackedFloat64Array &heights, const godot::PackedVector2Array &velocities,
			const godot::PackedFloat64Array &speeds, const godot::PackedFloat64Array &alongs,
			const godot::PackedFloat64Array &squad_facings, const godot::PackedInt32Array &batches,
			const godot::Rect2 &cull, int64_t batch_count, int64_t limit, bool advance, bool fresh);
	static godot::PackedInt32Array order_of(const int32_t *at, int64_t count);
	// select() for the soldiers at [at]: its kSelectColumns arrays into [result] from [out].
	void write_columns(godot::Array &result, int64_t out, const int32_t *at, int64_t count, const Inputs &in,
			const godot::Dictionary &flashes, const godot::Dictionary &strikes, int64_t tick) const;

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
	// Aim and foot are always recorded together. Missing speed means zero.
	struct Motion {
		godot::Vector2 foot;
		godot::Vector2 aim;
		godot::Vector2 speed;
	};
	std::unordered_map<int64_t, Motion> motion_before_;
	std::unordered_map<int64_t, Motion> motion_now_;
	double smooth_rate_ = 12.0;
	double speed_gain_ = 1.5;
	double speed_floor_ = 10.0;
	int64_t placed_ = 0;
	bool gpu_ = false, changed_ = false;

	double walk_speed_sq_ = 28.0;
	int64_t hold_ticks_ = 5;
	int64_t turn_ticks_ = 4;
	double walk_share_ = 0.4;
	double sideways_ = 0.5;
	double squad_deadzone_ = 0.3;
	double target_deadzone_ = 2.0;
	// Walk-cycle hold and facing state per soldier id, this tick and the one before.
	struct PoseState {
		int32_t hold, facing;
	};
	std::unordered_map<int64_t, PoseState> pose_, pose_before_;
	// Retain the COW columns so pointer identity denotes an unchanged snapshot.
	bool snapshot_valid_ = false;
	godot::PackedInt32Array snapshot_ids_, snapshot_batches_;
	godot::PackedVector2Array snapshot_positions_;
	godot::PackedFloat64Array snapshot_heights_;
	std::vector<godot::Vector2> projected_;
	std::vector<uint8_t> seen_;
	std::vector<std::vector<int32_t>> sorted_;
	std::vector<size_t> prefix_;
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
	double veil_from_ = 0, veil_step_ = 1, veil_depth_ = 0;
	std::vector<float> veil_;
	bool veiled(godot::Vector2 at, double height) const;
	godot::PackedInt32Array holds_;
	godot::PackedInt32Array sides_;
	std::vector<std::vector<int32_t>> picked_;
};

} // namespace blackday
