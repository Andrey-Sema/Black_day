class_name FrontArt
extends RefCounted
## Campaign ground: the fortress layout, the well and difficult terrain. Weather and night are
## drawn by BattleAtmosphere; in a siege the terrain is painted by the StonewatchGround shader
## from layout_for(), which uses the same thresholds as army movement.


static func ground(canvas: Node2D, world: SimWorld) -> void:
	var front := world.front
	if front == null:
		return
	if world.siege == null:
		_open_terrain(canvas, world)
		return
	fortress_layout(canvas, world)
	if front.objective == "well":
		well(canvas, world)


## Terrain shader coordinates: (kind, x, half width or depth, half path) in projected px.
static func layout_for(terrain: String, bounds: Rect2) -> Vector4:
	var center := bounds.get_center().y * BattleSpace.DEPTH
	match terrain:
		"ford":
			return Vector4(
				1,
				Battlefront.FORD_X,
				Battlefront.FORD_HALF_WIDTH,
				Battlefront.FORD_BANK * BattleSpace.DEPTH
			)
		"port":
			return Vector4(
				2,
				Battlefront.PORT_X,
				bounds.size.y * Battlefront.PORT_DEPTH_SHARE * BattleSpace.DEPTH,
				0
			)
		"pass":
			return Vector4(
				3, Battlefront.PASS_X, center, Battlefront.PASS_HALF_WIDTH * BattleSpace.DEPTH
			)
	return Vector4.ZERO


## Difficult ground of an open battle (no siege ground shader there).
static func _open_terrain(canvas: Node2D, world: SimWorld) -> void:
	var field := BattleSpace.PROJECTION * world.bounds
	match world.front.terrain:
		"ford":
			var left := Battlefront.FORD_X - Battlefront.FORD_HALF_WIDTH
			var width := Battlefront.FORD_HALF_WIDTH * 2.0
			canvas.draw_rect(
				Rect2(left, field.position.y, width, field.size.y), Color(0.15, 0.38, 0.48, 0.64)
			)
			var half_ford := Battlefront.FORD_BANK * BattleSpace.DEPTH
			canvas.draw_rect(
				Rect2(left, field.get_center().y - half_ford, width, half_ford * 2), Color("6b7866")
			)
		"pass":
			var half := Battlefront.PASS_HALF_WIDTH * BattleSpace.DEPTH
			var margin := maxf(0, field.size.y * 0.5 - half)
			for y: float in [field.position.y, field.end.y - margin]:
				canvas.draw_rect(
					Rect2(Battlefront.PASS_X, y, field.end.x - Battlefront.PASS_X, margin),
					Color(0.34, 0.33, 0.29, 0.76)
				)
		"port":
			var bank := field.position.y + field.size.y * Battlefront.PORT_DEPTH_SHARE
			canvas.draw_rect(
				Rect2(
					Battlefront.PORT_X, bank, field.end.x - Battlefront.PORT_X, field.end.y - bank
				),
				Color(0.15, 0.38, 0.48, 0.64)
			)


## The well the defenders must keep clean, with a ring for its reach and a poison bar.
static func well(canvas: Node2D, world: SimWorld) -> void:
	var front := world.front
	var foot := BattleSpace.project(front.well_point(world))
	var share := float(front.well_taint) / float(maxi(1, front.front_rules.well_poison_ticks))
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, BattleSpace.DEPTH))
	var ring := Color(0.55, 0.85, 0.95, 0.35).lerp(Color(0.55, 0.85, 0.2, 0.55), share)
	canvas.draw_arc(Vector2.ZERO, front.front_rules.well_radius, 0.0, TAU, 48, ring, 3.0)
	canvas.draw_set_transform(Vector2.ZERO)
	var stone := Color("8d8676")
	canvas.draw_rect(Rect2(foot + Vector2(-22, -20), Vector2(44, 22)), stone)
	canvas.draw_rect(Rect2(foot + Vector2(-22, -20), Vector2(44, 22)), Color("4a4438"), false, 2.0)
	var water := Color("3d7fa0").lerp(Color("6d8a2a"), share)
	canvas.draw_rect(Rect2(foot + Vector2(-16, -24), Vector2(32, 6)), water)
	for x: float in [-20.0, 18.0]:
		canvas.draw_rect(Rect2(foot + Vector2(x, -54), Vector2(3, 34)), Color("5a3f28"))
	canvas.draw_colored_polygon(
		PackedVector2Array(
			[foot + Vector2(-28, -52), foot + Vector2(28, -52), foot + Vector2(0, -68)]
		),
		Color("7a4a2c")
	)
	if front.well_taint > 0:
		var bar := Rect2(foot + Vector2(-25, 8), Vector2(50, 5))
		canvas.draw_rect(bar, Color(0, 0, 0, 0.7))
		canvas.draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, 5)), Color("9fc03a"))


## The ground of the fortress layout: the slope of a hill, a river with its causeway, or the
## outer palisade of a double wall.
static func fortress_layout(canvas: Node2D, world: SimWorld) -> void:
	var front := world.front
	var rules := front.front_rules
	var wall := world.siege.fortress
	var top := wall.bounds.position.y
	var bottom := wall.bounds.end.y
	var gate := wall.segments[wall.gate_index].center()
	match front.layout:
		"hill":
			var steps := 6
			var depth := (rules.hill_slope - 40.0) / steps
			for k in steps:
				var x := wall.x + 40.0 + k * depth
				var shade := Color(0.36, 0.27, 0.12, 0.6 * (1.0 - float(k) / steps))
				_strip(canvas, x, x + depth, top, bottom, shade)
				var line := Color(0.24, 0.16, 0.06, 0.8 * (1.0 - float(k) / steps) + 0.15)
				var y := top
				while y < bottom:  # hachures: short strokes down the slope
					var p := BattleSpace.project(Vector2(x + depth * 0.15, y))
					canvas.draw_line(p, p + Vector2(depth * 0.7, 0), line, 3.0)
					y += 16.0
		"river":
			var water := Color(0.15, 0.38, 0.52, 0.72)
			var near := wall.x + rules.river_near
			var far := wall.x + rules.river_far
			_strip(canvas, near, far, top, gate - rules.causeway_half, water)
			_strip(canvas, near, far, gate + rules.causeway_half, bottom, water)
			_strip(
				canvas,
				near,
				far,
				gate - rules.causeway_half,
				gate + rules.causeway_half,
				Color("8a8070")
			)
			for i in 40:
				var y := lerpf(top, bottom, fposmod(i * 0.137 + world.tick * 0.0011, 1.0))
				if absf(y - gate) < rules.causeway_half:
					continue
				var p := BattleSpace.project(
					Vector2(lerpf(near + 10, far - 20, fposmod(i * 0.61, 1.0)), y)
				)
				canvas.draw_line(p, p + Vector2(14, 0), Color(0.75, 0.88, 0.95, 0.35), 1.5)
		"double":
			var x := wall.x + rules.palisade_x
			var near := x - rules.palisade_depth
			var far := x + rules.palisade_depth
			var gap := Vector2(gate - rules.causeway_half, gate + rules.causeway_half)
			for band: Vector2 in [Vector2(top, gap.x), Vector2(gap.y, bottom)]:
				_strip(canvas, near, far, band.x, band.y, Color(0.30, 0.20, 0.10, 0.85))
				var y := band.x + 6.0
				var row := 0
				while y < band.y - 4.0:  # sharpened stake heads in two staggered rows
					for column in 3:
						var stake := (
							near + (column + 0.5 + 0.5 * (row % 2)) * rules.palisade_depth * 0.6
						)
						var head := BattleSpace.project(Vector2(stake, y))
						canvas.draw_circle(head, 4.0, Color("a7865a"))
						canvas.draw_circle(head, 2.0, Color("d6b98a"))
					y += 12.0
					row += 1


## A band of ground from [param x0] to [param x1] and [param y0] to [param y1] (world px).
static func _strip(
	canvas: Node2D, x0: float, x1: float, y0: float, y1: float, color: Color
) -> void:
	var a := BattleSpace.project(Vector2(x0, y0))
	var b := BattleSpace.project(Vector2(x1, y1))
	canvas.draw_rect(Rect2(a, b - a), color)
