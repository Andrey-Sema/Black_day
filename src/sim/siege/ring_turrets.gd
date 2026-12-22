class_name RingTurrets
extends RefCounted
## A castle's original corner towers and gatehouse turrets. They occupy ground and
## can be destroyed separately from the curtains. No purchasable tower profile is changed.

const SAVE_KEY: String = "ring_turret_hp"
## Separate negative ID namespace from field works, whose IDs start at -1.
const FIRST_SITE: int = -200000
const SHOTS: int = 2
const CORNER_WIDTH: float = 56.0
const GATEHOUSE_WIDTH: float = 28.0
## A drawn tower of this radius (px) counts as a great one.
const GREAT_RADIUS: float = 42.0
## A tower of the court stands while a wall within this of its foot does (CourtArt.standing).
const GUARD_TOUCH: float = 3.0


## A tower at the end of a wall within the court (CastleShape.guards): it shoots all round at
## the enemies who are inside.
class Guard:
	var at: Vector2
	var great: bool
	var ready_at: int = 0



var act_id: int
var plan: Array[RingTurretLayout.Placed]
var corner_art: Array[RingTurretLayout.Placed]
var towers: Array[SiegeTower] = []
## The castle's other drawn towers (CastleShape.towers): part of the wall they stand in, they
## have no health of their own and shoot while that wall stands and is not captured.
var flanks: Array[SiegeTower] = []
var guards: Array[Guard] = []
var gatehouses: Dictionary[int, SiegeTower] = {}
var _works: FieldWorks
## The archer at a window: of a great tower, of a small one.
var _emitters: Array[SimUnit] = []
var _targets: Array[SimUnit] = []
var _height: float
var _window: float


func _init(siege: SiegeBattle, p_act: int) -> void:
	act_id = RingTurretLayout.act_key(p_act)
	_works = siege.works
	var wall := siege.fortress
	plan = RingTurretLayout.live_positions(wall, act_id)
	corner_art = plan.slice(0, RingTurretLayout.CORNER_CELLS.size())
	for row in plan:
		var profile := SiegeProfile.new()
		profile.id = &"ring_turret"
		profile.title = "Castle turret"
		profile.mode = &"arrow"
		profile.hp = roundi(
			siege.catalog.number("ring_corner_hp" if row.pennon else "ring_gatehouse_hp")
		)
		profile.arc = 180.0
		profile.arc_cos = -0.0001  # exact lateral shots are legal
		var tower := SiegeTower.new(row.section, profile, FIRST_SITE - row.phase)
		tower.set_ground(row.ground, wall)
		tower.orient(row.outward)
		tower.ring_turret = true
		tower.ring_court = wall.courtyard_bounds()
		tower.ring_width = CORNER_WIDTH if row.pennon else GATEHOUSE_WIDTH
		towers.append(tower)
		if row.cell == "gate" and not gatehouses.has(row.section):
			gatehouses[row.section] = tower
	_flank_towers(siege)
	_works.ring_towers = towers
	_works.revision += 1
	_height = siege.catalog.number("corner_archer_height")
	_window = siege.catalog.number("corner_window_reach")


func _flank_towers(siege: SiegeBattle) -> void:
	var ring := siege.fortress.ring
	var shape := siege.catalog.castle(ring.shape_id) if ring.shape_id > 0 else null
	if shape == null:
		return
	var middle := Vector2(
		(ring.rear_x + siege.fortress.x) * 0.5, (ring.north_y + ring.south_y) * 0.5
	)
	var starts: Array[int] = [0, ring.side_pieces, ring.pieces.size() - ring.side_pieces]
	var outward: Array[Vector2] = [Vector2.UP, Vector2.LEFT, Vector2.DOWN]
	for row in shape.guards:
		var guard := Guard.new()
		guard.at = middle + Vector2(row.x, row.y)
		guard.great = row.z > 0.0
		guards.append(guard)
	for watch in shape.towers:
		var profile := SiegeProfile.new()
		profile.id = &"ring_turret"
		profile.mode = &"arrow"
		profile.hp = 1  # it falls with its wall
		profile.arc = 180.0
		profile.arc_cos = -0.0001
		var piece := ring.pieces[starts[watch.run] + watch.module]
		var tower := SiegeTower.new(
			piece.index, profile, FIRST_SITE - towers.size() - flanks.size()
		)
		tower.ground = middle + watch.at
		tower.orient(outward[watch.run])
		tower.ring_turret = true
		tower.ring_court = siege.fortress.courtyard_bounds()
		tower.ring_width = watch.radius
		flanks.append(tower)


## A great tower strikes harder and a little oftener than an archer, a small one seldomer.
func great(tower: SiegeTower) -> bool:
	if towers.has(tower):
		return plan[FIRST_SITE - tower.site].pennon
	return tower.ring_width >= GREAT_RADIUS


## The archer type at the windows of a great (or a small) tower, from the side's own archer.
static func shooter(catalog: SiegeCatalog, archer: UnitDef, of_great: bool) -> UnitDef:
	var size := "great" if of_great else "small"
	var def := archer.scaled(
		100, 100, 100, roundi(catalog.number("%s_tower_damage_percent" % size))
	)
	def.attack_interval_ticks = roundi(
		archer.attack_interval_ticks * catalog.number("%s_tower_period_percent" % size) / 100.0
	)
	return def


static func install(siege: SiegeBattle, act: int = 0, saved: Variant = null) -> void:
	if siege.fortress.ring == null:
		return
	siege.ring_turrets = RingTurrets.new(siege, act)
	if saved != null:
		siege.ring_turrets.restore(saved)
	refresh_overlap(siege)


static func refresh_overlap(siege: SiegeBattle) -> void:
	if siege.ring_turrets != null:
		siege.ring_turrets.sync_overlap(siege)


func arm(world: SimWorld) -> void:
	var archer := world.db.get_unit(CornerWatch.SHOOTER)
	if world.army_balance:
		archer = SideStats.def_for(world, archer, 0)
	_emitters.clear()
	for of_great: bool in [true, false]:
		var def := shooter(world.siege.catalog, archer, of_great)
		_emitters.append(SimUnit.new(-1, def, 0, Vector2.ZERO))
	for tower in towers + flanks:
		var def := _emitters[0 if great(tower) else 1].def
		tower.profile.damage = def.damage
		tower.profile.reach = def.attack_range
		tower.profile.period = def.attack_interval_ticks


func stands(index: int) -> bool:
	return (
		index >= 0
		and index < towers.size()
		and towers[index].hp > 0
		and not towers[index].ring_masked
	)


func by_site(site: int) -> SiegeTower:
	var index := FIRST_SITE - site
	return towers[index] if index >= 0 and index < towers.size() else null


## Paid emplacements win an overlap, without losing the original tower's independent HP.
## A hidden turret cannot collide, be targeted or fire; removal of the work unmasks it.
func sync_overlap(siege: SiegeBattle) -> void:
	var count := 0
	var changed := false
	for fixed in towers:
		var footprint := _works.tower_rect(fixed)
		var blocked := false
		for tower: SiegeTower in siege.towers.values():
			if tower.hp > 0 and footprint.grow(18.0).has_point(tower.point(siege.fortress)):
				blocked = true
				break
		if not blocked:
			for tower in _works.towers:
				if tower.hp > 0 and footprint.intersects(_works.tower_rect(tower)):
					blocked = true
					break
		changed = changed or fixed.ring_masked != blocked
		fixed.ring_masked = blocked
		count += int(not blocked and fixed.hp > 0)
	if changed or count != _works.standing_ring:
		_works.standing_ring = count
		_works.revision += 1


## Restoring a ruined footprint must not trap a soldier or overlap other work.
static func repair_blocker(siege: SiegeBattle, tower: SiegeTower, world: SimWorld = null) -> String:
	if tower == null:
		return "There is no tower here."
	if siege.fortress.segment(tower.section).captured:
		return "This section is captured."
	if tower.hp >= tower.max_hp(siege.catalog):
		return "This section is already repaired."
	if world != null and (tower.heat_until > world.tick or tower.struck_until > world.tick):
		return "This tower cannot be repaired yet."
	if tower.ring_masked:
		return "The site is occupied."
	var area := siege.works.tower_rect(tower)
	if tower.hp == 0:
		# solids also includes the curtain, whose masonry deliberately meets these foundations.
		for wall in siege.works.walls:
			if area.intersects(siege.works.wall_rect(wall)):
				return "The site is occupied."
		for building in siege.works.buildings:
			if building.hp > 0 and area.intersects(SiegeBuilding.footprint(building.point)):
				return "The site is occupied."
		if world != null:
			for unit in world.units:
				if (
					unit.is_alive()
					and not unit.def.flyer
					and unit.z <= 0.0
					and area.grow(unit.def.radius).has_point(unit.pos)
				):
					return "The site is occupied."
	return ""


static func mend(siege: SiegeBattle, tower: SiegeTower, amount: int) -> void:
	tower.hp = mini(tower.max_hp(siege.catalog), tower.hp + amount)
	refresh_overlap(siege)


func fire(world: SimWorld, siege: SiegeBattle) -> void:
	if _emitters.is_empty():
		arm(world)
	for tower in towers:
		_fire(world, siege, tower, _emitters[0 if great(tower) else 1])
	for tower in flanks:
		_fire_flank(world, siege, tower)
	for guard in guards:
		_fire_guard(world, siege, guard)


func _fire_flank(world: SimWorld, siege: SiegeBattle, tower: SiegeTower) -> void:
	if _emitters.is_empty():
		arm(world)
	if siege.fortress.segment(tower.section).hp > 0:
		_fire(world, siege, tower, _emitters[0 if great(tower) else 1])


func guard_stands(siege: SiegeBattle, guard: Guard) -> bool:
	var touch := siege.fortress.half_width + GUARD_TOUCH
	for wall in siege.works.walls:
		if siege.works.wall_rect(wall).grow(touch).has_point(guard.at):
			return true
	return false


func _fire_guard(world: SimWorld, siege: SiegeBattle, guard: Guard) -> void:
	if world.tick < guard.ready_at:
		return
	guard.ready_at = world.tick + SquadAI.RETARGET_PERIOD
	var emitter := _emitters[0 if guard.great else 1]
	var target := _target(world, guard.at, emitter.def, null)
	if target != null and guard_stands(siege, guard):
		_volley(world, guard.at, emitter, target, Rect2())
		guard.ready_at = world.tick + emitter.def.attack_interval_ticks


func _fire(world: SimWorld, siege: SiegeBattle, tower: SiegeTower, emitter: SimUnit) -> void:
	if tower.hp <= 0 or tower.ring_masked or world.tick < tower.ready_at:
		return
	var anchor := siege.fortress.segment(tower.section)
	if anchor.captured:
		tower.ready_at = world.tick + SquadAI.RETARGET_PERIOD
		return
	var target := _target(world, tower.ground, emitter.def, tower)
	if target == null:
		tower.ready_at = world.tick + SquadAI.RETARGET_PERIOD
		return
	_volley(world, tower.ground, emitter, target, tower.ring_court)
	tower.ready_at = world.tick + tower.profile.period


## Two arrows from the windows of the tower at [param at]; none may land in [param clear].
func _volley(
	world: SimWorld, at: Vector2, emitter: SimUnit, target: SimUnit, clear: Rect2
) -> void:
	var face := at.direction_to(target.pos)
	for shot in SHOTS:
		var side := float(shot * 2 - 1) * CornerWatch.WINDOW_SPREAD
		emitter.pos = at + face * _window + face.orthogonal() * side
		emitter.z = _height - float(shot) * CornerWatch.WINDOW_STEP
		if clear.has_area() and FieldWorks._entry(clear, emitter.pos, target.pos) >= 0.0:
			emitter.pos = at
		Combat.fire(world, emitter, target, clear)


## The nearest enemy before the face of [param tower], or (without one) anywhere in the court.
func _target(world: SimWorld, base: Vector2, def: UnitDef, tower: SiegeTower) -> SimUnit:
	var reach := def.attack_range
	var court := towers[0].ring_court
	_targets.clear()
	world.grid.query_opponents(base, reach + def.radius + world.max_body_radius, 0, _targets)
	var best: SimUnit
	var nearest := reach
	for unit in _targets:
		if unit.team != 1 or not unit.is_alive():
			continue
		if not (court.has_point(unit.pos) if tower == null else tower.covers(base, unit.pos)):
			continue
		var gap := CombatRules.gap_between(base, def.radius, unit.pos, unit.def.radius)
		if gap < nearest or (gap == nearest and (best == null or unit.id < best.id)):
			nearest = gap
			best = unit
	return best


func restore(raw: Variant) -> void:
	if not valid(raw):
		return
	for index in towers.size():
		var saved: Variant = (raw as Dictionary).get(str(index))
		if saved != null:
			towers[index].hp = mini(towers[index].hp, DataConvert.to_int(saved))


func valid(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var rows := raw as Dictionary
	for key: Variant in rows:
		if not key is String or not str(key).is_valid_int():
			return false
		var index := str(key).to_int()
		if index < 0 or index >= towers.size() or str(index) != key:
			return false
		var value := DataConvert.to_float(rows[key], -1)
		if value < 0 or value > towers[index].profile.hp or floorf(value) != value:
			return false
	return true


func snapshot() -> Dictionary:
	var health := {}
	for index in towers.size():
		health[str(index)] = towers[index].plain_hp()
	return health


func checksum() -> int:
	var state := []
	for tower in towers:
		state.append([tower.site, tower.ground, tower.hp, tower.ready_at, tower.ring_masked])
	for tower in flanks:
		state.append(tower.ready_at)
	for guard in guards:
		state.append(guard.ready_at)
	return hash(state)
