class_name ArquebusGallery
extends Node2D
## Three purely decorative figures on each gallery. The landscape owns their clock, so pause,
## held frames, palette changes and replay use the same ticks as the masonry. No scene node
## holds a tower, a target or a reference to a shot between calls to sync().

const ROOT := "res://assets/art/fortress/grounded/"
const BODY := preload(ROOT + "arquebus_body.png")
const FRONT := preload(ROOT + "arquebus_parapet.png")
const SHADOW := preload(ROOT + "arquebus_shadow.png")
const ICON := preload(ROOT + "arquebus_icon.png")
const PROFILE := &"arquebus"
## Rear figure first, then the near pair. Coordinates are in the 3x Blender render.
const MARKS: Array[Vector2] = [Vector2(174, 193.5), Vector2(92, 209.4), Vector2(256, 209.4)]
const EXIT := Vector2(159, -295)
const RECOIL: Array[int] = [0, 2, 3, 4, 5]
const REST: int = 28

var soldiers: SoldierArt
var posts: Dictionary[int, Post] = {}
var _tick: int = -1
var _battle: int = -1


class Post:
	extends MultiMeshInstance2D
	var rail := Sprite2D.new()
	var direction: float = 1.0
	var fired: int = -1
	var present: bool = true
	var disabled: bool = false
	var lock_until: int = 0
	var ready_at: int = 0

	func _init() -> void:
		rail.texture = FRONT
		rail.centered = false
		rail.position = -TowerArt.FOOT * TowerArt.PIXEL_SCALE
		rail.scale = Vector2.ONE * TowerArt.PIXEL_SCALE
		rail.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(rail)
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	func dress(source: MultiMeshInstance2D) -> void:
		# Share the soldier shader, heraldry, colour-safe palette and joined texture. Nothing
		# goes in a soldier batch or its gameplay maps. Only this small buffer is ours.
		texture = source.texture
		material = source.material
		if multimesh != null:
			return
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_2D
		mesh.use_custom_data = true
		mesh.mesh = source.multimesh.mesh
		mesh.instance_count = MARKS.size()
		mesh.custom_aabb = AABB(Vector3(-100, -200, -1), Vector3(200, 220, 2))
		multimesh = mesh

	func animate(tick: int) -> void:
		if multimesh == null:
			return
		multimesh.visible_instance_count = 0 if disabled else MARKS.size()
		if disabled:
			return
		var age := tick - fired if fired >= 0 else REST
		var lead := 2 if direction > 0.0 else 1
		var middle := (
			(ArmySpriteCatalog.CELL * 0.5 - ArmySpriteCatalog.FOOT) * ArmySpriteCatalog.SCALE
		)
		for i in MARKS.size():
			var mark := MARKS[i] - TowerArt.FOOT
			if i == lead and age >= 0 and age < RECOIL.size():
				mark.x -= direction * 2.3 * sin(float(age) * PI / RECOIL.size())
			var center := mark * TowerArt.PIXEL_SCALE + Vector2(middle.x * direction, middle.y)
			var transform_at := Transform2D(0.0, Vector2(direction, 1), 0.0, center)
			multimesh.set_instance_transform_2d(i, transform_at)
			var cell := ArquebusGallery.pose(i, lead, tick, age)
			multimesh.set_instance_custom_data(i, Color(float(cell) / 255.0, 0, 0, 0))


## Only the outboard figure can play ATTACK. The partners stagger their preparation.
static func pose(index: int, lead: int, tick: int, age: int) -> int:
	var action := SliceRig.Pose.READY if index == lead else SliceRig.Pose.IDLE
	var frame := posmod(floori((tick + 11 * index) * 0.19), SliceRig.FRAMES)
	if age >= 0 and age < REST:
		var start := RECOIL.size() if index == lead else 8 + index * 3
		var end := REST if index == lead else 23
		if age < start:
			if index == lead:
				action = SliceRig.Pose.ATTACK
				frame = RECOIL[age]
			else:
				action = SliceRig.Pose.READY
		elif age < end:
			action = SliceRig.Pose.RELOAD
			frame = (age - start) * SliceRig.FRAMES / (end - start)
	return action * SliceRig.FRAMES + frame


static func launch(body: Rect2, direction: float) -> Vector2:
	var at := TowerArt.FOOT + Vector2(EXIT.x * direction, EXIT.y)
	return body.position + body.size * (at / TowerArt.CELL)


static func cast(canvas: Node2D, body: Rect2, light: Color) -> void:
	var fit := body.size / TowerArt.CELL
	var origin := body.position + (TowerArt.FOOT - TowerArt.SHADOW_FOOT) * fit
	var tone := BattleLight.SHADOW_INK * Color(light, 1.0)
	canvas.draw_texture_rect(
		SHADOW, Rect2(origin, TowerArt.SHADOW_CELL * fit), false, Color(tone, light.a)
	)


func sync(world: SimWorld) -> void:
	var siege := world.siege
	var battle := siege.get_instance_id() if siege != null else -1
	if battle != _battle or world.tick < _tick:
		for post: Post in posts.values():
			post.free()
		posts.clear()
	_battle = battle
	_tick = world.tick
	if siege == null:
		return
	for post: Post in posts.values():
		post.present = false
	var origins: Dictionary[Vector2, Post] = {}
	for entry: SiegeTower in siege.towers.values():
		_register(entry, siege, origins)
	for entry in siege.works.towers:
		_register(entry, siege, origins)
	if posts.is_empty():
		return
	# A failed shot, jam or sabotage can advance the cooldown. Only a real outgoing
	# projectile can start this animation; the one flash is still BattleFeedback's.
	for shot in siege.shots:
		if shot.look != PROFILE or shot.team != 0 or shot.kind == SiegeShot.Target.RICOCHET:
			continue
		var post: Post = origins.get(shot.origin)
		if (
			post == null
			or post.disabled
			or shot.start_tick < post.lock_until
			or shot.start_tick > _tick
		):
			continue
		if shot.start_tick > post.fired and post.ready_at > shot.start_tick:
			post.fired = shot.start_tick
			post.direction = SiegeFlightArt.launch_bearing(siege, shot)
	for key: int in posts.keys():
		var post := posts[key]
		if not post.present:
			posts.erase(key)
			post.free()
		else:
			post.animate(_tick)


func _register(entry: SiegeTower, siege: SiegeBattle, origins: Dictionary[Vector2, Post]) -> void:
	if entry.hp <= 0 or entry.profile.id != PROFILE:
		return
	var id := entry.get_instance_id()
	var post: Post = posts.get(id)
	if post == null:
		post = Post.new()
		posts[id] = post
		add_child(post)
		post.direction = TowerArt.bearing(siege.fortress, entry)
	if soldiers != null:
		post.dress(soldiers._batch(&"arquebusier").node)
	var foot := (
		FieldWorksArt.tower_foot(siege, entry)
		if entry.on_field()
		else MarchFortress.tower_foot(siege, entry.site)
	)
	var body := TowerArt.tower_body(foot, entry, TowerArt.module_width(siege, entry))
	var fit := body.size / TowerArt.CELL
	post.position = body.position + TowerArt.FOOT * fit
	post.scale = fit / TowerArt.PIXEL_SCALE
	post.present = true
	post.ready_at = entry.ready_at
	post.lock_until = entry.sabotaged_until
	var block := siege.fortress.segment(entry.section)
	post.disabled = not entry.on_field() and (block == null or block.captured)
	if post.disabled or entry.sabotaged_until > _tick or entry.ready_at <= post.fired:
		post.fired = -1
	var worn := entry.hp * 2 < entry.max_hp(siege.catalog)
	var damage := StructureDamageArt.stage(entry.hp, entry.max_hp(siege.catalog))
	var rail_damage := StructureDamageArt.texture(
		"towers/arquebus_parapet", damage, FRONT.get_size()
	)
	post.rail.texture = FRONT if rail_damage == null else rail_damage
	post.rail.modulate = Color("baa190") if worn and rail_damage == null else Color.WHITE
	origins[entry.point(siege.fortress)] = post
