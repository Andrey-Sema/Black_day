class_name SoldierArt
extends Node2D

const SCALE: float = 0.27
const LIMIT: int = 1400
const CORPSES: int = 160
const SHADER := preload("res://src/view/art/soldiers.gdshader")

var palette_pair := Vector2i(0, 1)
var flashes: Dictionary[int, int] = {}
var strikes: Dictionary[int, int] = {}
var _batches: Array[MultiMeshInstance2D] = []
var _feet: Array[Vector2] = [Vector2(150, 365), Vector2(150, 237)]
var _sizes: Array[Vector2] = [Vector2(320, 384), Vector2(320, 256)]
var _items: Array[Array] = [[], []]


func _ready() -> void:
	for i in SliceRig.KINDS.size():
		var kind := SliceRig.KINDS[i]
		var node := MultiMeshInstance2D.new()
		var path := SliceRig.ROOT + kind
		node.texture = load(path + "_atlas.png") as Texture2D
		node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter("team_mask", load(path + "_atlas_mask.png"))
		node.material = material
		var quad := QuadMesh.new()
		quad.size = _sizes[i] * SCALE
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_2D
		mesh.use_custom_data = true
		mesh.mesh = quad
		mesh.instance_count = LIMIT
		mesh.visible_instance_count = 0
		node.multimesh = mesh
		_batches.append(node)
		add_child(node)
	palettes(0, 1)


func palettes(blue: int, red: int, color_safe: bool = false) -> void:
	palette_pair = Vector2i(blue, red)
	for batch in _batches:
		var material := batch.material as ShaderMaterial
		material.set_shader_parameter(
			"cloth_blue", Color("0072b2") if color_safe else Heraldry.CLOTH[blue]
		)
		material.set_shader_parameter("trim_blue", Heraldry.TRIM[blue])
		material.set_shader_parameter(
			"cloth_red", Color("ef8a17") if color_safe else Heraldry.CLOTH[red]
		)
		material.set_shader_parameter("trim_red", Heraldry.TRIM[red])


func reset() -> void:
	flashes.clear()
	strikes.clear()


func events(messages: Array[SimEvent], tick: int) -> void:
	for event in messages:
		if event.type == SimEvent.Type.HIT:
			flashes[event.target_id] = tick + 6
		if event.type in [SimEvent.Type.SWING, SimEvent.Type.FIRE]:
			strikes[event.source_id] = tick + 8
	for id: int in flashes.keys():
		if flashes[id] <= tick:
			flashes.erase(id)
	for id: int in strikes.keys():
		if strikes[id] <= tick:
			strikes.erase(id)


func render(world: SimWorld, alpha: float, shown: Rect2) -> void:
	_items[0].clear()
	_items[1].clear()
	var count: Array[int] = [0, 0]
	var cull := shown.grow(104.0)
	for i in range(maxi(0, world.corpses.size() - CORPSES), world.corpses.size()):
		var body := world.corpses[i]
		if body.def.has_tag(&"flyer"):
			continue
		var point := BattleSpace.project(body.pos)
		if cull.has_point(point):
			var model := _model(body.def)
			var frame := mini(SliceRig.FRAMES - 1, (world.tick - body.tick) / 2)
			_place(
				model, count[model], point, 1.0, _frame(SliceRig.Pose.DEATH, frame, body.team), 0.76
			)
			count[model] += 1
	for unit in world.units:
		if (
			not unit.def.has_tag(&"flyer")
			and cull.has_point(BattleSpace.unit_position(unit, alpha))
		):
			_items[_model(unit.def)].append(unit)
	for model in _batches.size():
		var visible_units: Array = _items[model]
		visible_units.sort_custom(func(a: SimUnit, b: SimUnit) -> bool: return a.pos.y < b.pos.y)
		for unit: SimUnit in visible_units:
			if count[model] >= LIMIT:
				break
			var squad := world.get_squad(unit.squad_id)
			var direction := -1.0 if squad.facing.x < 0.0 else 1.0
			var frame := _unit_frame(unit, world.tick)
			var size := 1.18 if unit.def.has_tag(&"cavalry") else 1.0
			_place(
				model, count[model], BattleSpace.unit_position(unit, alpha), direction, frame, size
			)
			count[model] += 1
		_batches[model].multimesh.visible_instance_count = count[model]


func _unit_frame(unit: SimUnit, tick: int) -> Color:
	var action := SliceRig.Pose.IDLE
	var index := ((tick + unit.id) / 3) % SliceRig.FRAMES
	var flash := flashes.has(unit.id)
	if flash:
		action = SliceRig.Pose.HIT
		index = clampi(6 + tick - flashes[unit.id], 0, SliceRig.FRAMES - 1)
	elif strikes.has(unit.id):
		action = SliceRig.Pose.ATTACK
		index = clampi(8 + tick - strikes[unit.id], 0, SliceRig.FRAMES - 1)
	elif unit.velocity.length_squared() > 28.0:
		action = SliceRig.Pose.WALK
	elif unit.state == SimUnit.State.BRACING:
		action = SliceRig.Pose.READY
		index = 0
	elif unit.def.is_ranged() and unit.cooldown_ticks > 0:
		action = SliceRig.Pose.RELOAD
	elif unit.state == SimUnit.State.ATTACKING:
		action = SliceRig.Pose.READY
	var frame := _frame(action, index, unit.team)
	frame.b = 1.0 if flash else 0.0
	frame.a = 1.0 if unit.def.tier == 5 else 0.0
	return frame


func _place(
	model: int, index: int, foot: Vector2, facing: float, data: Color, scale_factor: float
) -> void:
	var mesh := _batches[model].multimesh
	var offset := (_sizes[model] * 0.5 - _feet[model]) * SCALE * scale_factor
	offset.x *= facing
	var transform := Transform2D(
		Vector2(facing * scale_factor, 0.0), Vector2(0.0, scale_factor), foot + offset
	)
	mesh.set_instance_transform_2d(index, transform)
	mesh.set_instance_custom_data(index, data)


static func _model(def: UnitDef) -> int:
	return int(def.is_ranged())


static func _frame(action: int, frame: int, team: int) -> Color:
	return Color(float(action * SliceRig.FRAMES + frame) / 255.0, float(team != 0), 0, 0)
