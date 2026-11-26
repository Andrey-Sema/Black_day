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
			var ford := Rect2(1217, field.get_center().y - 40, 166, 80)
			canvas.draw_rect(ford, Color("6b7866"))
		"pass":
			for y: float in [field.position.y, field.end.y - 70.0]:
				canvas.draw_rect(
					Rect2(1120.0, y, field.end.x - 1120.0, 70.0), Color(0.34, 0.33, 0.29, 0.76)
				)
		"port":
			var bank := field.position.y + field.size.y * 0.73
			canvas.draw_rect(
				Rect2(1150, bank, field.end.x - 1150.0, field.end.y - bank),
				Color(0.15, 0.38, 0.48, 0.64)
			)
	match front.weather:
		"winter":
			canvas.draw_rect(field, Color(0.81, 0.88, 0.93, 0.32))
		"night":
			canvas.draw_rect(field, Color(0.09, 0.14, 0.30, 0.47))
		"fog":
			canvas.draw_rect(field, Color(0.68, 0.72, 0.68, 0.26))
		"rain":
			canvas.draw_rect(field, Color(0.27, 0.41, 0.48, 0.26))
			for i in 61:
				var p := Vector2(i * 233 % 3200, (i * 97 + world.tick * 12) % 320)
				canvas.draw_line(p, p + Vector2(-7, 15), Color(0.69, 0.82, 0.85, 0.43), 1.0)


static func flyer(
	canvas: Node2D, unit: SimUnit, direction: float, alpha: float, time: float
) -> void:
	var size := 2.25 if unit.def.id == &"dragon" else (1.45 if unit.def.id == &"wyvern" else 0.85)
	var color := Color("a9372b") if unit.def.id == &"dragon" else Color("77624d")
	var foot := BattleSpace.unit_position(unit, alpha)
	var lift := (28.0 + sin(time * 0.19 + unit.id) * 8.0) * size
	var p := foot - Vector2(0, lift)
	var wing := (13.0 + sin(time * 0.36 + unit.id) * 11.0) * size
	canvas.draw_set_transform(foot, 0.0, Vector2(size, size * 0.39))
	canvas.draw_circle(Vector2.ZERO, 10, Color(0.1, 0.1, 0.09, 0.29))
	canvas.draw_set_transform(p, 0.0, Vector2(direction * size, size))
	canvas.draw_colored_polygon(
		PackedVector2Array([Vector2(-16, 0), Vector2(-21, -wing), Vector2(-7, -8), Vector2(3, -3)]),
		color.darkened(0.40)
	)
	canvas.draw_colored_polygon(
		PackedVector2Array(
			[
				Vector2(-24, 5),
				Vector2(-12, -wing),
				Vector2(5, -7),
				Vector2(15, -1),
				Vector2(3, 6),
				Vector2(-8, 7)
			]
		),
		color
	)
	canvas.draw_line(Vector2(-20, 4), Vector2(-31, 11), color.darkened(0.25), 3)
	canvas.draw_circle(Vector2(11, -1), 2.0, Color("f8d49f"))
	canvas.draw_set_transform(Vector2.ZERO)
