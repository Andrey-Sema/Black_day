class_name BattleLandscape
extends RefCounted

const PATH: String = "res://assets/art/terrain/"

## The pictures of a field without a castle, 60 MB in memory: loaded for the first such battle
## and let go of when a castle is drawn again.
static var _field: Dictionary[String, Texture2D] = {}


static func paint_scene(
	canvas: Node2D,
	camera: Rect2,
	world: SimWorld,
	palette: Vector2i,
	plots: Array[CitadelBuildings.Plot],
	masonry: int,
	store_rank: int = 1
) -> void:
	paint_ground(canvas, camera, world)
	paint_masonry(canvas, world, palette, plots, masonry)
	paint_live(canvas, world, store_rank)


## The sky of an open field and the ground under the fortress (LandscapeLayer: every tick).
static func paint_ground(canvas: Node2D, camera: Rect2, world: SimWorld) -> void:
	if world.siege == null:
		paint(canvas, camera, world.bounds)
	elif not _field.is_empty():
		_field.clear()
	FrontArt.ground(canvas, world)


## The court and the fortress (LandscapeLayer: when the fortress changes, SiegeView).
static func paint_masonry(
	canvas: Node2D,
	world: SimWorld,
	palette: Vector2i,
	plots: Array[CitadelBuildings.Plot],
	masonry: int
) -> void:
	if world.siege == null:
		return
	var frozen := world.front != null and world.front.weather == "winter"
	var light := BattleLight.at(world.front)
	SiegeView.masonry_works(canvas, world, palette, frozen, light, plots, masonry)


## What moves over the fortress from tick to tick (LandscapeLayer: every tick, SiegeView).
static func paint_live(
	canvas: Node2D,
	world: SimWorld,
	store_rank: int = 1,
	camp_kit: CampFactionArt.Kit = CampFactionArt.Kit.LEGACY
) -> void:
	if world.siege != null:
		SiegeView.live_works(canvas, world, BattleLight.at(world.front), store_rank, camp_kit)


static func paint(canvas: Node2D, camera: Rect2, bounds: Rect2) -> void:
	var field := BattleSpace.PROJECTION * bounds
	var sky := camera.grow(70.0)
	canvas.draw_texture_rect(_picture("sky"), sky, false)
	var horizon := sky
	horizon.end.y = field.position.y + 65.0
	horizon.size.y = maxf(120.0, horizon.size.y)
	_layer(canvas, _picture("far"), horizon, camera.position.x * 0.19)
	horizon.end.y = field.position.y + 82.0
	_layer(canvas, _picture("near"), horizon, camera.position.x * 0.38)
	canvas.draw_rect(
		Rect2(field.position, Vector2(field.size.x, sky.end.y - field.position.y)), Color("343c31")
	)
	canvas.draw_texture_rect(_picture("earth"), field, true)
	canvas.draw_line(
		Vector2(field.position.x, field.position.y),
		Vector2(field.end.x, field.position.y),
		Color("7b7651"),
		2.0
	)
	var apron := Rect2(Vector2(field.position.x, field.end.y), Vector2(field.size.x, 46.0))
	canvas.draw_texture_rect(_picture("masonry"), apron, true, Color(0.52, 0.51, 0.44, 0.65))


static func _layer(canvas: Node2D, texture: Texture2D, rect: Rect2, offset: float) -> void:
	var width := maxf(rect.size.x, rect.size.y * 3.55)
	var start := rect.position.x - fposmod(offset, width)
	for i in 2:
		var position := Vector2(start + i * width, rect.position.y)
		canvas.draw_texture_rect(texture, Rect2(position, Vector2(width, rect.size.y)), false)


static func _picture(name: String) -> Texture2D:
	if not _field.has(name):
		_field[name] = load(PATH + name + ".png") as Texture2D
	return _field[name]
