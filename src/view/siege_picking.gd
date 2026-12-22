class_name SiegePicking
extends RefCounted
## Hit areas for player-controlled engines and orders on the wall walks.


## The attack HUD selects the painted chassis or its caption, not a tiny circle
## at the ground anchor. Keep this separate from selecting a hostile target.
static func pick_player_engine(world: SimWorld, point: Vector2) -> int:
	return _pick_engine(world, point, false)


## In defense, these painted gun bodies belong to the opposing army.
static func pick_battery_target(world: SimWorld, point: Vector2) -> int:
	return _pick_engine(world, point, true)


static func _pick_engine(world: SimWorld, point: Vector2, artillery_only: bool) -> int:
	var result := -1
	var closest := INF
	for machine in world.siege.machines:
		if not machine.active() or machine.profile.mode == &"camp":
			continue
		if artillery_only and not BatteryFocusCommand.artillery(machine):
			continue
		var at := SiegeView.machine_position(machine)
		var size := _engine_pick_size(machine)
		var body := Rect2(at + Vector2(-size.x * 0.5, 12.0 - size.y), size)
		var base := SiegeView.machine_name_at(machine, at, 0.0)
		var font := ThemeDB.fallback_font
		var title := UiText.t(SiegeView.machine_label(world.camp, machine))
		var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var caption := Rect2(base - Vector2(0, 19), Vector2(width, 23)).grow(3.0)
		if not body.has_point(point) and not caption.has_point(point):
			continue
		var distance := (
			point.distance_squared_to(body.get_center())
			if body.has_point(point)
			else 1000.0 + point.distance_squared_to(caption.get_center())
		)
		if distance < closest:
			closest = distance
			result = machine.id
	return result


static func _engine_pick_size(machine: SiegeMachine) -> Vector2:
	match machine.profile.mode:
		&"ram":
			return Vector2(108, 69)
		&"lob":
			return Vector2(111, 69) if machine.profile.id == &"trebuchet" else Vector2(86, 69)
		&"ball", &"bolt":
			return Vector2(92, 52)
		&"access":
			return Vector2(80, 56) if machine.profile.id == &"ladder" else Vector2(75, 116)
	return Vector2(40, 37)


## Engines can be ordered against the visible face as well as the wall walk.
## A gate does not cease to be a valid objective when its doors are open.
static func pick_assault_target(siege: SiegeBattle, point: Vector2) -> int:
	var wall := siege.fortress
	if absf(point.x - wall.x) > wall.half_width + 8.0:
		return -1
	var projected := point + Vector2(0.0, wall.height * BattleSpace.HEIGHT)
	var top := BuildPlacement.field_point(projected)
	var ground := BuildPlacement.field_point(point)
	if top.y < wall.bounds.position.y or ground.y >= wall.bounds.end.y:
		return -1
	var section := wall.section_at(top.y)
	return section.index if section.hp > 0 and not section.dismantled else -1


## Deployment uses all four walks, not just the curtains eligible for wall works.
## Compare the wall walks before applying the forgiving east/west click margin.
static func pick_garrison_wall(siege: SiegeBattle, point: Vector2) -> int:
	var wall := siege.fortress
	if wall.field_walks != null:
		# The defenders' own walls are wall walks too (FieldRamparts): a click on one posts there.
		var built := FieldWorksArt.pick_wall(siege, point)
		if built != null:
			var deck := point + Vector2(0.0, wall.field_walks.height * BattleSpace.HEIGHT)
			return wall.field_walks.module_at(built, BuildPlacement.field_point(deck))
	if wall.ring != null:
		var top := point + Vector2(0.0, wall.height * BattleSpace.HEIGHT)
		var ground := BuildPlacement.field_point(top)
		var upright := SiegeView.curtain_at(wall, ground)
		var distance := INF
		if upright != null and upright.hp > 0 and not upright.dismantled:
			distance = absf(ground.x - wall.center(upright).x)
		for run: int in [SiegeRing.TOP, SiegeRing.BOTTOM]:
			var y := wall.ring.north_y if run == SiegeRing.TOP else wall.ring.south_y
			var depth := absf(ground.y - y)
			if depth > wall.half_width or depth > distance:
				continue
			var first := (
				0 if run == SiegeRing.TOP else wall.ring.pieces.size() - wall.ring.side_pieces
			)
			for i in range(first, first + wall.ring.side_pieces):
				var piece := wall.ring.pieces[i]
				if ground.x >= piece.band.x and ground.x < piece.band.y:
					if piece.hp > 0 and not piece.dismantled:
						return piece.index
					break
	return SiegeView.pick_wall(siege, point)
