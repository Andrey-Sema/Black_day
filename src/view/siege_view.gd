class_name SiegeView
extends RefCounted
## Read-only silhouettes and threat markers for the siege sandbox.

const DAMAGE_BAR := Color("edba66")
const CONDITION_LIGHT := Color("d9b45a")
const CONDITION_HEAVY := Color("c8553d")
## The attackers' colour on works and labels (the enemy camp).
const ENEMY_RED := Color("ff6a55")
const CAMP_FOOT_OFFSET := Vector2(0.0, 12.0)
const SECTION_MARKER_OFFSET := Vector2(-16, 16)
const BREACH_CAPTION := "BREACH"
const BREACH_CAPTION_SIZE := 14

## While set, labels are kept here (point, text, colour, size) instead of drawn: the landscape
## draws them on a layer of their own, clear of the season's cover (SeasonCap).
static var held_labels: Array[Array] = []
static var hold_labels: bool = false
## While set, health bars are kept here, as painters of a canvas that read the hit points when
## they are called, instead of drawn: the landscape draws them over the fortress on every tick
## (LandscapeLayer), so a hit does not redraw the whole fortress.
static var held_bars: Array[Callable] = []
static var hold_bars: bool = false
## Cleared while a battle is drawn without health bars (GameOptions.battle_bars).
static var conditions: bool = true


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
	masonry_works(canvas, world, palette, frozen, light, plots, masonry)
	live_works(canvas, world, light, store_rank)


## The court and the fortress up to its near towers: walls, towers, buildings, traps and works,
## painted in depth order, step by step (FortressChunks: the order and what each step reads).
static func masonry_works(
	canvas: Node2D,
	world: SimWorld,
	palette: Vector2i,
	frozen: bool,
	light: Color,
	plots: Array[CitadelBuildings.Plot] = [],
	masonry: int = 0
) -> void:
	var steps := FortressChunks.steps(world, palette, frozen, light, plots, masonry, WallDoors.open)
	for step in steps:
		step.paint.call(canvas, world.tick)


## What lies over the whole fortress and changes from tick to tick: the gates' state, the
## opening's task, the powder store, the king's line and the camp's engines.
static func live_works(
	canvas: Node2D,
	world: SimWorld,
	light: Color,
	store_rank: int = 1,
	kit: CampFactionArt.Kit = CampFactionArt.Kit.LEGACY
) -> void:
	var siege := world.siege
	var tick := world.tick
	var faction := CampArt.faction_for(world)
	var wall := siege.fortress
	for section in wall.segments:
		if section.gate:
			var center := BattleSpace.project(wall.center(section), wall.height)
			_section_status(canvas, section, center)
	OpeningArt.paint(canvas, world, light)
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
				canvas, machine.expedition_work, machine_position(machine) + CAMP_FOOT_OFFSET, light
			)
	# The engines' health bars go over all engines, in one batch of plain rects, not one draw
	# call between every two sprites.
	var outer := hold_bars
	var start := held_bars.size()
	hold_bars = true
	for machine in siege.machines:
		_machine(canvas, world, machine, faction, light, kit)
	hold_bars = outer
	if not outer:
		var late: Array[Callable] = held_bars.slice(start)
		held_bars.resize(start)
		for bar in late:
			bar.call(canvas)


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


## One section of the ring with its bastions, gate or door, pennons, towers and fire.
static func _ring_piece(
	canvas: Node2D,
	siege: SiegeBattle,
	section: SiegeSegment,
	tick: int,
	palette: Vector2i,
	light: Color,
	masonry: int,
	look: int,
	doors: PackedVector2Array,
	doors_open: bool
) -> void:
	var wall := siege.fortress
	var whole := CastleArt.of(wall)
	var ground := wall.center(section)
	if whole != null:
		whole.module(canvas, siege, section, light)
		var ajar := (doors_open and ground in doors) or (section.gate and section.passable())
		if ajar and wall.ring.run_of(section) != SiegeRing.REAR and not CastleArt.ruined(section):
			CastleArt.open_door(canvas, ground, light)
	elif ground in doors and section.hp > 0 and not section.dismantled:
		CastlePosternArt.gate(canvas, BattleSpace.project(ground), doors_open, light)
	elif not _paint_gatehouse(canvas, siege, section, light, look):
		MarchFortress.return_section(
			canvas, wall, section, light, maxi(masonry, section.level - 1), look
		)
	if wall.ring.run_of(section) == SiegeRing.REAR:
		FieldWorksArt.curtain(canvas, siege.works, section, light)
	var center := BattleSpace.project(ground, wall.height)
	if section.gate and whole == null:
		var heraldry := palette.y if section.captured else palette.x
		if _gate_tower_has_flag(siege, section):
			MarchFortress.gate_pennons(canvas, wall, section, tick, heraldry, light)
	_section_status(canvas, section, center)
	if wall.ring.run_of(section) == SiegeRing.REAR:
		_section_towers(canvas, siege, section, tick, palette, light)
	if section.heat_until > tick:
		_flame(canvas, center + Vector2(0, 23), tick)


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


## The sections _corner_joints draws again over the far corner towers' feet.
static func joint_sections(siege: SiegeBattle) -> Array[SiegeSegment]:
	var found: Array[SiegeSegment] = []
	var wall := siege.fortress
	for index in 2:
		var cut := CastleDress.front_line(siege, index)
		if is_inf(cut):
			continue
		var corner := wall.ring.corners[index]
		var bottom := BattleSpace.project(Vector2(corner.x, cut + 8.0)).y
		var probe := corner.y + wall.half_width + 1.0
		while true:
			var section := _run_section(wall, index, probe)
			if section == null:
				break
			if BattleSpace.project(Vector2(corner.x, section.band.x), wall.height).y >= bottom:
				break
			found.append(section)
			probe = section.band.y + 1.0
	return found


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


static func pick_machine(siege: SiegeBattle, point: Vector2) -> int:
	var id := -1
	var distance := 26.0 * 26.0
	for machine in siege.machines:
		if machine.active():
			var actual := machine_position(machine)
			var square := point.distance_squared_to(actual)
			if square < distance:
				id = machine.id
				distance = square
	return id


## East and west wall walks use the same projection and cursor height. The west run is
## parallel to the east, so the y coordinate identifies its module; a bastion's covers it all.
static func curtain_at(wall: SiegeFortress, at: Vector2, margin: float = 0.0) -> SiegeSegment:
	if at.y < wall.bounds.position.y or at.y > wall.bounds.end.y:
		return null
	if absf(at.x - wall.x) <= wall.half_width + margin:
		return wall.section_at(at.y)
	if wall.ring != null:
		return wall.ring.rear_piece_at(at, margin)
	return null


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
	for gate in wall.side_gates:
		if gate.hp > 0 and wall.ring.rect(gate).grow(8.0).has_point(ground):
			return gate.index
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
	var whole := CastleArt.of(wall)
	if whole != null:
		whole.module(canvas, siege, section, light)
	if section.dismantled:
		return
	var center := BattleSpace.project(wall.center(section), wall.height)
	if whole != null:
		FieldWorksArt.curtain(canvas, siege.works, section, light)
	elif not _paint_gatehouse(canvas, siege, section, light, look):
		MarchFortress.section(canvas, wall, section, light, maxi(masonry, section.level - 1), look)
		FieldWorksArt.curtain(canvas, siege.works, section, light)
	if section.gate and whole == null:
		var heraldry := palette.y if section.captured else palette.x
		if _gate_tower_has_flag(siege, section):
			MarchFortress.gate_pennons(canvas, wall, section, tick, heraldry, light)
	elif not section.gate:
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
		var at := foot + Vector2(-18, -135)
		var bar := func(on: Node2D) -> void:
			condition_bar(on, at, 36.0, tower.hp, tower.max_hp(siege.catalog))
		health_bar(canvas, bar)
		if tower.heat_until > tick:
			_flame(canvas, foot - Vector2(0, 74), tick)


static func _section_status(canvas: Node2D, section: SiegeSegment, center: Vector2) -> void:
	var marker := center + SECTION_MARKER_OFFSET
	if section.hp == 0:
		_label(canvas, marker, BREACH_CAPTION, Color("f1dcac"), BREACH_CAPTION_SIZE)
		return
	var bar := func(on: Node2D) -> void: condition_bar(on, marker, 32.0, section.hp, section.max_hp)
	health_bar(canvas, bar)
	if section.gate and section.passable():
		_label(canvas, marker + Vector2(0, 17), "OPEN", Color("f1dcac"), 13)


static func machine_position(machine: SiegeMachine) -> Vector2:
	return BattleSpace.project(machine.pos) - Vector2(0, 10)


static func _machine(
	canvas: Node2D,
	world: SimWorld,
	machine: SiegeMachine,
	faction: String,
	light: Color,
	kit: CampFactionArt.Kit
) -> void:
	var siege := world.siege
	var tick := world.tick
	var point := machine_position(machine)
	var camp_lift := 0.0
	var wall := siege.fortress
	var section := wall.segment(machine.target_section)
	var bearing := machine_bearing(wall, section)
	var view := SiegeEngineArt.view_of(wall, section)
	var foot := BattleSpace.project(machine.pos)
	if machine.profile.mode == &"ram":
		SiegeEngineArt.paint(canvas, machine, foot, tick, view, bearing)
		if machine.active() and machine.heat_until > tick:
			SiegeEffects.flame(canvas, foot - Vector2(0, 30), tick + machine.id)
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
			canvas, machine, point + CAMP_FOOT_OFFSET, world.camp, faction, light, kit, tick
		)
	elif not machine.active():
		# A wrecked engine is gone: it left a dark dot where it stood (playtest 0.26.0).
		return
	elif machine.profile.mode == &"access":
		if machine.profile.id == &"ladder":
			SiegeEngineArt.ladder(canvas, wall, machine, section, point, bearing)
		else:
			SiegeEngineArt.paint(canvas, machine, foot, tick, view, bearing)
	elif machine.profile.mode in [&"lob", &"bolt", &"ball"]:
		SiegeEngineArt.paint(canvas, machine, foot, tick, view, bearing)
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
	var name_pos := machine_name_at(machine, point, camp_lift)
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
	var share := float(machine.hp) / machine.max_hp
	if conditions:
		health_bar(canvas, func(on: Node2D) -> void: _bar(on, point + Vector2(-15, 12), 30, share))


static func machine_name_at(machine: SiegeMachine, point: Vector2, camp_lift: float) -> Vector2:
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
	var batch := CitadelBuildings.shadows
	if batch != null:
		batch.ellipse(foot, radius, Color(ENEMY_RED, 0.16), 0.34)
		batch.ring(foot, radius, 4.0, Color(ENEMY_RED, 0.85), 0.34)
		return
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


static func _trap(canvas: Node2D, trap: SiegeTrap, tick: int, frozen: bool, light: Color) -> void:
	var point := BattleSpace.project(trap.position)
	MarchFieldworks.hazard(canvas, trap, tick, frozen, light)
	if trap.spent:
		_label(canvas, point + Vector2(-15, 16), "Spent", Color("e5dec2"), 13)


## [param rank]: the campaign warehouse's level (its second shows the upgraded store).
static func _powder(canvas: Node2D, siege: SiegeBattle, tick: int, rank: int = 1) -> void:
	var point := BattleSpace.project(siege.powder_position)
	MarchFortress.draw_magazine(canvas, siege, point, rank)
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


## Draws a health bar with [param paint] (given a canvas), or keeps it for later (held_bars).
static func health_bar(canvas: Node2D, paint: Callable) -> void:
	if hold_bars:
		held_bars.append(paint)
	else:
		paint.call(canvas)


static func _bar(canvas: Node2D, point: Vector2, width: float, hp: float) -> void:
	canvas.draw_rect(Rect2(point, Vector2(width, 3)), Color("352e28"))
	canvas.draw_rect(Rect2(point, Vector2(width * hp, 3)), DAMAGE_BAR)


## The condition of one part of the fortress: a framed plate whose colour follows the damage
## its art shows (light, heavy). [param at] is the top left corner.
static func condition_bar(canvas: Node2D, at: Vector2, width: float, hp: int, most: int) -> void:
	if not conditions or hp <= 0 or hp >= most:
		return
	var color := CONDITION_LIGHT if hp * 2 > most else CONDITION_HEAVY
	plate(canvas, Rect2(at, Vector2(width, 5.0)), float(hp) / most, color)


static func plate(canvas: Node2D, area: Rect2, share: float, color: Color) -> void:
	canvas.draw_rect(area.grow(1.0), Color("15110e"))
	canvas.draw_rect(area, Color("4a4036"))
	var fill := Rect2(area.position, Vector2(area.size.x * share, area.size.y))
	canvas.draw_rect(fill, color)
	fill.size.y = 1.0
	canvas.draw_rect(fill, color.lightened(0.35))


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
