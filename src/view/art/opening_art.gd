class_name OpeningArt
extends RefCounted
## The opening task's mark on the field (SimWorld.opening): the reserve's circle filling up as
## squads hold it, or the escort's cart and its ring. Drawn over the fortress on every tick.


static func paint(canvas: Node2D, world: SimWorld, light: Color) -> void:
	var task := world.opening
	if task == null or task.complete or task.kind == "relief":
		return
	var foot := BattleSpace.project(task.point)
	var color := Color("d8b96a") if task.escorted and not task.blocked else Color("947d5a")
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, BattleSpace.DEPTH))
	if task.kind == "reserve":
		# A marked zone, not a stray line: a soft fill, a firm rim and the hold filling it up.
		var zone := Color("f0cc6a")
		canvas.draw_circle(Vector2.ZERO, task.radius, Color(zone, 0.2), true, -1.0, true)
		canvas.draw_arc(Vector2.ZERO, task.radius, 0.0, TAU, 64, Color(0, 0, 0, 0.45), 6.0, true)
		canvas.draw_arc(Vector2.ZERO, task.radius, 0.0, TAU, 64, zone, 3.0, true)
		var share := clampf(float(task.held) / maxf(1.0, float(task.needed)), 0.0, 1.0)
		if share > 0.0:
			var arc := -PI * 0.5 + TAU * share
			canvas.draw_arc(
				Vector2.ZERO, task.radius - 8.0, -PI * 0.5, arc, 48, Color.WHITE, 5.0, true
			)
	else:
		canvas.draw_arc(Vector2.ZERO, task.radius, 0.0, TAU, 48, Color(color, 0.58), 2.5, true)
	canvas.draw_set_transform(Vector2.ZERO)
	if task.kind == "escort":
		CitadelBuildings.paint(canvas, CitadelCourt.SUPPLY_CART, foot, 66.0, light)
	else:
		var text := UiText.t("Reserve") + ": " + UiText.t("Keep a squad in the reserve circle")
		var size := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
		var at := foot + Vector2(-size.x * 0.5, 6.0)
		SiegeView._label(canvas, at + Vector2(1.5, 1.5), text, Color(0, 0, 0, 0.85), 16)
		SiegeView._label(canvas, at, text, Color("fff1c8"), 16)
