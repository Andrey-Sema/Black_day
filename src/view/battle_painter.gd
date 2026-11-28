class_name BattlePainter
extends RefCounted
## Shared soldier, body and projectile rendering for both sandbox battlefields.

const RING := Color("f6d481")
const BAR_BACK := Color(0, 0, 0, 0.7)
const BAR := Color("99c27a")
## Markers reach this far around a soldier's foot (the footprint of a rider is the widest).
const MARKER_REACH: float = 64.0


## Selection marks, hero rings and health bars. With a non-empty [param shown] (the visible
## part of the canvas) soldiers outside it are skipped: most of a big battle is off screen.
static func markers(
	canvas: Node2D,
	world: SimWorld,
	selection: Selection,
	alpha: float,
	drawn: Dictionary[int, Vector2] = {},
	shown: Rect2 = Rect2()
) -> void:
	var cull := shown.has_area()
	var area := shown.grow(MARKER_REACH)
	for unit in world.units:
		var pos: Vector2
		if drawn.has(unit.id):
			pos = drawn[unit.id]
		else:
			pos = BattleSpace.unit_position(unit, alpha)
		if cull and not area.has_point(pos):
			continue
		if selection.has(unit.squad_id):
			if unit.def.has_tag(&"flyer"):
				canvas.draw_set_transform(pos, 0.0, Vector2(1.0, 0.4))
				canvas.draw_arc(Vector2.ZERO, unit.def.radius + 3.0, 0.0, TAU, 16, RING, 1.8)
				canvas.draw_set_transform(Vector2.ZERO)
			else:
				var squad := world.get_squad(unit.squad_id)
				var footprint := TacticalGrid.footprint(
					pos, unit.def.has_tag(&"cavalry"), squad.facing
				)
				TacticalGrid.highlight(canvas, footprint)
		if unit.def.has_tag(&"hero"):
			hero_mark(canvas, pos)
		if unit.hp < unit.def.max_hp:
			var ratio := float(unit.hp) / float(unit.def.max_hp)
			var width := unit.def.radius * 1.6
			var top := pos + Vector2(-width * 0.5, -37.0)
			canvas.draw_rect(Rect2(top, Vector2(width, 3.0)), BAR_BACK)
			canvas.draw_rect(Rect2(top, Vector2(width * ratio, 3.0)), BAR)


## Marks a hero, on either side, with a golden ring at the feet so the player can find them in
## a crowd. Heroes of the controlled side also carry a crowned shield (HeroMarker, drawn by
## BattleFeedback) that stays readable at the overview zoom.
static func hero_mark(canvas: Node2D, foot: Vector2) -> void:
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.42))
	canvas.draw_arc(Vector2.ZERO, 19.0, 0.0, TAU, 24, Color(0, 0, 0, 0.45), 4.0)
	canvas.draw_arc(Vector2.ZERO, 19.0, 0.0, TAU, 24, HeroMarker.GOLD, 2.0)
	canvas.draw_set_transform(Vector2.ZERO)


static func projectiles(canvas: Node2D, world: SimWorld, t: float) -> void:
	for projectile in world.projectiles.active:
		var ground := projectile.position_at(t)
		var lift := Vector2(0, -projectile.height_at(t) * BattleSpace.HEIGHT)
		var head := BattleSpace.project(ground) + lift
		var prev_ground := projectile.position_at(t - 0.6)
		var prev_lift := Vector2(0, -projectile.height_at(t - 0.6) * BattleSpace.HEIGHT)
		var tail := BattleSpace.project(prev_ground) + prev_lift
		var velocity := head - tail
		if velocity.is_zero_approx():
			velocity = BattleSpace.project(projectile.target - projectile.origin)
		var kind := SiegeShot.for_unit(projectile.shooter_def)
		if kind == SiegeShot.Payload.BULLET:
			var trace := Color(1, 0.91, 0.66, 0.51)
			canvas.draw_line(head - velocity.limit_length(22.0), head, trace, 1.1, true)
		ProjectileArt.paint(canvas, kind, head, velocity, t - projectile.launch_tick)
