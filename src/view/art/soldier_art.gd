class_name SoldierArt
extends Node2D
## Batches visible units by their atlas. Battle state selects the frame, color, and facing.
## Work that depends only on the simulation (which soldiers are visible, their atlas, depth
## order, animation frame and facing) runs once per tick or when the view moves; every frame
## only interpolates positions and writes one MultiMesh buffer per atlas.
##
## That per-tick pass also copies what the frames need (both ends of each soldier's step, its
## height, slot and team), so a frame never reads a SimUnit: [method glide] draws a frame
## while the background job is still writing the world (BattleSession._hold_frame).

const LEGACY_SCALE: float = 0.27
const LIMIT: int = 1400
## Profiling-only upper bound; shipping callers keep the legacy per-atlas allocation cap.
const EXPERIMENT_LIMIT: int = 12000
## Floats per sprite in a MultiMesh buffer: 2D transform (8) and custom data (4).
const STRIDE: int = 12
const VISIBLE_BOUNDS := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)
const CORPSES: int = 160
const ATTACK_TICKS: int = 10
const HIT_TICKS: int = 6
const SHADER := preload("res://src/view/art/soldiers.gdshader")
## Soldiers pushed about in a crowd shake by a pixel or two at the tick rate. Drawn positions
## follow the simulation through a low-pass, at most this far behind (px)...
const SMOOTH_LAG: float = 8.0
## ...closing the gap at this rate (per second) for a soldier at rest, so jitter fades...
const SMOOTH_RATE: float = 12.0
## ...and faster by this much per px/s of his steady speed (a "one euro" filter): a walking
## soldier is drawn close to his place, not 80 ms behind it, and a new order shows at once.
## A shoved one goes back and forth, so his steady speed, below, stays near zero.
const SMOOTH_SPEED_GAIN: float = 1.5
## The steady speed is the drawn target's speed through a low-pass of this rate (per second):
## slow enough to average out the tick-rate shoving of a crowd.
const SPEED_RATE: float = 8.0
## Steady speeds below this (px/s) do not count: the drift of a crowd that leans one way.
const SPEED_FLOOR: float = 10.0
## The culled area is snapped to this grid (px), so a slowly panning camera regroups the
## soldiers only when it crosses a cell, not every frame.
const CULL_GRID: float = 128.0
## Soldiers this far (px) outside the shown rect are still grouped, so a sprite straddling
## the edge is drawn whole.
const CULL_MARGIN: float = 104.0

var history: FrameHistory
var palette_pair := Vector2i(0, 1)
var crossing := WallCrossing.new()
## Where each soldier was drawn this frame; selection rings and health bars use it too.
var drawn: Dictionary[int, Vector2] = {}
var flashes: Dictionary[int, int] = {}
var strikes: Dictionary[int, int] = {}
var _attack_art := SoldierAttackArt.new()
var _alt_strikes: Dictionary[int, int] = {}
## Last frame's positions: swapped with the current ones, never copied.
var _drawn_before: Dictionary[int, Vector2] = {}
## Where each soldier was meant to be drawn (before smoothing) and his steady speed there
## (SMOOTH_SPEED_GAIN), this frame and the last: swapped like drawn.
var _aims: Dictionary[int, Vector2] = {}
var _aims_before: Dictionary[int, Vector2] = {}
var _speeds: Dictionary[int, Vector2] = {}
var _speeds_before: Dictionary[int, Vector2] = {}
var _batches: Dictionary[StringName, Batch] = {}
## Keep only immutable paired textures across a reset until the next render. Main thread only.
var _previous_atlases: Dictionary[StringName, Texture2D] = {}
var _color_safe: bool = false
var _light := Color.WHITE
## Who stands behind the northern wall (frame.b = 2, drawn faint).
var _veil := WallVeil.new()
var _views := SoldierViews.new()  ## front and back views, where their art exists
## Atlas batch per unit type (null for flyers, drawn elsewhere) and sprite size per type.
var _def_batch: Dictionary[UnitDef, Batch] = {}
var _def_size: Dictionary[UnitDef, float] = {}
var _grouped_world: SimWorld
## Walk-cycle hold per soldier (SoldierGait), advanced once per simulated tick.
var _gait: Dictionary[int, int] = {}
var _gait_before: Dictionary[int, int] = {}
## Drawn side per soldier (SoldierFacing, packed with its turn streak), advanced with the gait.
var _facing: Dictionary[int, int] = {}
var _facing_before: Dictionary[int, int] = {}
var _gait_tick: int = -1
var _grouped_tick: int = -1
var _grouped_cull := Rect2()
## The C++ path of glide and regroup (SoldierArtNative), or null without the library: the
## GDScript here stays the reference and the fallback (docs/CPP_MODULES.md).
var _native: SoldierArtNative = null
var _instance_limit: int
## Batches in the order they were made (their index in NativeSprites.regroup).
var _batch_list: Array[Batch] = []
## Only batches with interpolated soldiers need a buffer submission between regroups.
var _moving: Array[Batch] = []


class Batch:
	var node: MultiMeshInstance2D
	var index: int = 0
	var center: Vector2
	var count: int = 0
	var body_count: int = 0
	var attack2_row := -1
	var officer := false
	var view_rows := ArmySpriteCatalog.NO_VIEWS  ## first atlas rows: front, back
	var view_hits := Vector2i.ZERO  ## 1 where the front (x) or back (y) has a hit row
	var views := PackedByteArray()  ## SoldierViews.View per unit, empty without views
	var refresh: bool = true
	## MultiMesh data per sprite: 8 floats of 2D transform, 4 of custom data; sent in one call.
	var buffer := PackedFloat32Array()
	var units: Array[SimUnit] = []
	var bodies: Array[SimCorpse] = []
	## Per visible unit, in depth order: animation frame and facing for the current tick.
	var frames := PackedColorArray()
	var facings := PackedFloat32Array()
	## Per visible unit, copied from the world with the frames: id, where its step starts and
	## ends (prev_pos, pos), height, formation slot, team and sprite size.
	var ids := PackedInt32Array()
	var starts := PackedVector2Array()
	var ends := PackedVector2Array()
	var heights := PackedFloat32Array()
	var slots := PackedInt32Array()
	var teams := PackedInt32Array()
	var sizes := PackedFloat32Array()


func _init(instance_limit: int = LIMIT) -> void:
	_instance_limit = clampi(instance_limit, LIMIT, EXPERIMENT_LIMIT)
	_native = SoldierArtNative.create()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _native != null:
		# A prefetch job reads this art's columns: let it finish before they go.
		_native.drain()


## True when the C++ kernels draw the soldiers.
func is_native() -> bool:
	return _native != null


func palettes(blue: int, red: int, color_safe: bool = false) -> void:
	palette_pair = Vector2i(blue, red)
	_color_safe = color_safe
	for batch: Batch in _batches.values():
		_apply_palette(batch.node.material as ShaderMaterial)


func reset() -> void:
	flashes.clear()
	strikes.clear()
	_alt_strikes.clear()
	_attack_art = SoldierAttackArt.new()
	_views = SoldierViews.new()
	crossing.reset()
	drawn.clear()
	_drawn_before.clear()
	_aims.clear()
	_aims_before.clear()
	_speeds.clear()
	_speeds_before.clear()
	if _native != null:
		_native.reset()
	_def_batch.clear()
	_def_size.clear()
	_grouped_world = null
	_facing.clear()
	for kind: StringName in _batches:
		var batch := _batches[kind]
		_previous_atlases[kind] = batch.node.texture
		batch.node.visible = false
		batch.node.queue_free()
	_batches.clear()
	_batch_list.clear()
	_moving.clear()


func events(messages: Array[SimEvent], tick: int, world: SimWorld = null) -> void:
	_attack_art.animate(self, messages, tick, world)


## Simulation worker, after a job's ticks (SimRunner.after_job): packs what the next
## render()'s regroup needs from [param world], so the main thread does not. Reads only.
func prepare(world: SimWorld, live: SimRunner.Live = null) -> void:
	var native := _native
	if native != null:
		if live != null and live.stopped.is_empty() and live.applied == world.tick:
			if SoldierStream.prepare_rows(native, self, world, live.published_actors):
				return
		native.prepare(self, world)


func render(world: SimWorld, alpha: float, shown: Rect2, delta: float = 0.0) -> void:
	var light := BattleLight.at(world.front)
	if light != _light:
		_light = light
		for batch: Batch in _batches.values():
			var material := batch.node.material as ShaderMaterial
			material.set_shader_parameter("battle_light", _light)
	var cull := cull_of(shown)
	if world != _grouped_world or world.tick != _grouped_tick or cull != _grouped_cull:
		_regroup(world, cull)
		_attack_art.style(_batch_list, _alt_strikes, world.db.rules.morale.wound_percent)
		_views.style(world, _batch_list)
		_moving.clear()
		for batch in _batch_list:
			# The death frame and the visible bodies only change on a tick or camera regroup.
			batch.count = 0
			_draw_corpses(batch, world.tick)
			batch.body_count = batch.count
			if not batch.ids.is_empty():
				_moving.append(batch)
				continue
			var mesh := batch.node.multimesh
			if batch.count > 0 and batch.refresh:
				RenderingServer.multimesh_set_buffer(mesh.get_rid(), batch.buffer)
				batch.refresh = false
			if mesh.visible_instance_count != batch.count:
				mesh.visible_instance_count = batch.count
		_previous_atlases.clear()
	glide(alpha, delta)
	if _native != null:
		# Starts the next camera-only regroup on the worker pool (SoldierPrefetch).
		_native.ahead(self, world, shown, alpha, delta)


## Draws the soldiers grouped at the last render() at [param alpha] of their step, without
## the world. Soldiers the camera has panned to since then appear at the next render().
func glide(alpha: float, delta: float = 0.0) -> void:
	if _grouped_world == null:
		return
	var tick := _grouped_tick
	var now := float(tick) + alpha
	var previous := _drawn_before
	_drawn_before = drawn
	drawn = previous
	drawn.clear()
	previous = _drawn_before
	var settle := 1.0 - exp(-delta * SPEED_RATE)
	var follow := 1.0 - exp(-delta * SMOOTH_RATE)
	if _native != null:
		if _native.glide(self, alpha, now, delta, follow, settle):
			return
		_native = null
		drawn.clear()
		push_warning("NativeSprites glide rejected; continuing on the GDScript path")
	var aims_before := _aims
	_aims = _aims_before
	_aims_before = aims_before
	_aims.clear()
	var speeds_before := _speeds
	_speeds = _speeds_before
	_speeds_before = speeds_before
	_speeds.clear()
	for batch in _moving:
		batch.count = batch.body_count
		for i in batch.ids.size():
			var id := batch.ids[i]
			var frame := batch.frames[i]
			var climbing := crossing.climbing(id)
			if climbing:
				var row := SoldierViews.climb_row(batch, i)
				var walk := _frame(row, (tick / 2) % SliceRig.FRAMES, batch.teams[i])
				frame = Color(walk.r, walk.g, frame.b, frame.a)
			var target := BattleSpace.project(
				batch.starts[i].lerp(batch.ends[i], alpha), batch.heights[i]
			)
			var aim := crossing.place(id, batch.slots[i], target, now)
			var foot := aim
			if not climbing and previous.has(id) and delta > 0.0:
				var speed := Vector2.ZERO
				if aims_before.has(id):
					var moving := (aim - aims_before[id]) / delta
					var steady: Vector2 = speeds_before.get(id, Vector2.ZERO)
					speed = steady.lerp(moving, settle)
				_speeds[id] = speed
				foot = _follow(previous[id], aim, speed, delta, follow)
			_aims[id] = aim
			drawn[id] = foot
			_place(batch, foot, batch.facings[i], frame, batch.sizes[i])
		var mesh := batch.node.multimesh
		RenderingServer.multimesh_set_buffer(mesh.get_rid(), batch.buffer)
		mesh.visible_instance_count = batch.count
	crossing.prune(drawn)


## Once per tick (or when the view moves): which soldiers are visible, in which atlas, in
## what depth order, with which animation frame and facing.
func _regroup(world: SimWorld, cull: Rect2) -> void:
	if world != _grouped_world or _veil.due(world.tick):
		_veil.read(world)
		if _native != null:
			_native.veil(_veil)
	if _native != null:
		if _native.regroup(self, world, cull):
			return
		_native = null
		push_warning("NativeSprites regroup rejected; continuing on the GDScript path")
	if world != _grouped_world or world.tick != _gait_tick:
		_advance_gait(world)
	_grouped_world = world
	_grouped_tick = world.tick
	_grouped_cull = cull
	for batch: Batch in _batches.values():
		batch.units.clear()
		batch.bodies.clear()
	_queue_corpses(world, cull)
	for unit in world.units:
		var batch := _batch_for(unit.def)
		if batch != null and SoldierAttackArt.individual_look(unit.def):
			batch = _batch(_attack_art.actor_model(unit, world.get_squad(unit.squad_id)))
		if batch != null and cull.has_point(BattleSpace.project(unit.pos, unit.z)):
			batch.units.append(unit)
	for batch: Batch in _batches.values():
		batch.units.sort_custom(_deeper)
		if batch.units.size() > _instance_limit:
			batch.units.resize(_instance_limit)
		_reserve(batch, batch.bodies.size() + batch.units.size(), _instance_limit)
		var count := batch.units.size()
		batch.frames.resize(count)
		batch.facings.resize(count)
		batch.ids.resize(count)
		batch.starts.resize(count)
		batch.ends.resize(count)
		batch.heights.resize(count)
		batch.slots.resize(count)
		batch.teams.resize(count)
		batch.sizes.resize(count)
		for i in count:
			var unit := batch.units[i]
			var state: int = _facing.get(unit.id, 1)
			batch.facings[i] = float(SoldierFacing.side(state))
			batch.frames[i] = unit_frame(unit, world.tick)
			batch.ids[i] = unit.id
			var offset := Vector2.ZERO
			if unit.z > 0.0 and world.siege != null:
				offset = BattleSpace.rampart_deck_offset(
					unit, world.get_squad(unit.squad_id), world.siege.fortress
				)
			batch.starts[i] = unit.prev_pos + offset
			batch.ends[i] = unit.pos + offset
			batch.heights[i] = unit.z
			batch.slots[i] = unit.slot_index
			batch.teams[i] = unit.team
			batch.sizes[i] = _def_size[unit.def]


## Back to front: by depth on the field, ties by id (NativeSprites.regroup sorts alike).
static func _deeper(a: SimUnit, b: SimUnit) -> bool:
	return a.pos.y < b.pos.y or (a.pos.y == b.pos.y and a.id < b.id)


func _advance_gait(world: SimWorld) -> void:
	var fresh := world != _grouped_world
	_gait_tick = world.tick
	var previous := _gait_before
	_gait_before = _gait
	_gait = previous
	_gait.clear()
	var previous_facing := _facing_before
	_facing_before = _facing
	_facing = previous_facing
	_facing.clear()
	for unit in world.units:
		var held: int = 0 if fresh else _gait_before.get(unit.id, 0)
		_gait[unit.id] = SoldierGait.next_hold(held, unit.velocity)
		var wanted := SoldierFacing.wanted(world, unit, world.get_squad(unit.squad_id))
		if fresh or not _facing_before.has(unit.id):
			_facing[unit.id] = SoldierFacing.start(wanted)
		else:
			_facing[unit.id] = SoldierFacing.next(_facing_before[unit.id], wanted)


## The batch drawing [param def] (null for flyers), with its sprite size, cached per type.
func _batch_for(def: UnitDef) -> Batch:
	if _def_batch.has(def):
		return _def_batch[def]
	var batch: Batch = null if def.has_tag(&"flyer") else _batch(ArmySpriteCatalog.model(def))
	_def_batch[def] = batch
	_def_size[def] = 1.18 if _legacy_rider(def) else 1.0
	return batch


## The area grouped for [param shown]: the shown rect and a margin, snapped to the grid.
static func cull_of(shown: Rect2) -> Rect2:
	return _snapped(shown.grow(CULL_MARGIN))


static func _snapped(area: Rect2) -> Rect2:
	var start := (area.position / CULL_GRID).floor() * CULL_GRID
	var end := (area.end / CULL_GRID).ceil() * CULL_GRID
	return Rect2(start, end - start)


static func _smooth(shown_at: Vector2, target: Vector2, follow: float) -> Vector2:
	var gap := target - shown_at
	var at := shown_at + gap * follow
	return target + (at - target).limit_length(SMOOTH_LAG)


## One frame of the low-pass for a soldier drawn at [param shown_at] and meant to be at
## [param target]: the part of the gap ahead along his steady [param speed] closes faster
## (SMOOTH_SPEED_GAIN), the rest (shoves to the side or back) at the resting [param follow].
static func _follow(
	shown_at: Vector2, target: Vector2, speed: Vector2, delta: float, follow: float
) -> Vector2:
	var gap := target - shown_at
	var pace := speed.length() - SPEED_FLOOR
	if pace <= 0.0:
		return _smooth(shown_at, target, follow)
	var heading := speed.normalized()
	var ahead := heading * maxf(gap.dot(heading), 0.0)
	var fast := 1.0 - exp(-delta * (SMOOTH_RATE + SMOOTH_SPEED_GAIN * pace))
	var at := shown_at + ahead * fast + (gap - ahead) * follow
	return target + (at - target).limit_length(SMOOTH_LAG)


func unit_frame(unit: SimUnit, tick: int) -> Color:
	var hold: int = _gait.get(unit.id, 0)
	return _unit_frame(unit, tick, hold)


## [param hold]: the soldier's walk-cycle hold this tick (SoldierGait).
func _unit_frame(unit: SimUnit, tick: int, hold: int) -> Color:
	var action: int = SliceRig.Pose.IDLE
	var index := ((tick + unit.id) / 4) % SliceRig.FRAMES
	var flash := flashes.has(unit.id)
	if flash:
		action = SliceRig.Pose.HIT
		index = one_shot(tick, flashes[unit.id], HIT_TICKS)
	elif strikes.has(unit.id):
		action = SliceRig.Pose.ATTACK
		index = one_shot(tick, strikes[unit.id], ATTACK_TICKS)
	elif hold > 0 or unit.velocity.length_squared() > SoldierGait.WALK_SPEED_SQ:
		action = SliceRig.Pose.WALK
		if ArmySpriteCatalog.model(unit.def) in ArmySpriteCatalog.CAVALRY:
			var speed := unit.def.speed * Movement.RUN_THRESHOLD
			if unit.run_ticks >= 4 and unit.velocity.length_squared() >= speed * speed:
				action = ArmySpriteCatalog.GALLOP_ROW
				index = (tick * 2 / 3 + unit.id) % SliceRig.FRAMES
			else:
				index = (tick / 3 + unit.id) % SliceRig.FRAMES
		else:
			index = ((tick + unit.id) / 2) % SliceRig.FRAMES
	elif unit.state == SimUnit.State.BRACING:
		action = SliceRig.Pose.READY
	elif unit.def.is_ranged() and unit.cooldown_ticks > 0:
		action = SliceRig.Pose.RELOAD
		var duration := maxi(unit.def.attack_interval_ticks, 1)
		index = one_shot(tick, tick + unit.cooldown_ticks, duration)
	elif unit.state == SimUnit.State.ATTACKING:
		action = SliceRig.Pose.READY
	var frame := _frame(action, index, unit.team)
	frame.b = (1.0 if flash else 0.0) + (2.0 if _veil.hides(unit.prev_pos, unit.z) else 0.0)
	frame.a = 1.0 if unit.def.tier == 5 else 0.0
	return frame


static func one_shot(tick: int, until: int, duration: int) -> int:
	var elapsed := duration - (until - tick)
	return clampi((elapsed * SliceRig.FRAMES) / duration, 0, SliceRig.FRAMES - 1)


func _queue_corpses(world: SimWorld, cull: Rect2) -> void:
	for i in range(maxi(0, world.corpses.size() - CORPSES), world.corpses.size()):
		var body := world.corpses[i]
		if not body.def.has_tag(&"flyer") and cull.has_point(BattleSpace.project(body.pos)):
			_batch(ArmySpriteCatalog.model(body.def)).bodies.append(body)


static func _draw_corpses(batch: Batch, tick: int) -> void:
	for body in batch.bodies:
		var frame := clampi((tick - body.tick) / 2, 0, SliceRig.FRAMES - 1)
		var facing := 1.0 if body.team == 0 else -1.0
		var foot := BattleSpace.project(body.pos)
		var data := _frame(SliceRig.Pose.DEATH, frame, body.team)
		# Every corpse has the same scale. Reuse a frozen prefix until a
		# projected position, team or death frame actually changes.
		if not batch.refresh and batch.count < batch.body_count:
			var at := batch.count * STRIDE
			var origin := Vector2(
				foot.x + batch.center.x * 0.76 * facing, foot.y + batch.center.y * 0.76
			)
			if (
				batch.buffer[at + 3] == origin.x
				and batch.buffer[at + 7] == origin.y
				and batch.buffer[at + 8] == data.r
				and batch.buffer[at + 9] == data.g
			):
				batch.count += 1
				continue
		batch.refresh = true
		_place(batch, foot, facing, data, 0.76)


func _batch(kind: StringName) -> Batch:
	var cached: Batch = _batches.get(kind)
	if cached != null:
		return cached
	var batch := Batch.new()
	batch.attack2_row = ArmySpriteCatalog.attack2_row(kind)
	batch.view_rows = ArmySpriteCatalog.view_rows(kind)
	batch.view_hits = ArmySpriteCatalog.view_hits(kind)
	batch.officer = String(kind).begins_with(ArmySpriteCatalog.OFFICER_PREFIX)
	var node := MultiMeshInstance2D.new()
	batch.node = node
	node.texture = _previous_atlases.get(kind)
	if node.texture == null:
		var start := Time.get_ticks_usec() if history != null else 0
		node.texture = ArmySpriteCatalog.render_texture(kind)
		if history != null:
			history.event(FrameHistory.Event.NEW_ATLAS, start)
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var material := ShaderMaterial.new()
	material.shader = SHADER
	_apply_palette(material)
	node.material = material
	var cell := ArmySpriteCatalog.CELL
	var foot := ArmySpriteCatalog.FOOT
	var scale := ArmySpriteCatalog.SCALE
	if not ArmySpriteCatalog.painted(kind):
		var gun := kind == &"arquebusier"
		cell = Vector2(320.0, 256.0 if gun else 384.0)
		foot = Vector2(150.0, 237.0 if gun else 365.0)
		scale = LEGACY_SCALE
	material.set_shader_parameter(
		"atlas_grid", Vector2(SliceRig.FRAMES, ArmySpriteCatalog.atlas_row_count(kind))
	)
	material.set_shader_parameter("foot_uv", foot / cell)
	material.set_shader_parameter("quad_size", cell * scale)
	material.set_shader_parameter("mounted", kind in ArmySpriteCatalog.CAVALRY)
	material.set_shader_parameter("battle_light", _light)
	batch.center = (cell * 0.5 - foot) * scale
	var quad := QuadMesh.new()
	quad.size = cell * scale
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_2D
	mesh.use_custom_data = true
	mesh.mesh = quad
	node.multimesh = mesh
	_batches[kind] = batch
	batch.index = _batch_list.size()
	_batch_list.append(batch)
	add_child(node)
	# The instance buffer is written in one call, which does not update the bounds the
	# renderer culls a MultiMesh by: give each batch bounds covering any battlefield.
	RenderingServer.canvas_item_set_custom_rect(node.get_canvas_item(), true, VISIBLE_BOUNDS)
	return batch


func _apply_palette(material: ShaderMaterial) -> void:
	var blue := Heraldry.CLOTH[palette_pair.x]
	var red := Heraldry.CLOTH[palette_pair.y]
	material.set_shader_parameter("cloth_blue", Color("0072b2") if _color_safe else blue)
	material.set_shader_parameter("trim_blue", Heraldry.TRIM[palette_pair.x])
	SiegeCrewArt.cloth = Color("ef8a17") if _color_safe else red
	material.set_shader_parameter("cloth_red", SiegeCrewArt.cloth)
	material.set_shader_parameter("trim_red", Heraldry.TRIM[palette_pair.y])


static func _reserve(batch: Batch, required: int, limit: int) -> void:
	var mesh := batch.node.multimesh
	var needed := mini(limit, required)
	if needed > mesh.instance_count:
		# Keep allocations (and upload size) identical until a larger buffer is needed.
		var growth_limit := LIMIT if needed <= LIMIT else limit
		batch.refresh = true
		mesh.instance_count = mini(growth_limit, maxi(32, maxi(needed, mesh.instance_count * 2)))
	if batch.buffer.size() != mesh.instance_count * STRIDE:
		batch.buffer.resize(mesh.instance_count * STRIDE)


static func _place(batch: Batch, foot: Vector2, facing: float, data: Color, size: float) -> void:
	if batch.count * STRIDE >= batch.buffer.size():
		return
	var at := batch.count * STRIDE
	var buffer := batch.buffer
	# Row-major 2D transform (x axis, y axis, origin), then the custom data colour.
	buffer[at] = facing * size
	buffer[at + 1] = 0.0
	buffer[at + 2] = 0.0
	buffer[at + 3] = foot.x + batch.center.x * size * facing
	buffer[at + 4] = 0.0
	buffer[at + 5] = size
	buffer[at + 6] = 0.0
	buffer[at + 7] = foot.y + batch.center.y * size
	buffer[at + 8] = data.r
	buffer[at + 9] = data.g
	buffer[at + 10] = data.b
	buffer[at + 11] = data.a
	batch.count += 1


static func _legacy_rider(def: UnitDef) -> bool:
	return def.has_tag(&"cavalry") and not ArmySpriteCatalog.painted(ArmySpriteCatalog.model(def))


static func _expire(timers: Dictionary[int, int], tick: int) -> void:
	for id: int in timers.keys():
		if timers[id] <= tick:
			timers.erase(id)


static func _frame(action: int, frame: int, team: int) -> Color:
	return Color(float(action * SliceRig.FRAMES + frame) / 255.0, float(team != 0), 0, 0)
