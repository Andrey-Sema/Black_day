class_name SiegeView
extends RefCounted
## Read-only silhouettes and threat markers for the siege sandbox.

const DAMAGE_BAR := Color("edba66")
## The attackers' colour on works and labels (the enemy camp).
const ENEMY_RED := Color("ff6a55")
const CAMP_FOOT_OFFSET := Vector2(0.0, 12.0)

## While set, labels are kept here (point, text, colour, size) instead of drawn: the landscape
## draws them on a layer of their own, clear of the season's cover (SeasonCap).
static var held_labels: Array[Array] = []
static var hold_labels: bool = false


static func terrain(
	canvas: Node2D,
	world: SimWorld,
	palette: Vector2i,
	frozen: bool,
	light: Color,
	plots: Array[CitadelBuildings.Plot] = [],
	masonry: int = 0,
	store_rank: int = 1
) -> void:
	var siege := world.siege
	var tick := world.tick
	var faction := CampArt.faction_for(world)
	var wall := siege.fortress
	var look := WallGrowth.look_of(world)
	StonewatchStructures.rampart_shadows(canvas, wall, light)
	for tower: SiegeTower in siege.towers.values():
		var foot := MarchFortress.tower_foot(siege, tower.site)
		TowerArt.cast(canvas, foot, tower, light, TowerArt.module_width(siege, tower))
	var events := siege.castle_events
	if events != null:
		_relief_convoys(canvas, world, events, true, light)
	# The doors in the north and south walls (WallDoors): the townsfolk's way out to the
	# village, and the north one the relief convoy's postern.
	var doors := WallDoors.points(wall)
	var postern := doors[0] if not doors.is_empty() else Vector2.INF
	var opened := WallDoors.open or (events != null and events.postern_open(world))
	if wall.ring != null:
		_ring_sections(canvas, siege, false, tick, palette, light, masonry, look, doors, opened)
	if events != null:
		_relief_convoys(canvas, world, events, false, light)
	CitadelBuildings.courtyard(canvas, siege, plots, tick, light)
	for trap: SiegeTrap in siege.traps.values():
		_trap(canvas, trap, tick, frozen, light)
	for trap in siege.works.traps:
		_trap(canvas, trap, tick, frozen, light)
	FieldWorksArt.paint(canvas, siege, light)
	if wall.ring == null:
		MarchFortress.galleries(canvas, wall, light)
	# The near section covers the south end of the gate in the battle projection.
	for section in wall.segments:
		_wall(canvas, siege, section, tick, palette, light, masonry, look)
	if wall.ring != null:
		# The castle's flanking and corner towers (CastleDress): the far flanks stand behind the
		# near curtain, the near ones over it. A corner tower stands over its corner's closure;
		# the curtain coming down the screen from a far one passes in front of its foot and
		# ends at the gate baked into it (_corner_joints).
		var flanks := CastleDress.Part.FLANKS
		CastleDress.paint(canvas, siege, false, tick, palette.x, light, postern, flanks)
		_ring_sections(canvas, siege, true, tick, palette, light, masonry, look, doors, opened)
		# Corner closures cover both adjoining runs; no later wall sprite may cover them.
		MarchFortress.ring_corners(canvas, wall, false, Color(light, 1.0), masonry, look)
		var corners := CastleDress.Part.CORNERS
		CastleDress.paint(canvas, siege, false, tick, palette.x, light, postern, corners)
		_corner_joints(canvas, siege, light, masonry, look)
		MarchFortress.ring_corners(canvas, wall, true, Color(light, 1.0), masonry, look)
		CastleDress.paint(canvas, siege, true, tick, palette.x, light, postern)
		if not world.attacker_controlled:
			CastleDress.mark_ruins(canvas, siege.ring_turrets)
	for section in wall.segments:
		if section.gate:
			var center := BattleSpace.project(wall.center(section), wall.height)
			_section_status(canvas, section, center)
	_paint_opening(canvas, world, light)
	_powder(canvas, siege, tick, store_rank)
	if siege.incidents != null and siege.incidents.king_arrived:
		var x := siege.keep.line_x
		canvas.draw_dashed_line(
			BattleSpace.project(Vector2(x, wall.bounds.position.y)),
			BattleSpace.project(Vector2(x, wall.bounds.end.y)),
			Color(0.95, 0.78, 0.36, 0.75),
			2.0,
			9.0
		)

	EnemyCampArt.paint_stakes(canvas, world.camp, faction, light)
	for machine in siege.machines:
		if machine.expedition_work != &"":
			ExpeditionCampArt.paint_footing(
				canvas,
				machine.expedition_work,
				_machine_position(machine) + CAMP_FOOT_OFFSET,
				light
			)
	for machine in siege.machines:
		_machine(canvas, world, machine, faction, light)


static func _relief_convoys(
	canvas: Node2D, world: SimWorld, events: CastleSiegeEvents, outside: bool, light: Color
) -> void:
	var wall := world.siege.fortress
	for ordinal in CastleSiegeEvents.CAVALRY_COUNT:
		var at := events.convoy_point(world, ordinal)
		if not at.is_finite() or (wall.ring != null and wall.ring.outside(at)) != outside:
			continue
		var previous := events.convoy_point(world, ordinal, world.tick - 1)
		CastlePosternArt.paint_convoy(canvas, wall, at, previous, world.tick, ordinal, light)


static func _paint_opening(canvas: Node2D, world: SimWorld, light: Color) -> void:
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
		_label(canvas, at + Vector2(1.5, 1.5), text, Color(0, 0, 0, 0.85), 16)
		_label(canvas, at, text, Color("fff1c8"), 16)


static func _ring_sections(
	canvas: Node2D,
	siege: SiegeBattle,
	near: bool,
	tick: int,
	palette: Vector2i,
	light: Color,
	masonry: int,
	look: int = 0,
	doors := PackedVector2Array(),
	doors_open: bool = false
) -> void:
	var wall := siege.fortress
	for section in wall.ring.pieces:
		if (wall.ring.run_of(section) == 2) != near:
			continue
		for block in wall.ring.bastion_blocks:
			if is_equal_approx(block.position.y, section.band.x):
				MarchFortress.bastion(canvas, wall, block, section, false, light, masonry, look)
		var ground := wall.center(section)
		if ground in doors and section.hp > 0 and not section.dismantled:
			CastlePosternArt.gate(canvas, BattleSpace.project(ground), doors_open, light)
		elif not _paint_gatehouse(canvas, siege, section, light, look):
			MarchFortress.return_section(
				canvas, wall, section, light, maxi(masonry, section.level - 1), look
			)
		var center := BattleSpace.project(ground, wall.height)
		if section.gate:
			var heraldry := palette.y if section.captured else palette.x
			if _gate_tower_has_flag(siege, section):
				MarchFortress.gate_pennons(canvas, wall, section, tick, heraldry, light)
		_section_status(canvas, section, center)
		if wall.ring.run_of(section) == SiegeRing.REAR:
			_section_towers(canvas, siege, section, tick, palette, light)
		if section.heat_until > tick:
			_flame(canvas, center + Vector2(0, 23), tick)
		for block in wall.ring.bastion_blocks:
			if is_equal_approx(block.end.y, section.band.y):
				MarchFortress.bastion(canvas, wall, block, section, true, light, masonry, look)


## The curtains that run down the screen from the far corners pass in front of their towers'
## feet: their modules are drawn again over the tower from where the curtain comes out of it,
## at wall height, down to the tower's foot, and the walk ends at the gate baked in the tower.
static func _corner_joints(
	canvas: Node2D, siege: SiegeBattle, light: Color, masonry: int, look: int
) -> void:
	var wall := siege.fortress
	for index in 2:
		var cut := CastleDress.front_line(siege, index)
		if is_inf(cut):
			continue
		var corner := wall.ring.corners[index]
		var top := BattleSpace.project(Vector2(corner.x, cut), wall.height)
		var bottom := BattleSpace.project(Vector2(corner.x, cut + 8.0)).y
		var probe := corner.y + wall.half_width + 1.0
		while true:
			var section := _run_section(wall, index, probe)
			if section == null:
				break
			var start := BattleSpace.project(Vector2(corner.x, section.band.x), wall.height).y
			if start >= bottom:
				break
			# Only this module's walk, down to where the next one's begins (a module's south
			# face lies under the next), and only the curtain's band: what stands beside it
			# (built towers) is not covered.
			var from := maxf(top.y, start)
			var end := BattleSpace.project(Vector2(corner.x, section.band.y), wall.height).y
			var band := wall.half_width * 1.6
			MarchFortress.clip = Rect2(top.x - band, from, band * 2.0, maxf(0.0, end - from))
			var rank := maxi(masonry, section.level - 1)
			if section.dismantled:
				pass
			elif index == 0:
				MarchFortress.section(canvas, wall, section, light, rank, look)
			else:
				MarchFortress.return_section(canvas, wall, section, light, rank, look)
			MarchFortress.clip = Rect2()
			probe = section.band.y + 1.0


## The module of the run coming down the screen from far corner [param index] (0: the front,
## 1: the rear) at field y [param y].
static func _run_section(wall: SiegeFortress, index: int, y: float) -> SiegeSegment:
	if index == 0:
		return wall.section_at(y) if y < wall.bounds.end.y else null
	var point := Vector2(wall.ring.rear_x, y)
	for piece in wall.ring.pieces:
		if wall.ring.run_of(piece) == SiegeRing.REAR and wall.ring.rect(piece).has_point(point):
			return piece
	return null


## The attack HUD selects the painted chassis or its caption, not a tiny circle
## at the ground anchor. Keep this separate from selecting a hostile target.
static func pick_player_engine(world: SimWorld, point: Vector2) -> int:
	var result := -1
	var closest := INF
	for machine in world.siege.machines:
		if not machine.active() or machine.profile.mode == &"camp":
			continue
		var at := _machine_position(machine)
		var size := _engine_pick_size(machine)
		var body := Rect2(at + Vector2(-size.x * 0.5, 12.0 - size.y), size)
		var base := _machine_name_at(machine, at, 0.0)
		var font := ThemeDB.fallback_font
		var title := UiText.t(machine_label(world.camp, machine))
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


static func pick_machine(siege: SiegeBattle, point: Vector2) -> int:
	var id := -1
	var distance := 26.0 * 26.0
	for machine in siege.machines:
		if machine.active():
			var actual := _machine_position(machine)
			var square := point.distance_squared_to(actual)
			if square < distance:
				id = machine.id
				distance = square
	return id


## East and west wall walks use the same projection and cursor height. The west run is
## parallel to the east, so the longitudinal (y) coordinate identifies its module.
static func curtain_at(wall: SiegeFortress, at: Vector2, margin: float = 0.0) -> SiegeSegment:
	if at.y < wall.bounds.position.y or at.y > wall.bounds.end.y:
		return null
	if absf(at.x - wall.x) <= wall.half_width + margin:
		return wall.section_at(at.y)
	if wall.ring != null and absf(at.x - wall.ring.rear_x) <= wall.half_width + margin:
		return wall.ring.rear_section_at(at.y)
	return null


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
	if wall.ring != null:
		var top := point + Vector2(0.0, wall.height * BattleSpace.HEIGHT)
		var ground := BuildPlacement.field_point(top)
		var upright := curtain_at(wall, ground)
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
	return pick_wall(siege, point)


static func pick_wall(siege: SiegeBattle, point: Vector2) -> int:
	var wall := siege.fortress
	var projected := point + Vector2(0.0, wall.height * BattleSpace.HEIGHT)
	var ground := BuildPlacement.field_point(projected)
	var field_wall := siege.works.wall_at(ground)
	if field_wall != null:
		var attached := siege.works.attached_section(field_wall.center, field_wall.across)
		if attached != null and attached.hp > 0:
			return attached.index
	var section := curtain_at(wall, ground, 8.0)
	if (
		section != null
		and (wall.outward(section).x > 0.0 or wall.west_field)
		and section.hp > 0
		and not wall.passage_contains(section, ground.y)
	):
		return section.index
	return -1


static func _wall(
	canvas: Node2D,
	siege: SiegeBattle,
	section: SiegeSegment,
	tick: int,
	palette: Vector2i,
	light: Color,
	masonry: int,
	look: int = 0
) -> void:
	var wall := siege.fortress
	if section.dismantled:
		return
	var center := BattleSpace.project(wall.center(section), wall.height)
	if not _paint_gatehouse(canvas, siege, section, light, look):
		MarchFortress.section(canvas, wall, section, light, maxi(masonry, section.level - 1), look)
	if section.gate:
		var heraldry := palette.y if section.captured else palette.x
		if _gate_tower_has_flag(siege, section):
			MarchFortress.gate_pennons(canvas, wall, section, tick, heraldry, light)
	else:
		_section_status(canvas, section, center)
	_section_towers(canvas, siege, section, tick, palette, light)
	if section.heat_until > tick:
		_flame(canvas, center + Vector2(0, 23), tick)


static func _gate_tower_has_flag(siege: SiegeBattle, section: SiegeSegment) -> bool:
	if siege.ring_turrets == null:
		return true
	var turret: SiegeTower = siege.ring_turrets.gatehouses.get(section.index)
	return (
		turret == null or (not turret.ring_masked and turret.hp * 5 > turret.max_hp(siege.catalog))
	)


static func _paint_gatehouse(
	canvas: Node2D, siege: SiegeBattle, section: SiegeSegment, light: Color, look: int
) -> bool:
	if not section.gate or section.dismantled or siege.ring_turrets == null:
		return false
	var turret: SiegeTower = siege.ring_turrets.gatehouses.get(section.index)
	if turret == null:
		return false
	var wall := siege.fortress
	var rear := wall.west_section(section.index)
	var narrow := MarchFortress._is_half_module(wall, section)
	var atlas: Texture2D
	if rear:
		atlas = MarchFortress.RING_REAR_GATE_64 if narrow else MarchFortress.RING_REAR_GATEHOUSE
	else:
		atlas = MarchFortress.RING_FRONT_GATE_64 if narrow else MarchFortress.GATEHOUSE
	GatehouseTurretArt.paint(
		canvas,
		section,
		turret,
		siege.catalog,
		BattleSpace.project(wall.center(section)),
		MarchFortress.stone_tint(light, section.captured),
		atlas,
		look
	)
	return true


static func _section_towers(
	canvas: Node2D,
	siege: SiegeBattle,
	section: SiegeSegment,
	tick: int,
	palette: Vector2i,
	light: Color
) -> void:
	var towers := siege.towers_on(section.index)
	towers.sort_custom(func(a: SiegeTower, b: SiegeTower) -> bool: return a.site < b.site)
	for tower in towers:
		var foot := MarchFortress.tower_foot(siege, tower.site)
		MarchFortress.tower(canvas, siege, tower, tick, palette, light)
		if tower.hp > 0 and tower.hp < tower.max_hp(siege.catalog):
			_bar(
				canvas, foot + Vector2(-18, -135), 36, float(tower.hp) / tower.max_hp(siege.catalog)
			)
		if tower.heat_until > tick:
			_flame(canvas, foot - Vector2(0, 74), tick)


static func _section_status(canvas: Node2D, section: SiegeSegment, center: Vector2) -> void:
	var marker := center + Vector2(-16, 16)
	if section.hp == 0:
		_label(canvas, marker, "BREACH", Color("f1dcac"), 14)
		return
	if section.hp < section.max_hp:
		_bar(canvas, marker, 31, float(section.hp) / section.max_hp)
	if section.gate and section.passable():
		_label(canvas, marker + Vector2(0, 17), "OPEN", Color("f1dcac"), 13)


static func _machine_position(machine: SiegeMachine) -> Vector2:
	return BattleSpace.project(machine.pos) - Vector2(0, 10)


static func _machine(
	canvas: Node2D, world: SimWorld, machine: SiegeMachine, faction: String, light: Color
) -> void:
	var siege := world.siege
	var tick := world.tick
	var point := _machine_position(machine)
	var camp_lift := 0.0
	var wall := siege.fortress
	var section := wall.segment(machine.target_section)
	var bearing := machine_bearing(wall, section)
	if machine.profile.mode == &"ram":
		FortressArt.ram(canvas, machine, point, tick, bearing)
		if section != null:
			var contact := wall.face(section, 1, 0)
			MarchFortress.stone_chips(
				canvas,
				BattleSpace.project(contact) - Vector2(0, 17),
				SiegeEngineArt.work_age(machine, tick),
				bearing
			)
	elif machine.profile.mode == &"camp":
		if machine.active() and machine.expedition_work == &"":
			_enemy_ground(canvas, point + Vector2(0, 12), 70.0)
		camp_lift = EnemyCampArt.paint_machine(
			canvas, machine, point + CAMP_FOOT_OFFSET, world.camp, faction, light
		)
	elif not machine.active():
		# A wrecked engine is gone: it left a dark dot where it stood (playtest 0.26.0).
		return
	elif machine.profile.mode == &"access":
		if machine.profile.id == &"ladder":
			_ladder(canvas, wall, machine, section, point, bearing)
		else:
			SiegeEngineArt.tower(canvas, siege, machine, point, bearing)
	elif machine.profile.mode in [&"lob", &"bolt", &"ball"]:
		SiegeEngineArt.engine(canvas, machine, point, tick, bearing)
	else:
		_silhouette(canvas, machine, point)
	if not machine.active():
		return
	if machine.expedition_work == &"":
		_machine_status(canvas, world.camp, machine, point, camp_lift)
	if machine.state == SiegeMachine.State.WORK and machine.profile.mode == &"dig":
		_dust(canvas, point, tick, machine.id)
	if machine.heat_until > tick:
		_flame(canvas, point, tick)
	if machine.marked_until > tick:
		canvas.draw_arc(point, 19, 0, TAU, 20, Color("ffd773"), 2.0)


## Engine sprites point into the east curtain by default. The western engines approach
## from the opposite side, so mirror their moving parts and bodies together.
static func machine_bearing(wall: SiegeFortress, section: SiegeSegment) -> float:
	return -1.0 if section != null and wall.outward(section).x < 0.0 else 1.0


static func _machine_status(
	canvas: Node2D, enemy_camp: EnemyCamp, machine: SiegeMachine, point: Vector2, camp_lift: float
) -> void:
	var title := machine_label(enemy_camp, machine)
	var name_pos := _machine_name_at(machine, point, camp_lift)
	var camp := machine.profile.mode == &"camp"
	if camp:
		var label_width := (
			ThemeDB
			. fallback_font
			. get_string_size(UiText.t(title), HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
			. x
		)
		name_pos.x = point.x - label_width * 0.5
	_label(canvas, name_pos + Vector2(1, 2), title, Color("27231d"), 20)
	_label(
		canvas,
		name_pos,
		title,
		ENEMY_RED if camp and machine.expedition_work == &"" else Color("fff0d4"),
		20
	)
	_bar(canvas, point + Vector2(-15, 12), 30, float(machine.hp) / machine.max_hp)


static func _machine_name_at(machine: SiegeMachine, point: Vector2, camp_lift: float) -> Vector2:
	var lift := maxf(SiegeEngineArt.label_lift(machine), 22.0 + float(machine.id % 3) * 12.0)
	return point + Vector2(-26, -maxf(lift, camp_lift))


## "Enemy: <title>", translated.
static func machine_label(camp: EnemyCamp, machine: SiegeMachine) -> String:
	var title := EnemyCampArt.machine_title(camp, machine)
	if machine.profile.mode == &"camp" and machine.expedition_work == &"":
		return tr_enemy(title)
	return title


static func tr_enemy(title: String) -> String:
	return TranslationServer.translate("Enemy: %s") % TranslationServer.translate(title)


## The attackers' ground marker distinguishes their works from courtyard buildings.
static func _enemy_ground(canvas: Node2D, foot: Vector2, radius: float) -> void:
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.34))
	canvas.draw_circle(Vector2.ZERO, radius, Color(ENEMY_RED, 0.16), true, -1.0, true)
	canvas.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, Color(ENEMY_RED, 0.85), 4.0, true)
	canvas.draw_set_transform(Vector2.ZERO)


static func _silhouette(canvas: Node2D, machine: SiegeMachine, point: Vector2) -> void:
	var wood := Color("b78361")
	var iron := Color("96928a")
	var shade := Color("38322e")
	var mode := machine.profile.mode
	match mode:
		&"dig":
			canvas.draw_circle(point, 8, wood)
			canvas.draw_line(point + Vector2(-12, -7), point + Vector2(10, 7), iron, 4)
		&"blast", &"gate_blast":
			canvas.draw_circle(point, 10, Color("ab6645"))
			canvas.draw_arc(point, 10, 0, TAU, 16, shade, 2)
			canvas.draw_circle(point + Vector2(5, -8), 3, Color("ffcf77"))


static func _ladder(
	canvas: Node2D,
	wall: SiegeFortress,
	machine: SiegeMachine,
	section: SiegeSegment,
	point: Vector2,
	bearing: float
) -> void:
	var top := point + Vector2(-20.0 * bearing, -17.0)
	var active := machine.state == SiegeMachine.State.ACCESS
	if machine.carried():
		# Shouldered by its crew: level, at shoulder height, from the front rank backwards.
		point += Vector2(-22.0 * bearing, -30.0)
		top = point + Vector2(66.0 * bearing, -6.0)
	elif active and section != null:
		top = BattleSpace.project(wall.center(section), wall.height)
	var direction := top - point
	var width := 10.0
	canvas.draw_set_transform(point, direction.angle() + PI * 0.5)
	canvas.draw_texture_rect(
		FortressArt.LADDER,
		Rect2(-width * 0.5, -direction.length(), width, direction.length()),
		false
	)
	canvas.draw_set_transform(Vector2.ZERO)


static func _trap(canvas: Node2D, trap: SiegeTrap, tick: int, frozen: bool, light: Color) -> void:
	var point := BattleSpace.project(trap.position)
	MarchFieldworks.hazard(canvas, trap, tick, frozen, light)
	if trap.spent:
		_label(canvas, point + Vector2(-15, 16), "Spent", Color("e5dec2"), 13)


## [param rank]: the campaign warehouse's level (its second shows the upgraded store).
static func _powder(canvas: Node2D, siege: SiegeBattle, tick: int, rank: int = 1) -> void:
	var point := BattleSpace.project(siege.powder_position)
	MarchFortress.magazine(canvas, point, siege.powder_hp > 0, rank)
	if siege.powder_heat > tick and siege.powder_hp > 0:
		_flame(canvas, point, tick)


static func _flame(canvas: Node2D, point: Vector2, tick: int) -> void:
	SiegeEffects.flame(canvas, point + Vector2(0, 18), tick)


static func _dust(canvas: Node2D, point: Vector2, tick: int, phase: int) -> void:
	for i in 4:
		var radius := 4.0 + float(i)
		var wave := sin(float(tick + phase + i * 9) * 0.27)
		canvas.draw_circle(
			point + Vector2(wave * 10.0, -float(i) * 5.0), radius, Color(0.9, 0.72, 0.48, 0.43)
		)


static func _bar(canvas: Node2D, point: Vector2, width: float, hp: float) -> void:
	canvas.draw_rect(Rect2(point, Vector2(width, 3)), Color("352e28"))
	canvas.draw_rect(Rect2(point, Vector2(width * hp, 3)), DAMAGE_BAR)


static func _label(
	canvas: Node2D, point: Vector2, message: String, color: Color, size: int
) -> void:
	if hold_labels:
		held_labels.append([point, message, color, size])
		return
	canvas.draw_string(
		ThemeDB.fallback_font,
		point,
		UiText.t(message),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		size,
		color
	)
