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

var act_id: int
var plan: Array[RingTurretLayout.Placed]
var corner_art: Array[RingTurretLayout.Placed]
var towers: Array[SiegeTower] = []
var gatehouses: Dictionary[int, SiegeTower] = {}
var _works: FieldWorks
var _emitter: SimUnit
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
	_works.ring_towers = towers
	_works.revision += 1
	_height = siege.catalog.number("corner_archer_height")
	_window = siege.catalog.number("corner_window_reach")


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
	_emitter = SimUnit.new(-1, archer, 0, Vector2.ZERO)
	for tower in towers:
		tower.profile.damage = archer.damage
		tower.profile.reach = archer.attack_range
		tower.profile.period = archer.attack_interval_ticks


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
	if _emitter == null:
		arm(world)
	for tower in towers:
		if tower.hp <= 0 or tower.ring_masked or world.tick < tower.ready_at:
			continue
		var anchor := siege.fortress.segment(tower.section)
		if anchor.captured:
			tower.ready_at = world.tick + SquadAI.RETARGET_PERIOD
			continue
		var target := _target(world, tower)
		if target == null:
			tower.ready_at = world.tick + SquadAI.RETARGET_PERIOD
			continue
		var face := tower.ground.direction_to(target.pos)
		for shot in SHOTS:
			var side := float(shot * 2 - 1) * CornerWatch.WINDOW_SPREAD
			_emitter.pos = tower.ground + face * _window + face.orthogonal() * side
			_emitter.z = _height - float(shot) * CornerWatch.WINDOW_STEP
			if FieldWorks._entry(tower.ring_court, _emitter.pos, target.pos) >= 0.0:
				_emitter.pos = tower.ground
			Combat.fire(world, _emitter, target, tower.ring_court)
		tower.ready_at = world.tick + tower.profile.period


func _target(world: SimWorld, tower: SiegeTower) -> SimUnit:
	var reach := tower.profile.reach
	var base := tower.ground
	_targets.clear()
	world.grid.query_opponents(
		base, reach + _emitter.def.radius + world.max_body_radius, 0, _targets
	)
	var best: SimUnit
	var nearest := reach
	for unit in _targets:
		if unit.team != 1 or not unit.is_alive() or not tower.covers(base, unit.pos):
			continue
		var gap := CombatRules.gap_between(base, _emitter.def.radius, unit.pos, unit.def.radius)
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
	return hash(state)
