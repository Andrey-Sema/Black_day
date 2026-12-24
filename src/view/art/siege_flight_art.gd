class_name SiegeFlightArt
extends RefCounted
## Keeps forecast marks on the impact point and trails in the air.

const THREAT := Color("e6a961")
const DUST := Color("5d5040")
const GRIT := Color("a3927a")
const SMOKE := Color("b8b0a4")
const SHARD := Color("6f6656")
const TRAIL: int = 7
const SPLINTERS: int = 10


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
	if shot.kind == SiegeShot.Target.RICOCHET:
		return Vector2.ZERO
	if shot.team != 0:
		return _engine_muzzle(siege, shot)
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
	if WallTowerArt.shows(siege, entry) and WallTowerArt.EXITS.has(shot.look):
		mouth = WallTowerArt.launch(foot, shot.look, direction)
	elif layered >= 0:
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


## An enemy engine's missile leaves its arm or barrel, on the side it is drawn from.
static func _engine_muzzle(siege: SiegeBattle, shot: SiegeShot) -> Vector2:
	if not SiegeEngineArt.MUZZLES.has(shot.look):
		return Vector2.ZERO
	var section := siege.fortress.segment(shot.section)
	var view := SiegeEngineArt.view_of(siege.fortress, section)
	var bearing := SiegeView.machine_bearing(siege.fortress, section)
	var mouth := BattleSpace.project(shot.origin)
	mouth += SiegeEngineArt.muzzle(shot.look, view, bearing)
	return mouth - flight(shot, shot.start_tick)


## An enemy gun that flashes and smokes when it fires.
static func flashes(shot: SiegeShot) -> bool:
	return shot.look == &"bombard" and shot.kind != SiegeShot.Target.RICOCHET


static func launch_point(siege: SiegeBattle, shot: SiegeShot) -> Vector2:
	return flight(shot, shot.start_tick, muzzle_offset(siege, shot))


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
			ProjectileArt.draw(canvas, look, point, direction, Color.WHITE, time - shot.start_tick)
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


## Powder smoke hangs behind a ball, grit and dust stream off a stone.
static func _trail(canvas: Node2D, shot: SiegeShot, time: float, muzzle: Vector2) -> void:
	var smoke := shot.bounces
	for i in range(TRAIL, 0, -1):
		var sample := time - i * (0.8 if smoke else 0.55)
		if sample < shot.start_tick:
			continue
		var age := float(i) / TRAIL
		var at := flight(shot, sample, muzzle)
		var sway := Vector2(sin(sample * 2.7), cos(sample * 3.9)) * age
		if smoke:
			at += sway * 2.0 - Vector2(0, 3.0 * age)
			canvas.draw_circle(
				at, 2.2 + 4.2 * age, Color(SMOKE, 0.34 * (1.0 - age)), true, -1, true
			)
			if i <= 2:
				canvas.draw_circle(at, 2.0, Color(THREAT, 0.5), true, -1, true)
		else:
			at += sway * 3.2 + Vector2(0, 3.0 * age)
			canvas.draw_circle(at, 2.6 + 1.8 * age, Color(GRIT, 0.26 * (1.0 - age)), true, -1, true)
			canvas.draw_circle(at + sway * 3.0, 0.9, Color(DUST, 0.8 * (1.0 - age)))


## A blow of stone or iron: a flash, a ring of dust along the ground, splinters that fly out
## and fall, and a column of dust that thins as it rises.
static func impact(canvas: Node2D, point: Vector2, progress: float) -> void:
	var flare := 1.0 - smoothstep(0.0, 0.20, progress)
	if flare > 0.0:
		canvas.draw_circle(point, 7.0 + 6.0 * flare, Color(THREAT, flare * .76), true, -1, true)
		canvas.draw_circle(point, 4.0 * flare, Color(1, .95, .8, flare), true, -1, true)
	var fade := 1.0 - progress
	var spread := 1.0 - pow(fade, 2.4)
	canvas.draw_set_transform(point, 0.0, Vector2(1.0, BattleSpace.DEPTH * 0.7))
	canvas.draw_arc(
		Vector2.ZERO, 6.0 + 30.0 * spread, 0.0, TAU, 28, Color(GRIT, fade * .34), 7.0 * fade, true
	)
	canvas.draw_set_transform(Vector2.ZERO)
	for i in 7:
		var out := Vector2.from_angle(i * 2.39)
		var rise := (10.0 + float(i % 4) * 8.0) * spread
		var at := point + out * Vector2(18, 8) * spread - Vector2(0, rise)
		var age := fade * (0.30 + 0.12 * sin(i * 9.1))
		canvas.draw_circle(at, 3.0 + 8.0 * spread, Color(GRIT, age), true, -1, true)
	if progress >= .8:
		return
	for i in SPLINTERS:
		var out := Vector2.from_angle(i * 1.93 + 0.4) * Vector2(26.0 + i % 3 * 9.0, 11.0)
		var leap := (30.0 + float(i % 4) * 9.0) * progress - 62.0 * progress * progress
		var at := point + out * progress - Vector2(0, leap)
		var turn := Vector2.from_angle(i * 1.3 + progress * 14.0) * (1.6 + float(i % 3) * 0.9)
		var shard := PackedVector2Array([at + turn, at + turn.orthogonal() * 0.7, at - turn])
		canvas.draw_colored_polygon(shard, Color(SHARD, 1.0 - progress / .8))
