class_name SiegeFlightArt
extends RefCounted
## Keeps forecast marks on the impact point and trails in the air.

const THREAT := Color("e6a961")
const DUST := Color("5d5040")


static func flight(shot: SiegeShot, time: float, muzzle := Vector2.ZERO) -> Vector2:
	var progress := shot.progress(time)
	var ground := shot.origin.lerp(shot.point, progress)
	var peak := 125.0 if shot.lob else 14.0
	var height := 4.0 * progress * (1.0 - progress) * peak
	if shot.team == 0 and shot.kind != SiegeShot.Target.RICOCHET:
		height += (1.0 - progress) * shot.elevation
	elif shot.team == 1 and shot.kind != SiegeShot.Target.RICOCHET and (shot.lob or shot.bounces):
		height += (1.0 - progress) * (29.0 if shot.lob else 14.0)
	return BattleSpace.project(ground, height) + muzzle * (1.0 - progress)


## A west and an east gun can share the same y. Identify the curtain from the actual
## trajectory origin, then match the type, not a y-only key or the last selected tower.
static func muzzle_offset(siege: SiegeBattle, shot: SiegeShot) -> Vector2:
	if shot.team != 0 or shot.kind == SiegeShot.Target.RICOCHET:
		return Vector2.ZERO
	var kind := TowerArt.kind_for(shot.look)
	if kind not in [TowerArt.Kind.GUN, TowerArt.Kind.BOLT]:
		return Vector2.ZERO
	var wall := siege.fortress
	var block := SiegeView.curtain_at(wall, shot.origin)
	var entry: SiegeTower
	var foot: Vector2
	var direction := launch_bearing(siege, shot)
	if block == null or not is_equal_approx(shot.origin.x, wall.center(block).x):
		entry = siege.works.tower_at(shot.origin, 0.0)
	else:
		entry = siege.towers.get(WallTowerWorks.site_for(wall, block, roundi(shot.origin.y)))
	if entry == null or entry.profile.id != shot.look:
		return Vector2.ZERO
	foot = (
		FieldWorksArt.tower_foot(siege, entry)
		if entry.on_field()
		else MarchFortress.tower_foot(siege, entry.site)
	)
	var width := TowerArt.module_width(siege, entry)
	var model := TowerArt.own_picture(shot.look)
	var layered := FortressArtillery.index(entry)
	var mouth: Vector2
	if layered >= 0:
		if entry.profile.id == &"mortar" and not entry.sector():
			direction = TowerArt.bearing(wall, entry)
		mouth = FortressArtillery.launch(foot, layered, width, direction)
	elif shot.look == ArquebusGallery.PROFILE:
		mouth = ArquebusGallery.launch(TowerArt.tower_body(foot, entry, width), direction)
	elif model != null:
		var body := TowerArt.artillery_body(foot, shot.look, model, width)
		mouth = TowerWeaponArt.launch(shot.look, body, foot.x, direction)
	else:
		var body := TowerArt.atlas_body(foot, kind, TowerArt.scale_for(entry), width)
		if shot.look == &"crossbow":
			mouth = DefenseTowerDress.bolt_tip(body, TowerArt.scale_for(entry), foot.x, direction)
		else:
			var tip := TowerArt.GUN_EXIT if kind == TowerArt.Kind.GUN else TowerArt.BOLT_EXIT
			mouth = BattleSpace.facing_x(body.position + body.size * tip, foot.x, direction)
	return mouth - flight(shot, shot.start_tick)


static func launch_bearing(siege: SiegeBattle, shot: SiegeShot) -> float:
	if shot.weapon_side != 0.0:
		return shot.weapon_side
	if shot.look == ArquebusGallery.PROFILE and not is_equal_approx(shot.point.x, shot.origin.x):
		return signf(shot.point.x - shot.origin.x)
	var wall := siege.fortress
	if is_equal_approx(shot.origin.x, wall.x):
		return 1.0
	if wall.ring != null and is_equal_approx(shot.origin.x, wall.ring.rear_x):
		return -1.0
	return -1.0 if shot.point.x < shot.origin.x else 1.0


static func cue_alpha(shot: SiegeShot, time: float, team: int) -> float:
	if shot.team == team or not (shot.lob or shot.bounces):
		return 0.0
	if time < shot.start_tick or time >= shot.hit_tick:
		return 0.0
	return 0.24 + 0.62 * smoothstep(0.03, 0.94, shot.progress(time))


## [param shots] and their [param muzzles] (muzzle_offset) as BattleSnapshot copied them.
static func paint(
	canvas: Node2D, shots: Array[SiegeShot], muzzles: PackedVector2Array, time: float, team: int
) -> void:
	for i in shots.size():
		var shot := shots[i]
		var opacity := cue_alpha(shot, time, team)
		if opacity > 0.0:
			_cue(canvas, shot, opacity)
		var muzzle := muzzles[i]
		var point := flight(shot, time, muzzle)
		var look := ProjectileArt.siege_look(shot.look)
		if shot.lob or shot.bounces:
			_trail(canvas, shot, time, muzzle)
		if not look.is_empty():
			var direction := point - flight(shot, time - 0.5, muzzle)
			if not muzzle.is_zero_approx() and direction.is_zero_approx():
				direction = flight(shot, time + 0.5, muzzle) - point
			if look == &"stone":
				direction = direction.rotated((time - shot.start_tick) * 0.47)
			ProjectileArt.draw(canvas, look, point, direction)
		elif shot.lob or shot.bounces:
			canvas.draw_circle(point, 4.6, Color("342d26"), true, -1, true)
			canvas.draw_circle(point + Vector2(-1, -1), 2.5, THREAT, true, -1, true)
		else:
			var before := flight(shot, time - 0.5, muzzle)
			canvas.draw_line(before, point, Color("c0a377"), 1.7, true)
			canvas.draw_circle(point, 1.4, Color("efd69d"), true, -1, true)


static func _cue(canvas: Node2D, shot: SiegeShot, opacity: float) -> void:
	var point := BattleSpace.project(shot.point)
	var area := shot.kind in [SiegeShot.Target.AREA, SiegeShot.Target.RICOCHET]
	if area and shot.radius > 0.0:
		canvas.draw_set_transform(point, 0.0, Vector2(1.0, BattleSpace.DEPTH))
		for segment in 8:
			var start := TAU * segment / 8.0
			canvas.draw_arc(
				Vector2.ZERO, shot.radius, start, start + .52, 6, Color(THREAT, opacity), 1.8, true
			)
		canvas.draw_set_transform(Vector2.ZERO)
		return
	var ink := Color(DUST, opacity)
	canvas.draw_circle(point, 9.0, Color(THREAT, opacity * .6))
	canvas.draw_line(point + Vector2(-6, 0), point + Vector2(6, 0), ink, 1.5, true)
	canvas.draw_line(point + Vector2(0, -6), point + Vector2(0, 6), ink, 1.5, true)


static func _trail(canvas: Node2D, shot: SiegeShot, time: float, muzzle: Vector2) -> void:
	var point := flight(shot, time, muzzle)
	for i in range(1, 6):
		var sample := time - i * 0.67
		if sample < shot.start_tick:
			break
		var next := flight(shot, sample, muzzle)
		canvas.draw_line(point, next, Color(THREAT, .40 - i * .055), 4.0 - i * .45, true)
		point = next


static func impact(canvas: Node2D, point: Vector2, progress: float) -> void:
	var flare := 1.0 - smoothstep(0.0, 0.20, progress)
	if flare > 0.0:
		canvas.draw_circle(point, 10.0, Color(THREAT, flare * .76), true, -1, true)
	for i in 9:
		var direction := Vector2.from_angle(i * 2.39)
		var rise := (12.0 + float(i % 4) * 6.0) * progress
		var drop := 19.0 * progress * progress
		var at := point + direction * Vector2(27, 12) * progress + Vector2(0, drop - rise)
		var age := (1.0 - progress) * (0.38 + 0.20 * sin(i * 9.1))
		canvas.draw_circle(at, 3.4 + 7.0 * progress, Color(0.57, 0.50, 0.41, age), true, -1, true)
		if progress < .65:
			canvas.draw_line(
				at, at - direction * 4.0, Color(THREAT, .74 * (1.0 - progress)), 1.7, true
			)
