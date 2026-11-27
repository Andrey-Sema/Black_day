class_name SoldierArt
extends Node2D
## Batches visible units by their atlas. Battle state selects the frame, color, and facing.

const LEGACY_SCALE: float = 0.27
const LIMIT: int = 1400
const CORPSES: int = 160
const ATTACK_TICKS: int = 10
const HIT_TICKS: int = 6
const SHADER := preload("res://src/view/art/soldiers.gdshader")

var palette_pair := Vector2i(0, 1)
var flashes: Dictionary[int, int] = {}
var strikes: Dictionary[int, int] = {}
var _batches: Dictionary[StringName, Batch] = {}
var _color_safe: bool = false


class Batch:
	var node: MultiMeshInstance2D
	var center: Vector2
	var count: int = 0
	var units: Array[SimUnit] = []
	var bodies: Array[SimCorpse] = []


func palettes(blue: int, red: int, color_safe: bool = false) -> void:
	palette_pair = Vector2i(blue, red)
	_color_safe = color_safe
	for batch: Batch in _batches.values():
		_apply_palette(batch.node.material as ShaderMaterial)


func reset() -> void:
	flashes.clear()
	strikes.clear()
	for batch: Batch in _batches.values():
		batch.node.visible = false
		batch.node.queue_free()
	_batches.clear()


func events(messages: Array[SimEvent], tick: int) -> void:
	for event in messages:
		if event.type == SimEvent.Type.HIT:
			flashes[event.target_id] = tick + HIT_TICKS
		if event.type in [SimEvent.Type.SWING, SimEvent.Type.FIRE]:
			strikes[event.source_id] = tick + ATTACK_TICKS
	_expire(flashes, tick)
	_expire(strikes, tick)


func render(world: SimWorld, alpha: float, shown: Rect2) -> void:
	for batch: Batch in _batches.values():
		batch.count = 0
		batch.units.clear()
		batch.bodies.clear()
	var cull := shown.grow(104.0)
	_queue_corpses(world, cull)
	for unit in world.units:
		if (
			not unit.def.has_tag(&"flyer")
			and cull.has_point(BattleSpace.unit_position(unit, alpha))
		):
			_batch(ArmySpriteCatalog.model(unit.def)).units.append(unit)
	for batch: Batch in _batches.values():
		batch.units.sort_custom(func(a: SimUnit, b: SimUnit) -> bool: return a.pos.y < b.pos.y)
		_reserve(batch.node.multimesh, batch.bodies.size() + batch.units.size())
		_draw_corpses(batch, world.tick)
		for unit in batch.units:
			if batch.count >= LIMIT:
				break
			var squad := world.get_squad(unit.squad_id)
			var facing := -1.0 if squad.facing.x < 0.0 else 1.0
			var size := 1.18 if _legacy_rider(unit.def) else 1.0
			var frame := unit_frame(unit, world.tick)
			_place(batch, BattleSpace.unit_position(unit, alpha), facing, frame, size)
		batch.node.multimesh.visible_instance_count = batch.count


func unit_frame(unit: SimUnit, tick: int) -> Color:
	var action: int = SliceRig.Pose.IDLE
	var index := ((tick + unit.id) / 4) % SliceRig.FRAMES
	var flash := flashes.has(unit.id)
	if flash:
		action = SliceRig.Pose.HIT
		index = one_shot(tick, flashes[unit.id], HIT_TICKS)
	elif strikes.has(unit.id):
		action = SliceRig.Pose.ATTACK
		index = one_shot(tick, strikes[unit.id], ATTACK_TICKS)
	elif unit.velocity.length_squared() > 28.0:
		action = SliceRig.Pose.WALK
		if unit.def.id in ArmySpriteCatalog.CAVALRY:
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
	frame.b = 1.0 if flash else 0.0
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
		_place(
			batch,
			BattleSpace.project(body.pos),
			facing,
			_frame(SliceRig.Pose.DEATH, frame, body.team),
			0.76
		)


func _batch(kind: StringName) -> Batch:
	var cached: Batch = _batches.get(kind)
	if cached != null:
		return cached
	var batch := Batch.new()
	var node := MultiMeshInstance2D.new()
	batch.node = node
	node.texture = ArmySpriteCatalog.texture(kind, false)
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("team_mask", ArmySpriteCatalog.texture(kind, true))
	_apply_palette(material)
	node.material = material
	var cell := ArmySpriteCatalog.CELL
	var foot := ArmySpriteCatalog.FOOT
	var scale := ArmySpriteCatalog.SCALE
	if not ArmySpriteCatalog.KINDS.has(kind):
		var gun := kind == &"arquebusier"
		cell = Vector2(320.0, 256.0 if gun else 384.0)
		foot = Vector2(150.0, 237.0 if gun else 365.0)
		scale = LEGACY_SCALE
	var mounted := kind in ArmySpriteCatalog.CAVALRY
	var shadow := Vector2(22.0, 5.0) if mounted else Vector2(11.0, 3.5)
	var shadow_offset := Vector2(1.0, 1.0) if mounted else Vector2(6.0, 1.0)
	material.set_shader_parameter(
		"atlas_grid", Vector2(SliceRig.FRAMES, ArmySpriteCatalog.row_count(kind))
	)
	material.set_shader_parameter("foot_uv", (foot + shadow_offset) / cell)
	material.set_shader_parameter("shadow_radii", shadow / scale / cell)
	batch.center = (cell * 0.5 - foot) * scale
	var quad := QuadMesh.new()
	quad.size = cell * scale
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_2D
	mesh.use_custom_data = true
	mesh.mesh = quad
	node.multimesh = mesh
	_batches[kind] = batch
	add_child(node)
	return batch


func _apply_palette(material: ShaderMaterial) -> void:
	var blue := Heraldry.CLOTH[palette_pair.x]
	var red := Heraldry.CLOTH[palette_pair.y]
	material.set_shader_parameter("cloth_blue", Color("0072b2") if _color_safe else blue)
	material.set_shader_parameter("trim_blue", Heraldry.TRIM[palette_pair.x])
	material.set_shader_parameter("cloth_red", Color("ef8a17") if _color_safe else red)
	material.set_shader_parameter("trim_red", Heraldry.TRIM[palette_pair.y])


static func _reserve(mesh: MultiMesh, required: int) -> void:
	var needed := mini(LIMIT, required)
	if needed > mesh.instance_count:
		mesh.instance_count = mini(LIMIT, maxi(32, maxi(needed, mesh.instance_count * 2)))


static func _place(batch: Batch, foot: Vector2, facing: float, data: Color, size: float) -> void:
	var offset := batch.center * size
	offset.x *= facing
	var transform := Transform2D(Vector2(facing * size, 0.0), Vector2(0.0, size), foot + offset)
	var mesh := batch.node.multimesh
	mesh.set_instance_transform_2d(batch.count, transform)
	mesh.set_instance_custom_data(batch.count, data)
	batch.count += 1


static func _legacy_rider(def: UnitDef) -> bool:
	return def.has_tag(&"cavalry") and not ArmySpriteCatalog.KINDS.has(def.id)


static func _expire(timers: Dictionary[int, int], tick: int) -> void:
	for id: int in timers.keys():
		if timers[id] <= tick:
			timers.erase(id)


static func _frame(action: int, frame: int, team: int) -> Color:
	return Color(float(action * SliceRig.FRAMES + frame) / 255.0, float(team != 0), 0, 0)
