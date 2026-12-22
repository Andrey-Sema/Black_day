class_name WestAssault
extends RefCounted
## A second, separately paid column in story defense. Lane ids still refer to the same ring.

## How many modules away from the attacked gate a ladder is still brought up.
const LADDER_SEARCH: int = 4
const SPAWN_MARGIN: float = 85.0
const ENTRY_SPACING: float = 65.0
const MARCH_DEPTH: float = 160.0
const MAX_SQUADS: int = 10
const SLOT_ANGLES: Array[float] = [-1.0, 1.0, -2.0, 2.0, -3.0, 3.0]


static func send(world: SimWorld, director: AssaultDirector) -> void:
	var lane := _choose_lane(world, director)
	var unspent := director.west_budget - director.west_spent
	var allowance := unspent / maxi(1, director.wave_count - director.waves + 1)
	var before := director.west_spent
	var limit := before + allowance
	var kinds: Array[StringName] = [&"swordsman", &"archer", &"militia"]
	if world.front != null:
		var faction := world.front.faction
		kinds = [
			StringName(str(faction["line"])),
			StringName(str(faction["special"])),
			StringName(str(faction["screen"])),
		]
	if not lane.passable():
		# No artillery on an unfunded front: preserve enough gold for supporting infantry.
		var main := &"ram" if lane.gate else &"ladder"
		var support := world.db.get_unit(kinds[0]).cost_gold
		for kind in kinds:
			support = mini(support, world.db.get_unit(kind).cost_gold)
		var artillery_lane := _artillery_target(world, lane)
		if artillery_lane != null:
			_engine(world, director, &"catapult", artillery_lane, limit - support)
		if not _engine(world, director, main, lane, limit - support):
			var future := maxi(0, director.wave_count - director.waves)
			var reserves := director.west_budget - support * (1 + future)
			var ladder := _ladder_lane(world.siege.fortress, lane)
			if ladder != null and _engine(world, director, &"ladder", ladder, reserves):
				limit = maxi(limit, director.west_spent + support)
	# The wave's share of the western purse is spent, as the east spends its own (70/30).
	for i in MAX_SQUADS:
		var kind := _affordable(world, kinds, i, limit - director.west_spent)
		if kind == &"":
			break
		var column := 0.0 if i == 0 else SLOT_ANGLES[(i - 1) % SLOT_ANGLES.size()]
		var file := ENTRY_SPACING * column
		var at := entry(world, lane, i / (SLOT_ANGLES.size() + 1), file)
		director.free_squad(world, kind, lane.index, at)
		director.west_spent += world.db.get_unit(kind).cost_gold
	if director.west_spent > before:
		AssaultDirector.announce(
			world,
			"Western assault · wave %d · %s",
			[director.waves, WallNames.at(world, lane.index)]
		)


static func _choose_lane(world: SimWorld, director: AssaultDirector) -> SiegeSegment:
	var wall := world.siege.fortress
	var best: SiegeSegment
	var lowest := INF
	for section in wall.ring.rear_sections():
		if section.closed and not section.gate and section.hp > 0:
			continue  # one of the castle's own towers: no ladder reaches a walk there
		# Prefer a breach or a gate, but leave an alternate lane for sustained tower fire.
		var weight := float(section.hp) + AttackPlan.crossfire(world.siege, section)
		var tower := world.siege.tower_on(section.index)
		if tower != null and tower.hp > 0:
			weight += 150.0
		var face := wall.face(section, 1, MARCH_DEPTH)
		var origin := entry(world, section, 0, 0.0)
		var observed := world.siege.danger.observed_along(origin, face)
		weight += observed * DangerMap.POINT_COST
		if section.gate:
			weight *= 0.55
			weight += 20.0 * posmod(director.waves + section.index, 2)
		if section.passable():
			weight *= 0.25
		if weight < lowest:
			lowest = weight
			best = section
	return best


static func _ladder_lane(wall: SiegeFortress, main: SiegeSegment) -> SiegeSegment:
	for turn in LADDER_SEARCH * 2 + 1:
		var lane := wall.segment(main.index + (turn + 1) / 2 * (-1 if turn % 2 == 1 else 1))
		if wall.same_run(main, lane) and not lane.gate and lane.hp > 0 and not lane.closed:
			if lane.tower_profile == &"":
				return lane
	return null


static func rally(wall: SiegeFortress, lane: int) -> float:
	return wall.face(wall.segment(lane), 1, MARCH_DEPTH).x


static func _artillery_target(world: SimWorld, lane: SiegeSegment) -> SiegeSegment:
	var wall := world.siege.fortress
	var section: SiegeSegment
	var reach := INF
	for tower in EngineAim.towers(world.siege):
		if tower.profile.damage <= 0 or tower.point(wall).x > wall.ring.rear_x:
			continue
		var point := tower.point(wall)
		var distance := absf(point.y - lane.center())
		if distance < reach:
			section = wall.ring.rear_section_at(point.y)
			reach = distance
	return section


static func _affordable(
	world: SimWorld, kinds: Array[StringName], start: int, gold: int
) -> StringName:
	for i in kinds.size():
		var kind := kinds[(start + i) % kinds.size()]
		if world.db.get_unit(kind).cost_gold <= gold:
			return kind
	return &""


static func entry(world: SimWorld, lane: SiegeSegment, row: int, file: float) -> Vector2:
	var field := world.siege.fortress.bounds
	var x := field.position.x + SPAWN_MARGIN + float(row) * ENTRY_SPACING
	var first := field.position.y + SPAWN_MARGIN
	var last := field.end.y - SPAWN_MARGIN
	var center := lane.center()
	if world.siege.fortress.west_march:
		# Slide the whole formation inward near the map corners, not each individual file.
		# That keeps different files from clamping to the same point.
		var wing := ENTRY_SPACING * SLOT_ANGLES[-1]
		center = clampf(center, first + wing, last - wing)
	var y := clampf(center + file, first, last)
	return Vector2(x, y)


static func _engine(
	world: SimWorld, director: AssaultDirector, kind: StringName, lane: SiegeSegment, limit: int
) -> bool:
	var cost: int = director.rules.engine_cost.get(String(kind), -1)
	if (
		cost < 0
		or director.west_spent + cost > limit
		or not world.siege.catapult_quota.allows(kind)
	):
		return false
	director.west_spent += cost
	deploy_engine(world, director, kind, lane)
	return true


## Entry and march are shared by day and night; callers debit their own budget first.
static func deploy_engine(
	world: SimWorld, director: AssaultDirector, kind: StringName, lane: SiegeSegment
) -> void:
	var engine := world.siege.add_machine(kind, lane.index, _engine_entry(world, lane, kind), true)
	engine.march_x = rally(world.siege.fortress, lane.index)
	engine.march_speed = director.rules.march_speed
	if kind == &"ladder":
		var crew := LadderCrew.attach(world, engine)
		if crew != null:
			crew.march_x = engine.march_x
			crew.march_speed = engine.march_speed


static func _engine_entry(world: SimWorld, lane: SiegeSegment, kind: StringName) -> Vector2:
	if not world.siege.fortress.west_march:
		return entry(world, lane, 0, -ENTRY_SPACING)
	# Separate the ladder crew/ram from both infantry files and the counter-battery.
	var file := ENTRY_SPACING if kind == &"catapult" else -ENTRY_SPACING
	return entry(world, lane, 2, file)


## West-facing siege engines have a shorter ground approach; their work point cannot be past
## the western map edge even when their artillery has more range than the approach is deep.
static func engine_goal(siege: SiegeBattle, engine: SiegeMachine, section: SiegeSegment) -> Vector2:
	var wall := siege.fortress
	var point := wall.face(section, 1, engine.profile.reach)
	if wall.west_section(section.index):
		point.x = maxf(point.x, wall.bounds.position.x + EngineRoute.RADIUS)
	return point


static func awaiting(world: SimWorld, squad: SimSquad, destination: Vector2) -> bool:
	var siege := world.siege
	var wall := siege.fortress
	if (
		wall.nearest_passage(squad.anchor, destination, squad.def.radius) != null
		or world.squad_grid.has_unmounted_opponent(
			squad.anchor, SiegeOrders.SORTIE_REACH, squad.team, -INF, wall.ring.rear_x
		)
	):
		return false  # follow an open way in or engage a sortie through ordinary unit AI
	var section := wall.segment(squad.assault_lane)
	if section == null:
		section = wall.ring.rear_section_at(squad.anchor.y)
	var margin := squad.def.radius + 3.0
	var point := wall.face(section, 1, margin)
	if squad.def.is_ranged():
		point.x -= squad.def.attack_range * 0.60
	elif squad.def.has_tag(&"cavalry"):
		# Riders cannot strike masonry or climb. Rally outside instead of running at a wall.
		point.x -= MARCH_DEPTH
	point.y = (
		squad.anchor.y
		if absf(point.y - squad.anchor.y) < siege.catalog.number("section_depth")
		else point.y
	)
	point = WaitingLine.along_wall(world, squad, point, -1.0)
	point = world.clamp_to_field(point)
	if squad.anchor.distance_to(point) <= SiegeOrders.WAIT_SLOT_REACH:
		squad.mode = SimSquad.Mode.HOLD
		squad.facing = Vector2.RIGHT
		return true
	SquadAI.move_for_siege(world, squad, point, SiegeOrders.WAIT_SLOT_REACH * 0.5)
	return true
