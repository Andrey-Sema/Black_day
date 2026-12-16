class_name SoldierArtNative
extends RefCounted
## The C++ path of SoldierArt (NativeSprites, native/src/native_sprites.*): the per-frame glide
## and the per-tick regroup. SoldierArt's own GDScript stays the reference and the fallback
## without the library; tests/sim/test_native_sprites.gd checks that both draw the same
## sprites, bit for bit. A part of SoldierArt split off (it reaches into its batches).

const CLASS: StringName = &"NativeSprites"
## What the GDScript reference does now (NativeSprites.version). Older builds are not used.
const VERSION: int = 6
## The oldest library still driven: version 5 has no regroup_select, so its camera and tick
## regroups take the two-call path (regroup, then select per atlas).
const MIN_VERSION: int = 5
## Entries per atlas in NativeSprites.regroup_select: the units picked, then select's columns.
const REGROUP_COLUMNS: int = 10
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

## The library has NativeSprites.regroup_select (version 6): one call regroups and selects
## every atlas. Off: regroup, then select per atlas (version 5, and the A/B tools).
var fused: bool = false

var _sprites: Object
## Per world unit, gathered once per regroup (in the world's order).
var _ids := PackedInt32Array()
var _starts := PackedVector2Array()
var _ends := PackedVector2Array()
var _heights := PackedFloat64Array()
var _velocities := PackedVector2Array()
var _speeds := PackedFloat64Array()
var _alongs := PackedFloat64Array()
var _squad_x := PackedFloat64Array()
var _batches := PackedInt32Array()
var _slots := PackedInt32Array()
var _teams := PackedInt32Array()
var _sizes := PackedFloat32Array()
var _states := PackedInt32Array()
var _run_ticks := PackedInt32Array()
var _cooldowns := PackedInt32Array()
var _intervals := PackedInt32Array()
## Per soldier: CAVALRY, RANGED and ELITE bits (NativeSprites.select).
var _kinds := PackedByteArray()
## The world and tick the columns above were gathered for by prepare() on the simulation
## worker; regroup() then skips its own gather for that tick (null: not prepared).
var _prepared_world: SimWorld = null
var _prepared_tick: int = -1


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
	return path


func reset() -> void:
	_sprites.call(&"reset")
	_prepared_world = null


## Simulation worker (SimRunner.after_job), right after the job's last tick: the per-tick
## gather, so the main thread's regroup() does not repeat it. It only reads the world and
## the batches that already exist; a soldier whose atlas has no batch yet leaves the gather
## to regroup(), which may create batches (nodes) on the main thread.
func prepare(art: SoldierArt, world: SimWorld) -> void:
	_prepared_world = null
	if _gather(art, world, true):
		_prepared_world = world
		_prepared_tick = world.tick


## SoldierArt.glide: the same feet, frames and buffers as its loop.
func glide(
	art: SoldierArt, alpha: float, now: float, delta: float, follow: float, settle: float
) -> bool:
	var tick := art._grouped_tick
	_sprites.call(&"begin_frame")
	for batch: SoldierArt.Batch in art._batches.values():
		batch.count = 0
		SoldierArt._draw_corpses(batch, tick)
		var output: PackedFloat32Array = _sprites.call(
			&"glide_batch",
			batch.buffer,
			batch.count,
			batch.center,
			batch.ids,
			batch.frames,
			batch.facings,
			batch.starts,
			batch.ends,
			batch.heights,
			batch.slots,
			batch.teams,
			batch.sizes,
			alpha,
			now,
			delta,
			follow,
			settle,
			tick,
			art.drawn
		)
		var placed: int = _sprites.call(&"placed_count")
		var mesh := batch.node.multimesh
		if (
			output.size() != batch.buffer.size()
			or placed < batch.count
			or placed > mesh.instance_count
		):
			return false
		batch.count = placed
		batch.buffer = output
		RenderingServer.multimesh_set_buffer(mesh.get_rid(), batch.buffer)
		mesh.visible_instance_count = batch.count
	_sprites.call(&"end_frame")
	return true


## SoldierArt._regroup: one pass here gathers what the kernel needs from the world; gait,
## facing, culling, atlas lists, depth order and animation frames (_unit_frame) run in C++.
func regroup(art: SoldierArt, world: SimWorld, cull: Rect2) -> bool:
	var fresh := world != art._grouped_world
	var advance := fresh or world.tick != art._gait_tick
	for batch: SoldierArt.Batch in art._batches.values():
		batch.units.clear()
		batch.bodies.clear()
	art._queue_corpses(world, cull)
	# The simulation snapshot only changes on a new world or tick. A camera-only
	# regroup still culls and sorts, but can reuse these packed input columns.
	if advance and not _prepared_for(world):
		_gather(art, world)
	_prepared_world = null
	if fused:
		if not _regroup_select(art, world, cull, advance, fresh):
			return false
	elif not _regroup_then_select(art, world, cull, advance, fresh):
		return false
	art._gait_tick = world.tick
	art._grouped_world = world
	art._grouped_tick = world.tick
	art._grouped_cull = cull
	return true


## One call for every atlas (NativeSprites.regroup_select): the lists, frames and columns of
## _regroup_then_select, without a crossing per atlas.
func _regroup_select(
	art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
) -> bool:
	var batches := art._batch_list.size()
	var units := world.units
	var lists: Array = _sprites.call(
		&"regroup_select",
		units,
		_ids,
		_starts,
		_ends,
		_heights,
		_velocities,
		_speeds,
		_alongs,
		_squad_x,
		_batches,
		_slots,
		_teams,
		_sizes,
		_states,
		_run_ticks,
		_cooldowns,
		_intervals,
		_kinds,
		art.flashes,
		art.strikes,
		cull,
		batches,
		art._instance_limit,
		advance,
		fresh,
		world.tick
	)
	return fill(art, lists, units)


## The batches from a regroup_select packet [param lists] for the world's [param units].
func fill(art: SoldierArt, lists: Array, units: Array[SimUnit]) -> bool:
	var batches := art._batch_list.size()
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
		batch.ids = lists[at + 1]
		batch.starts = lists[at + 2]
		batch.ends = lists[at + 3]
		batch.heights = lists[at + 4]
		batch.slots = lists[at + 5]
		batch.teams = lists[at + 6]
		batch.sizes = lists[at + 7]
		batch.facings = lists[at + 8]
		batch.frames = lists[at + 9]
	return true


## A version 5 library: regroup, then select per atlas.
func _regroup_then_select(
	art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
) -> bool:
	var lists: Array = _sprites.call(
		&"regroup",
		_ids,
		_ends,
		_heights,
		_velocities,
		_speeds,
		_alongs,
		_squad_x,
		_batches,
		cull,
		art._batch_list.size(),
		art._instance_limit,
		advance,
		fresh
	)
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
		var columns: Array = _sprites.call(
			&"select",
			order,
			_ids,
			_starts,
			_ends,
			_heights,
			_slots,
			_teams,
			_sizes,
			_velocities,
			_speeds,
			_states,
			_run_ticks,
			_cooldowns,
			_intervals,
			_kinds,
			art.flashes,
			art.strikes,
			world.tick
		)
		if not valid_columns(columns, picked):
			return false
		batch.ids = columns[0]
		batch.starts = columns[1]
		batch.ends = columns[2]
		batch.heights = columns[3]
		batch.slots = columns[4]
		batch.teams = columns[5]
		batch.sizes = columns[6]
		batch.facings = columns[7]
		batch.frames = columns[8]
		for i in picked:
			batch.units.append(units[order[i]])
	return true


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
	return (
		_prepared_world == world
		and _prepared_tick == world.tick
		and _ids.size() == world.units.size()
	)


## Packs the per-soldier columns. [param worker]: called off the main thread, so it must not
## create batches; returns false when a soldier needs one that does not exist yet.
func _gather(art: SoldierArt, world: SimWorld, worker: bool = false) -> bool:
	var units := world.units
	var count := units.size()
	_ids.resize(count)
	_starts.resize(count)
	_ends.resize(count)
	_heights.resize(count)
	_velocities.resize(count)
	_speeds.resize(count)
	_alongs.resize(count)
	_squad_x.resize(count)
	_batches.resize(count)
	_slots.resize(count)
	_teams.resize(count)
	_sizes.resize(count)
	_states.resize(count)
	_run_ticks.resize(count)
	_cooldowns.resize(count)
	_intervals.resize(count)
	_kinds.resize(count)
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
			captain = batch != null and def.has_tag(&"captain")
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
		_ids[k] = unit.id
		var offset := Vector2.ZERO
		if unit.z > 0.0 and world.siege != null:
			offset = BattleSpace.rampart_deck_offset(unit, squad, world.siege.fortress)
		_starts[k] = unit.prev_pos + offset
		_ends[k] = unit.pos + offset
		_heights[k] = unit.z
		_velocities[k] = unit.velocity
		_speeds[k] = speed
		# SoldierFacing.wanted: the gap along the field to the target he is striking.
		var along := NAN
		if unit.state == attacking and unit.target_id >= 0:
			var target := world.get_unit(unit.target_id)
			if target != null:
				along = target.pos.x - unit.pos.x
		_alongs[k] = along
		_squad_x[k] = squad_x
		if captain:
			var model := ArmySpriteCatalog.captain_model(def, squad.look)
			var own: SoldierArt.Batch = art._batches.get(model) if worker else art._batch(model)
			if own == null:
				return false
			_batches[k] = own.index
		else:
			_batches[k] = batch_index
		_slots[k] = unit.slot_index
		_teams[k] = unit.team
		_sizes[k] = size
		_states[k] = unit.state
		_run_ticks[k] = unit.run_ticks
		_cooldowns[k] = unit.cooldown_ticks
		_intervals[k] = interval
		_kinds[k] = kind
	return true
