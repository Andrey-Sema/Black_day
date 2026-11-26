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
