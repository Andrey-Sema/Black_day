class_name BattlePainter
extends RefCounted
## Shared soldier, body and projectile rendering for both sandbox battlefields.

const RING := Color("f6d481")
const BAR_BACK := Color(0, 0, 0, 0.7)
const BAR := Color("99c27a")
## Markers reach this far around a soldier's foot (the footprint of a rider is the widest).
const MARKER_REACH: float = 64.0

## Health bars over hurt soldiers (GameOptions.battle_bars).
static var bars: bool = true


## Selection marks, hero rings and health bars, from the marks of [param snapshot] (taken
## once per tick). With a non-empty [param shown] (the visible part of the canvas) soldiers
## outside it are skipped: most of a big battle is off screen.
static func markers(
	canvas: Node2D,
	snapshot: BattleSnapshot,
	selection: Selection,
	alpha: float,
	drawn: Dictionary[int, Vector2] = {},
	shown: Rect2 = Rect2()
) -> void:
	var cull := shown.has_area()
	var area := shown.grow(MARKER_REACH)
	if snapshot.indexed_marks and selection.is_empty():
		for i in snapshot.unselected_marks:
			_marker(canvas, snapshot, i, false, alpha, drawn, cull, area)
		return
	for i in snapshot.ids.size():
		var kind := snapshot.kinds[i]
		var marked := selection.has(snapshot.squads[i])
		if not marked and snapshot.health[i] >= 1.0 and (kind & BattleSnapshot.HERO) == 0:
			continue
		_marker(canvas, snapshot, i, marked, alpha, drawn, cull, area)


static func _marker(
	canvas: Node2D,
	snapshot: BattleSnapshot,
	i: int,
	marked: bool,
	alpha: float,
	drawn: Dictionary[int, Vector2],
	cull: bool,
	area: Rect2
) -> void:
	var kind := snapshot.kinds[i]
	var id := snapshot.ids[i]
	var pos: Vector2
	if drawn.has(id):
		pos = drawn[id]
	else:
		pos = snapshot.mark_position(i, alpha)
	if cull and not area.has_point(pos):
		return
	if marked:
		if kind & BattleSnapshot.FLYER:
			canvas.draw_set_transform(pos, 0.0, Vector2(1.0, 0.4))
			canvas.draw_arc(Vector2.ZERO, snapshot.radii[i] + 3.0, 0.0, TAU, 16, RING, 1.8)
			canvas.draw_set_transform(Vector2.ZERO)
		else:
			var footprint := TacticalGrid.footprint(
				pos, kind & BattleSnapshot.CAVALRY != 0, snapshot.facings[i]
			)
			TacticalGrid.highlight(canvas, footprint)
	if kind & BattleSnapshot.HERO:
		hero_mark(canvas, pos)
	var ratio := snapshot.health[i]
	if bars and ratio < 1.0:
		var width := snapshot.radii[i] * 1.6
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


## The first [param count] of [param arrows] (BattleSnapshot's copies) at time [param t]; only
## those whose head is in [param area] (canvas px; the whole field when it has no area).
static func projectiles(
	canvas: Node2D, arrows: Array[SimProjectile], count: int, t: float, area := Rect2()
) -> void:
	var cull := area.has_area()
	for i in count:
		var projectile := arrows[i]
		var head := arrow_point(projectile, t)
		if cull and not area.has_point(head):
			continue
		var tail := arrow_point(projectile, t - 0.6)
		ProjectileArt.draw(
			canvas, ProjectileArt.unit_look(projectile.shooter_def), head, head - tail
		)


## Where [param projectile] is on the canvas at time [param t], its height included.
static func arrow_point(projectile: SimProjectile, t: float) -> Vector2:
	var lift := Vector2(0, -projectile.height_at(t) * BattleSpace.HEIGHT)
	return BattleSpace.project(projectile.position_at(t)) + lift
