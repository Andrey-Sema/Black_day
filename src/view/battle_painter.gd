class_name BattlePainter
extends RefCounted
## Shared soldier, body and projectile rendering for both sandbox battlefields.


static func markers(
	canvas: Node2D,
	world: SimWorld,
	selection: Selection,
	alpha: float,
	drawn: Dictionary[int, Vector2] = {}
) -> void:
	for unit in world.units:
		var pos: Vector2 = drawn.get(unit.id, BattleSpace.unit_position(unit, alpha))
		if selection.has(unit.squad_id):
			canvas.draw_set_transform(pos, 0.0, Vector2(1.0, 0.40))
			canvas.draw_arc(Vector2.ZERO, unit.def.radius + 3.0, 0.0, TAU, 16, Color("f6d481"), 1.8)
			canvas.draw_set_transform(Vector2.ZERO)
		if unit.def.has_tag(&"hero"):
			hero_mark(canvas, pos, unit.team)
		if unit.hp < unit.def.max_hp:
			var ratio := float(unit.hp) / float(unit.def.max_hp)
			var width := unit.def.radius * 1.6
			var top := pos + Vector2(-width * 0.5, -37.0)
			canvas.draw_rect(Rect2(top, Vector2(width, 3.0)), Color(0, 0, 0, 0.7))
			canvas.draw_rect(Rect2(top, Vector2(width * ratio, 3.0)), Color("99c27a"))


## Marks a hero so the player can find them in a crowd: a golden ring at the feet and a
## crowned banner above the head (blue for the player's heroes, red for enemy commanders).
static func hero_mark(canvas: Node2D, foot: Vector2, team: int) -> void:
	var gold := Color("f2c94c")
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.42))
	canvas.draw_arc(Vector2.ZERO, 19.0, 0.0, TAU, 24, Color(0, 0, 0, 0.45), 4.0)
	canvas.draw_arc(Vector2.ZERO, 19.0, 0.0, TAU, 24, gold, 2.0)
	canvas.draw_set_transform(Vector2.ZERO)
	var top := foot + Vector2(0.0, -64.0)
	var cloth := Color("2f6fb8") if team == 0 else Color("b8382f")
	canvas.draw_line(top + Vector2(0, 14), top + Vector2(0, -6), Color("3a2a1a"), 2.0)
	canvas.draw_colored_polygon(
		PackedVector2Array([top + Vector2(1, -6), top + Vector2(15, -2), top + Vector2(1, 3)]),
		cloth
	)
	var crown := PackedVector2Array(
		[
			top + Vector2(-6, -9),
			top + Vector2(-6, -15),
			top + Vector2(-3, -12),
			top + Vector2(0, -17),
			top + Vector2(3, -12),
			top + Vector2(6, -15),
			top + Vector2(6, -9),
		]
	)
	canvas.draw_colored_polygon(crown, gold)


static func projectiles(canvas: Node2D, world: SimWorld, t: float) -> void:
	for projectile in world.projectiles.active:
		var ground := projectile.position_at(t)
		var lift := Vector2(0, -projectile.height_at(t) * BattleSpace.HEIGHT)
		var head := BattleSpace.project(ground) + lift
		var prev_ground := projectile.position_at(t - 0.6)
		var prev_lift := Vector2(0, -projectile.height_at(t - 0.6) * BattleSpace.HEIGHT)
		var tail := BattleSpace.project(prev_ground) + prev_lift
		match projectile.kind:
			UnitDef.Projectile.BULLET:
				canvas.draw_line(tail, head, Color(1, 0.95, 0.7, 0.9), 1.5)
			_:
				var dir := (head - tail).normalized() * 12.0
				canvas.draw_line(head - dir, head, Color("3a2a1a"), 2.0)
