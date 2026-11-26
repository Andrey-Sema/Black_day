class_name BattlePainter
extends RefCounted
## Shared soldier, body and projectile rendering for both sandbox battlefields.

const TEAM_COLORS: Array[Color] = [Color("3d6fd1"), Color("c8402c")]
const MAX_DRAWN_CORPSES: int = 400


static func corpses(canvas: Node2D, world: SimWorld) -> void:
	var start := maxi(0, world.corpses.size() - MAX_DRAWN_CORPSES)
	for i in range(start, world.corpses.size()):
		var corpse := world.corpses[i]
		var color := TEAM_COLORS[corpse.team % TEAM_COLORS.size()].darkened(0.6)
		var p := BattleSpace.project(corpse.pos)
		canvas.draw_line(p - Vector2(5, 3), p + Vector2(5, 3), color, 2.0)
		canvas.draw_line(p - Vector2(5, -3), p + Vector2(5, -3), color, 2.0)


static func units(canvas: Node2D, world: SimWorld, selection: Selection, alpha: float) -> void:
	var order := world.units.duplicate()
	order.sort_custom(func(a: SimUnit, b: SimUnit) -> bool: return a.pos.y < b.pos.y)
	for unit: SimUnit in order:
		var pos := BattleSpace.unit_position(unit, alpha)
		var color := TEAM_COLORS[unit.team % TEAM_COLORS.size()]
		if unit.def.has_tag(&"cavalry"):
			color = color.lightened(0.25)
		canvas.draw_circle(pos, unit.def.radius, color)
		if unit.def.has_tag(&"sapper"):
			canvas.draw_rect(Rect2(pos - Vector2(3, 3), Vector2(6, 6)), Color("f2c36d"))
		var outline := Color(0, 0, 0, 0.6)
		if unit.state == SimUnit.State.BRACING:
			outline = Color.WHITE
		canvas.draw_arc(pos, unit.def.radius, 0.0, TAU, 16, outline, 1.5)
		if unit.def.is_ranged():
			var reload := 1.0 - float(unit.cooldown_ticks) / float(unit.def.attack_interval_ticks)
			canvas.draw_circle(
				pos, unit.def.radius * 0.35, Color.WHITE.lerp(Color.BLACK, 1.0 - reload)
			)
		if unit.def.has_tag(&"polearm"):
			var squad := world.get_squad(unit.squad_id)
			var tip := BattleSpace.project(
				unit.pos + squad.facing * (unit.def.radius + 16.0), unit.z
			)
			canvas.draw_line(pos, tip, Color("d9c9a3"), 2.0)
		if selection.has(unit.squad_id):
			canvas.draw_arc(pos, unit.def.radius + 4.0, 0.0, TAU, 20, Color.YELLOW, 2.0)
		if unit.hp < unit.def.max_hp:
			var ratio := float(unit.hp) / float(unit.def.max_hp)
			var bar := Vector2(unit.def.radius * 2.0, 3.0)
			var top_left := pos + Vector2(-unit.def.radius, -unit.def.radius - 7.0)
			canvas.draw_rect(Rect2(top_left, bar), Color(0, 0, 0, 0.7))
			canvas.draw_rect(Rect2(top_left, Vector2(bar.x * ratio, bar.y)), Color("6fd16a"))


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
