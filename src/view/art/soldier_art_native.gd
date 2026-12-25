class_name SoldierArtNative
extends RefCounted
## The C++ path of SoldierArt (NativeSprites, native/src/native_sprites.*): the per-frame glide
## and the per-tick regroup. SoldierArt's own GDScript stays the reference and the fallback
## without the library; tests/sim/test_native_sprites.gd checks that both draw the same
## sprites, bit for bit. A part of SoldierArt split off (it reaches into its batches).

const CLASS: StringName = &"NativeSprites"
## What the GDScript reference does now (NativeSprites.version). Older builds are not used.
const VERSION: int = 9
const MIN_VERSION: int = 5  ## version 5: regroup, then select per atlas
## regroup_select returns, per atlas, the picked soldiers and select's nine columns.
const REGROUP_COLUMNS: int = 10
const COLUMN_FIELDS: Array[StringName] = [
	&"ids", &"starts", &"ends", &"heights", &"slots", &"teams", &"sizes", &"facings", &"frames"
]
const SELECT_TYPES: Array[int] = [
	TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_VECTOR2_ARRAY,
	TYPE_PACKED_VECTOR2_ARRAY,
	TYPE_PACKED_FLOAT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_FLOAT32_ARRAY,
	TYPE_PACKED_FLOAT32_ARRAY,
	TYPE_PACKED_COLOR_ARRAY,
]
## Bits of the per-soldier kinds handed to NativeSprites.select.
const CAVALRY: int = 1
const RANGED: int = 2
const ELITE: int = 4  ## tier 5: the shader's elite trim

## Off: this path never prefetches (profilers keep a second path as the baseline).
var prefetching: bool = true
## The library has NativeSprites.regroup_select (version 6): one call regroups and selects
## every atlas. Off: regroup, then select per atlas (version 5, and the A/B tools).
var fused: bool = false
var streaming: bool = false
var gpu_motion: bool = false
var uploads: int = 0
var row_frames: int = 0
var _veils: bool = false
var _styles: bool = false  ## version 9: SoldierViews.style in C++
var _viewed_world: SimWorld  ## of the last views_tick
var _viewed_tick: int = -1
var _sprites: Object
## Per world unit, gathered once per tick (in the world's order), in two sets: the one the
## last regroup used (_front; a SoldierPrefetch job on the pool may be reading it) and the
## one the next gather writes (_back; prepare() fills it on the simulation worker). A new
## tick's regroup swaps them, so a gather never writes the set a job reads and no copy is made.
var _front := Columns.new()
var _back := Columns.new()
## Camera-only regroups worked out ahead on the WorkerThreadPool.
var _prefetch := SoldierPrefetch.new()
## The view of the last render(), to tell where the camera is heading.
var _last_shown := Rect2()
## Frames drawn since the last render(); more than one means frames were held (the
## simulation is behind), and then the next render() is a new tick, which a job cannot serve.
var _glides: int = 0


## The per-soldier columns of one gather.
class Columns:
	extends RefCounted
	var ids := PackedInt32Array()
	var starts := PackedVector2Array()
	var ends := PackedVector2Array()
	var heights := PackedFloat64Array()
	var velocities := PackedVector2Array()
	var speeds := PackedFloat64Array()
	var alongs := PackedFloat64Array()
	var squad_x := PackedFloat64Array()
	var batches := PackedInt32Array()
	var slots := PackedInt32Array()
	var teams := PackedInt32Array()
	var sizes := PackedFloat32Array()
	var states := PackedInt32Array()
	var run_ticks := PackedInt32Array()
	var cooldowns := PackedInt32Array()
	var intervals := PackedInt32Array()
	## Per soldier: CAVALRY, RANGED and ELITE bits (NativeSprites.select).
	var kinds := PackedByteArray()
	var headings := PackedVector2Array()  ## SoldierViews.heading
	## The world and tick these were gathered for (null: none, or already used).
	var world: SimWorld = null
	var tick: int = -1


## The C++ path, or null without the library (or with NativeBridge.enabled off).
static func create() -> SoldierArtNative:
	if not NativeBridge.enabled or not ClassDB.class_exists(CLASS):
		return null
	var sprites := ClassDB.instantiate(CLASS) as Object
	if sprites == null:
		return null
	var built: int = sprites.call(&"version")
	if built < MIN_VERSION or built > VERSION:
		return null
	sprites.call(
		&"setup",
		BattleSpace.PROJECTION,
		BattleSpace.HEIGHT,
		WallCrossing.JUMP,
		WallCrossing.CLIMB_TICKS,
		WallCrossing.STAGGER_TICKS,
		WallCrossing.MAX_STAGGER_SLOTS,
		WallCrossing.LIFT,
		SoldierArt.SMOOTH_LAG,
		SliceRig.Pose.WALK,
		SliceRig.FRAMES
	)
	sprites.call(
		&"setup_smoothing",
		SoldierArt.SMOOTH_RATE,
		SoldierArt.SMOOTH_SPEED_GAIN,
		SoldierArt.SPEED_FLOOR
	)
	sprites.call(
		&"setup_motion",
		SoldierGait.WALK_SPEED_SQ,
		SoldierGait.HOLD_TICKS,
		SoldierFacing.TURN_TICKS,
		SoldierFacing.WALK_SHARE,
		SoldierFacing.SIDEWAYS,
		SoldierFacing.SQUAD_DEADZONE,
		SoldierFacing.TARGET_DEADZONE
	)
	sprites.call(
		&"setup_frames",
		SliceRig.Pose.IDLE,
		SliceRig.Pose.WALK,
		SliceRig.Pose.READY,
		SliceRig.Pose.ATTACK,
		SliceRig.Pose.RELOAD,
		SliceRig.Pose.HIT,
		ArmySpriteCatalog.GALLOP_ROW,
		SoldierArt.HIT_TICKS,
		SoldierArt.ATTACK_TICKS,
		Movement.RUN_THRESHOLD,
		SimUnit.State.BRACING,
		SimUnit.State.ATTACKING
	)
	var path := SoldierArtNative.new()
	path._sprites = sprites
	path.fused = built >= 6
	path.streaming = built >= 7
	path._veils = built >= 8
	path._styles = built >= 9
	if built >= 9:
		sprites.call(
			&"setup_views",
			SoldierViews.ENTER_SLOPE,
			SoldierViews.LEAVE_SLOPE,
			SoldierViews.TURN_TICKS,
			SoldierViews.HIT_ROW
		)
	path.gpu_motion = path.streaming and OS.get_cmdline_user_args().has("--sprite-gpu")
	return path


func reset() -> void:
	_prefetch.settle()
	_sprites.call(&"reset")
	_front.world = null
	_back.world = null
	_viewed_world = null


## Where the northern wall hides soldiers (version 8 on; an older library draws them as usual).
func veil(wall: WallVeil) -> void:
	if not _veils:
		return
	_prefetch.settle()
	_sprites.call(&"veil", wall.from_x, wall.step, wall.depth, wall.faces)


## Teardown: waits for every prefetch task, queued ones too.
func drain() -> void:
	_prefetch.drain()


## The prefetch counters (profilers and tests).
func prefetch_stats() -> SoldierPrefetch.Stats:
	return _prefetch.stats


## Simulation worker (SimRunner.after_job), right after the job's last tick: the per-tick
## gather, so the main thread's regroup() does not repeat it. It only reads the world and
## the batches that already exist; a soldier whose atlas has no batch yet leaves the gather
## to regroup(), which may create batches (nodes) on the main thread.
func prepare(art: SoldierArt, world: SimWorld) -> void:
	_back.world = null
	if _gather(art, world, true):
		_back.world = world
		_back.tick = world.tick


func glide(
	art: SoldierArt, alpha: float, now: float, delta: float, follow: float, settle: float
) -> bool:
	return SoldierStream.glide(self, art, alpha, now, delta, follow, settle)


## SoldierArt._regroup: one pass here gathers what the kernel needs from the world; gait,
## facing, culling, atlas lists, depth order and animation frames (_unit_frame) run in C++.
## A camera-only regroup takes a SoldierPrefetch job for this cell when one is ready.
func regroup(art: SoldierArt, world: SimWorld, cull: Rect2) -> bool:
	var fresh := world != art._grouped_world
	# Soldiers added between ticks: stale columns would be refused, and the whole session
	# would fall back to the GDScript path.
	var grown := _front.ids.size() != world.units.size()
	var advance := fresh or grown or world.tick != art._gait_tick
	var job: SoldierPrefetch.Job = null
	if advance:
		_prefetch.settle()
	else:
		job = _prefetch.take(world, cull, art._instance_limit, timers_key(art))
	for batch: SoldierArt.Batch in art._batches.values():
		batch.units.clear()
		batch.bodies.clear()
	art._queue_corpses(world, cull)
	# The simulation snapshot only changes on a new world or tick. A camera-only
	# regroup reuses these packed columns so C++ can keep projected positions and depth order.
	if advance:
		if not _prepared_for(world):
			_gather(art, world)
		var used := _front
		_front = _back
		_back = used
		_front.world = world
		_front.tick = world.tick
	_back.world = null
	if job != null and job.batch_count != art._batch_list.size():
		job = null  # the corpses in this cell needed a new atlas
	var done := false
	if job != null:
		done = _apply(art, world, job.orders, job.selected)
	elif fused:
		done = _regroup_select(art, world, cull, advance, fresh)
	else:
		done = _regroup_then_select(art, world, cull, advance, fresh)
	if not done:
		return false
	art._gait_tick = world.tick
	art._grouped_world = world
	art._grouped_tick = world.tick
	art._grouped_cull = cull
	return true


## After a render(): when the camera is moving, offers the pool the regroup for the next
## cull cell along its last step ([param shown]: this frame's view, as render() got it).
## Not when the next tick is likely to come first, since a new tick regroups anyway.
func ahead(art: SoldierArt, world: SimWorld, shown: Rect2, alpha: float, delta: float) -> void:
	var step := shown.position - _last_shown.position
	var steady := shown.size == _last_shown.size and _glides <= 1
	_last_shown = shown
	_glides = 0
	if not (steady and _ready_to_offer(art, world)) or step == Vector2.ZERO:
		return
	var frames := _frames_to_edge(shown, step)
	var to_tick := (1.0 - alpha) / float(SimWorld.TICK_RATE)
	var cull := art._grouped_cull
	# Rounding: the cell may change a frame later than the edge says, so look at the next too.
	for k in range(frames, frames + 2):
		if k > SoldierPrefetch.LOOKAHEAD or delta > 0.0 and float(k) * delta > to_tick:
			return
		var next := SoldierArt.cull_of(Rect2(shown.position + step * float(k), shown.size))
		if next != cull:
			_prefetch.offer(_sprites, _front, art, world, next, timers_key(art))
			return


## Prefetch is on and the last regroup's columns are this world's and tick's.
func _ready_to_offer(art: SoldierArt, world: SimWorld) -> bool:
	return (
		SoldierPrefetch.enabled
		and prefetching
		and art._grouped_world == world
		and _front.world == world
		and _front.tick == world.tick
		and _front.ids.size() == world.units.size()
	)


## Frames (at least 1) until a view moving by [param step] a frame takes its cull edges
## across the next grid line, rounded down; SoldierArt.cull_of decides.
static func _frames_to_edge(shown: Rect2, step: Vector2) -> int:
	var grid := SoldierArt.CULL_GRID
	var low := shown.position - Vector2.ONE * SoldierArt.CULL_MARGIN
	var high := shown.end + Vector2.ONE * SoldierArt.CULL_MARGIN
	var best := INF
	for axis in 2:
		var s := step[axis]
		if s > 0.0:
			best = minf(best, (floorf(low[axis] / grid) * grid + grid - low[axis]) / s)
			best = minf(best, (ceilf(high[axis] / grid) * grid - high[axis]) / s)
		elif s < 0.0:
			best = minf(best, (low[axis] - floorf(low[axis] / grid) * grid) / -s)
			best = minf(best, (high[axis] - (ceilf(high[axis] / grid) * grid - grid)) / -s)
	if best >= float(SoldierPrefetch.LOOKAHEAD):
		return SoldierPrefetch.LOOKAHEAD + 1
	return maxi(1, floori(best))


## What the frames depend on besides the tick: the hit and strike timers.
static func timers_key(art: SoldierArt) -> int:
	return hash([art.flashes, art.strikes])


## One call for every atlas (NativeSprites.regroup_select): the lists, frames and columns of
## _regroup_then_select, without a crossing per atlas.
func _regroup_select(
	art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
) -> bool:
	var c := _front
	var batches := art._batch_list.size()
	var units := world.units
	var lists: Array = _sprites.call(
		&"regroup_select",
		units,
		c.ids,
		c.starts,
		c.ends,
		c.heights,
		c.velocities,
		c.speeds,
		c.alongs,
		c.squad_x,
		c.batches,
		c.slots,
		c.teams,
		c.sizes,
		c.states,
		c.run_ticks,
		c.cooldowns,
		c.intervals,
		c.kinds,
		art.flashes,
		art.strikes,
		cull,
		batches,
		art._instance_limit,
		advance,
		fresh,
		world.tick
	)
	if lists.size() != batches * REGROUP_COLUMNS:
		return false
	for b in batches:
		var at := b * REGROUP_COLUMNS
		# Typed like world.units by the kernel; anything else is not a list of soldiers.
		if typeof(lists[at]) != TYPE_ARRAY:
			return false
		var listed: Array = lists[at]
		if not units.is_same_typed(listed):
			return false
		var batch := art._batch_list[b]
		var picked_units: Array[SimUnit] = listed
		var picked := picked_units.size()
		if not valid_columns(lists, picked, at + 1):
			return false
		SoldierArt._reserve(batch, batch.bodies.size() + picked, art._instance_limit)
		batch.units = picked_units
		_assign(batch, lists, at + 1)
	return true


## A version 5 library: regroup, then select per atlas.
func _regroup_then_select(
	art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
) -> bool:
	return _apply(art, world, _cull(art, cull, advance, fresh), [])


## Fills the atlases from per-atlas unit orders and, when known, their selected columns
## (a prefetch job's); empty [param selected]: select here.
func _apply(art: SoldierArt, world: SimWorld, lists: Array, selected: Array) -> bool:
	if lists.size() != art._batch_list.size():
		return false
	var units := world.units
	for b in art._batch_list.size():
		if typeof(lists[b]) != TYPE_PACKED_INT32_ARRAY:
			return false
		var batch := art._batch_list[b]
		var order: PackedInt32Array = lists[b]
		var picked := order.size()
		for unit_index in order:
			if unit_index < 0 or unit_index >= units.size():
				return false
		SoldierArt._reserve(batch, batch.bodies.size() + picked, art._instance_limit)
		var columns: Array = (
			selected[b] if not selected.is_empty() else _select(art, order, world.tick)
		)
		if not valid_columns(columns, picked):
			return false
		_assign(batch, columns, 0)
		for i in picked:
			batch.units.append(units[order[i]])
	return true


## Takes select's nine columns, from [param at] on, as the batch's.
static func _assign(batch: SoldierArt.Batch, columns: Array, at: int) -> void:
	for i in COLUMN_FIELDS.size():
		batch.set(COLUMN_FIELDS[i], columns[at + i])


func _cull(art: SoldierArt, cull: Rect2, advance: bool, fresh: bool) -> Array:
	var c := _front
	return _sprites.call(
		&"regroup",
		c.ids,
		c.ends,
		c.heights,
		c.velocities,
		c.speeds,
		c.alongs,
		c.squad_x,
		c.batches,
		cull,
		art._batch_list.size(),
		art._instance_limit,
		advance,
		fresh
	)


func _select(art: SoldierArt, order: PackedInt32Array, tick: int) -> Array:
	var c := _front
	return _sprites.call(
		&"select",
		order,
		c.ids,
		c.starts,
		c.ends,
		c.heights,
		c.slots,
		c.teams,
		c.sizes,
		c.velocities,
		c.speeds,
		c.states,
		c.run_ticks,
		c.cooldowns,
		c.intervals,
		c.kinds,
		art.flashes,
		art.strikes,
		tick
	)


## [param columns] holds select's arrays from [param start] on (the whole array from 0),
## each [param expected] long.
static func valid_columns(columns: Array, expected: int, start: int = 0) -> bool:
	var end := start + SELECT_TYPES.size()
	if columns.size() < end or (start == 0 and columns.size() != end):
		return false
	for i in SELECT_TYPES.size():
		# All types in this ABI are packed arrays and share size(); guard before the call.
		if typeof(columns[start + i]) != SELECT_TYPES[i]:
			return false
		@warning_ignore("unsafe_method_access")
		var count: int = columns[start + i].size()
		if count != expected:
			return false
	return true


func _prepared_for(world: SimWorld) -> bool:
	var fits := _back.ids.size() == world.units.size()
	return fits and _back.world == world and _back.tick == world.tick


## Packs the per-soldier columns. [param worker]: called off the main thread, so it must not
## create batches; returns false when a soldier needs one that does not exist yet.
func _gather(art: SoldierArt, world: SimWorld, worker: bool = false) -> bool:
	var units := world.units
	var count := units.size()
	var c := _back
	c.ids.resize(count)
	c.starts.resize(count)
	c.ends.resize(count)
	c.heights.resize(count)
	c.velocities.resize(count)
	c.speeds.resize(count)
	c.alongs.resize(count)
	c.squad_x.resize(count)
	c.batches.resize(count)
	c.slots.resize(count)
	c.teams.resize(count)
	c.sizes.resize(count)
	c.states.resize(count)
	c.run_ticks.resize(count)
	c.cooldowns.resize(count)
	c.intervals.resize(count)
	c.kinds.resize(count)
	c.headings.resize(count)
	# Locals share the arrays (packed arrays are references): faster than c.x[k] writes.
	var out_ids := c.ids
	var out_starts := c.starts
	var out_ends := c.ends
	var out_heights := c.heights
	var out_velocities := c.velocities
	var out_speeds := c.speeds
	var out_alongs := c.alongs
	var out_squad_x := c.squad_x
	var out_batches := c.batches
	var out_slots := c.slots
	var out_teams := c.teams
	var out_sizes := c.sizes
	var out_states := c.states
	var out_run_ticks := c.run_ticks
	var out_cooldowns := c.cooldowns
	var out_intervals := c.intervals
	var out_kinds := c.kinds
	var out_headings := c.headings
	var attacking := SimUnit.State.ATTACKING
	# Soldiers come squad by squad: what depends only on the type or the squad is looked up
	# when it changes, not for every soldier.
	var last_def: UnitDef = null
	var batch_index := -1
	var captain := false
	var size := 1.0
	var speed := 0.0
	var kind := 0
	var interval := 0
	var last_squad := -2
	var squad: SimSquad = null
	var squad_x := NAN
	var front := Vector2.ZERO
	for k in count:
		var unit := units[k]
		var def := unit.def
		if def != last_def:
			last_def = def
			var batch: SoldierArt.Batch = null
			if not worker:
				batch = art._batch_for(def)
			elif art._def_batch.has(def):
				batch = art._def_batch[def]
			else:
				return false
			batch_index = batch.index if batch != null else -1
			captain = batch != null and SoldierAttackArt.individual_look(def)
			size = art._def_size[def]
			speed = def.speed
			interval = def.attack_interval_ticks
			kind = 0
			if ArmySpriteCatalog.model(def) in ArmySpriteCatalog.CAVALRY:
				kind |= CAVALRY
			if def.is_ranged():
				kind |= RANGED
			if def.tier == 5:
				kind |= ELITE
		if unit.squad_id != last_squad:
			last_squad = unit.squad_id
			squad = world.get_squad(last_squad)
			squad_x = squad.facing.x if squad != null else NAN
			front = squad.facing if squad != null else Vector2.ZERO
		out_ids[k] = unit.id
		var offset := Vector2.ZERO
		if unit.z > 0.0 and world.siege != null:
			offset = BattleSpace.rampart_deck_offset(unit, squad, world.siege.fortress)
		out_starts[k] = unit.prev_pos + offset
		out_ends[k] = unit.pos + offset
		out_heights[k] = unit.z
		out_velocities[k] = unit.velocity
		out_speeds[k] = speed
		# SoldierFacing.wanted: the gap along the field to the target he is striking.
		var along := NAN
		var walks := unit.velocity.length() > speed * SoldierFacing.WALK_SHARE
		var toward := unit.velocity if walks else front
		if unit.state == attacking and unit.target_id >= 0:
			var target := world.get_unit(unit.target_id)
			if target != null:
				along = target.pos.x - unit.pos.x
				var gap := target.pos - unit.pos
				toward = gap if gap.length() > SoldierFacing.TARGET_DEADZONE else toward
		out_headings[k] = toward
		out_alongs[k] = along
		out_squad_x[k] = squad_x
		if captain:
			var model := art._attack_art.actor_model(unit, squad)
			var own: SoldierArt.Batch = art._batches.get(model) if worker else art._batch(model)
			if own == null:
				return false
			out_batches[k] = own.index
		else:
			out_batches[k] = batch_index
		out_slots[k] = unit.slot_index
		out_teams[k] = unit.team
		out_sizes[k] = size
		out_states[k] = unit.state
		out_run_ticks[k] = unit.run_ticks
		out_cooldowns[k] = unit.cooldown_ticks
		out_intervals[k] = interval
		out_kinds[k] = kind
	return true
