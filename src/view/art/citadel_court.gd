class_name CitadelCourt
extends RefCounted
## Permanent service buildings use the same projected court origin as the buyable upgrades.

const ROOT := "res://assets/art/fortress/citadel/"
const STABLE := preload(ROOT + "stable.png")
const BAKEHOUSE := preload(ROOT + "bakehouse.png")
const SUPPLY_CART := preload(ROOT + "supply_cart.png")
const WELL := preload(ROOT + "well.png")
const GARDEN := preload("res://assets/art/terrain/landscape/garden.png")
const WELL_WIDTH: float = 64.0
## The well's glint, sin(tick * 0.11), and the chimney's puffs (tick * 0.011) as CanvasLoops:
## a pose every two ticks.
const WELL_PERIOD: float = TAU / 0.11
const WELL_FRAMES: int = 29
const SMOKE_PERIOD: float = 1.0 / 0.011
const SMOKE_FRAMES: int = 45

const STABLE_FOOT := Vector2(227, -139)
const CART_FOOT := Vector2(146, -65)
const WELL_FOOT := Vector2(132, 137)
const BAKEHOUSE_FOOT := Vector2(222, 210)
const STABLE_WIDTH: float = 151.0
const CART_WIDTH: float = 91.0
const BAKEHOUSE_WIDTH: float = 110.0

## Courtyard material masks, relative to the keep. The two aprons join a service lane and
## the main road. Keep their front edges behind the formation space.
const SURFACES: Array[Rect2] = [
	Rect2(91, -166, 232, 122),
	Rect2(85, 91, 224, 139),
	Rect2(193, -86, 43, 227),
	Rect2(61, -19, 625, 38),
	Rect2(-234, -214, 429, 16),
	Rect2(178, -213, 19, 58),
	Rect2(-176, 243, 389, 15),
	Rect2(188, 219, 24, 34),
]

static var _smoke := _smoke_stamp()


static func paving_masks(ring := false) -> PackedVector4Array:
	var result := PackedVector4Array()
	for i in SURFACES.size():
		var rect := SURFACES[i]
		if ring and i == 3:
			# The apron ends at the court. The gate passages have their own aligned roads.
			rect.size.x -= 100.0
		var center := rect.get_center()
		result.append(Vector4(center.x, center.y, rect.size.x * 0.5, rect.size.y * 0.5))
	return result


## Image bounds around a common anchor at the front edge of the foundation.
static func footprint(sprite: Texture2D, foot: Vector2, width: float) -> Rect2:
	var size := sprite.get_size() * (width / sprite.get_width())
	return Rect2(foot - size * Vector2(0.5, 0.98), size)


static func paint(canvas: Node2D, world: SimWorld, heraldry: int, light: Color) -> void:
	var court := CitadelBuildings.court_point(world.siege)
	var stable := court + STABLE_FOOT
	var cart := court + CART_FOOT
	var bakehouse := court + BAKEHOUSE_FOOT
	var objective := world.front != null and world.front.objective == "well"
	canvas.draw_texture_rect(
		GARDEN, Rect2(court + Vector2(-117, 77), Vector2(152, 65)), false, Color(light, 0.93)
	)
	_stand(canvas, STABLE, stable, STABLE_WIDTH, light)
	_stand(canvas, SUPPLY_CART, cart, CART_WIDTH, light)
	MarchFortress.pennon(canvas, court + Vector2(269, -69), world.tick, heraldry, 2, light)
	if not objective:
		well(canvas, BattleSpace.project(CampaignDeployment.well_point(world)), world.tick, light)
	var body := _stand(canvas, BAKEHOUSE, bakehouse, BAKEHOUSE_WIDTH, light)
	var chimney := body.position + body.size * Vector2(0.77, 0.044)
	paint_chimney_smoke(canvas, chimney, world.tick)


static func well(canvas: Node2D, foot: Vector2, tick: int, light: Color, taint := 0.0) -> void:
	var body := _stand(canvas, WELL, foot, WELL_WIDTH, light)
	var water := body.position + body.size * Vector2(0.60, 0.682)
	var glint := Color("9fc6b8").lerp(Color("a4af40"), taint)
	var pose := func(at: float) -> void:
		var pulse := 0.5 + 0.5 * sin(at * 0.11)
		canvas.draw_line(
			water + Vector2(pulse * 2.0, pulse * 0.8),
			water + Vector2(6.0 + pulse * 2.0, pulse * 0.8),
			Color(glint, 0.24 + 0.22 * pulse + 0.30 * taint),
			1.0,
			true
		)
	CanvasLoop.paint(canvas, tick, WELL_PERIOD, WELL_FRAMES, pose)


static func _stand(
	canvas: Node2D, sprite: Texture2D, foot: Vector2, width: float, light: Color
) -> Rect2:
	var body := footprint(sprite, foot, width)
	var height := body.size.y
	var half := width * 0.46
	var base := foot - Vector2(0, height * 0.055)
	var drift := Vector2(height * 0.52, height * 0.17)
	var left := base - Vector2(half, height * 0.18)
	var right := base + Vector2(half, 0)
	var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
	var near := Color(ink, 0.34 * light.a)
	var far := Color(ink, 0.0)
	canvas.draw_polygon(
		PackedVector2Array([left, right, right + drift, left + drift]),
		PackedColorArray([near, near, far, far])
	)
	var contact := Rect2(foot - Vector2(half, 5.0), Vector2(half * 2.0, 7.0))
	canvas.draw_texture_rect(_smoke, contact, false, Color(ink, 0.47 * light.a))
	canvas.draw_texture_rect(sprite, body, false, Color(light, 1.0))
	return body


static func paint_chimney_smoke(canvas: Node2D, chimney: Vector2, tick: float, size := 1.0) -> void:
	var pose := func(at: float) -> void: _smoke_pose(canvas, chimney, at, size)
	CanvasLoop.paint(canvas, tick, SMOKE_PERIOD, SMOKE_FRAMES, pose)


static func _smoke_pose(canvas: Node2D, chimney: Vector2, tick: float, size: float) -> void:
	for i in 6:
		var age := fposmod(tick * 0.011 + float(i) / 6.0, 1.0)
		var drift := Vector2(32.0 * age * age + sin(age * 7.0 + i) * age * 9.0, -55.0 * age)
		var at := chimney + drift * size
		var span := Vector2(5.0 + 19.0 * age, 5.0 + 16.0 * age) * size
		var alpha := smoothstep(0.0, 0.12, age) * pow(1.0 - age, 1.25) * 0.64 * size
		canvas.draw_texture_rect(
			_smoke, Rect2(at - span * 0.5, span), false, Color(0.77, 0.75, 0.69, alpha)
		)


static func _smoke_stamp() -> GradientTexture2D:
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.36, 1.0])
	fade.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.70), Color(1, 1, 1, 0)])
	var stamp := GradientTexture2D.new()
	stamp.gradient = fade
	stamp.width = 32
	stamp.height = 32
	stamp.fill = GradientTexture2D.FILL_RADIAL
	stamp.fill_from = Vector2(0.5, 0.5)
	stamp.fill_to = Vector2(1.0, 0.5)
	return stamp
