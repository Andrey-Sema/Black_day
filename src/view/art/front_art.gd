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
