class_name FrontArt
extends RefCounted


static func ground(canvas: Node2D, world: SimWorld) -> void:
	var front := world.front
	if front == null:
		return
	var field := BattleSpace.PROJECTION * world.bounds
	match front.terrain:
		"ford":
			var river := Rect2(1217, field.position.y, 166, field.size.y)
			canvas.draw_rect(river, Color(0.15, 0.38, 0.48, 0.64))
			var half_ford := 80.0 * BattleSpace.DEPTH
			var ford := Rect2(1217, field.get_center().y - half_ford, 166, half_ford * 2)
			canvas.draw_rect(ford, Color("6b7866"))
		"pass":
			var margin := maxf(0, field.size.y * 0.5 - 180 * BattleSpace.DEPTH)
			for y: float in [field.position.y, field.end.y - margin]:
				canvas.draw_rect(
					Rect2(1120.0, y, field.end.x - 1120.0, margin), Color(0.34, 0.33, 0.29, 0.76)
				)
		"port":
			var bank := field.position.y + field.size.y * 0.73
			canvas.draw_rect(
				Rect2(1150, bank, field.end.x - 1150.0, field.end.y - bank),
				Color(0.15, 0.38, 0.48, 0.64)
			)
	if world.siege != null:
		fortress_layout(canvas, world)
	if front.objective == "well" and world.siege != null:
		well(canvas, world)
	match front.weather:
		"winter":
			if world.siege == null:
				canvas.draw_rect(field, Color(0.81, 0.88, 0.93, 0.32))
		"night":
			if world.siege == null:
				canvas.draw_rect(field, Color(0.09, 0.14, 0.30, 0.47))
		"fog":
			if world.siege == null:
				canvas.draw_rect(field, Color(0.68, 0.72, 0.68, 0.26))
		"rain":
			if world.siege == null:
				canvas.draw_rect(field, Color(0.27, 0.41, 0.48, 0.26))
			for i in 61:
				var p := Vector2(
					fmod(i * 233.0, field.size.x), fmod(i * 97.0 + world.tick * 12, field.size.y)
				)
				canvas.draw_line(p, p + Vector2(-7, 15), Color(0.69, 0.82, 0.85, 0.43), 1.0)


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
				var shade := Color(0.24, 0.2, 0.12, 0.22 * (1.0 - float(k) / steps))
				_strip(canvas, x, x + depth, top, bottom, shade)
				var line_top := BattleSpace.project(Vector2(x, top))
				var line_bottom := BattleSpace.project(Vector2(x, bottom))
				canvas.draw_line(line_top, line_bottom, Color(0.35, 0.27, 0.15, 0.35), 2.0)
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
			var y := top
			while y < bottom:
				if absf(y - gate) > rules.causeway_half:
					var foot := BattleSpace.project(Vector2(x, y))
					canvas.draw_rect(
						Rect2(foot + Vector2(-3, -24), Vector2(6, 24)), Color("6b4a2b")
					)
					canvas.draw_colored_polygon(
						PackedVector2Array(
							[
								foot + Vector2(-3, -24),
								foot + Vector2(3, -24),
								foot + Vector2(0, -31)
							]
						),
						Color("8a6a45")
					)
				y += 14.0
			var rail_top := BattleSpace.project(Vector2(x, top)) + Vector2(0, -14)
			var rail_gate := (
				BattleSpace.project(Vector2(x, gate - rules.causeway_half)) + Vector2(0, -14)
			)
			canvas.draw_line(rail_top, rail_gate, Color("4f3720"), 3.0)
			var rail_back := (
				BattleSpace.project(Vector2(x, gate + rules.causeway_half)) + Vector2(0, -14)
			)
			var rail_bottom := BattleSpace.project(Vector2(x, bottom)) + Vector2(0, -14)
			canvas.draw_line(rail_back, rail_bottom, Color("4f3720"), 3.0)


## A band of ground from [param x0] to [param x1] and [param y0] to [param y1] (world px).
static func _strip(
	canvas: Node2D, x0: float, x1: float, y0: float, y1: float, color: Color
) -> void:
	var a := BattleSpace.project(Vector2(x0, y0))
	var b := BattleSpace.project(Vector2(x1, y1))
	canvas.draw_rect(Rect2(a, b - a), color)
