class_name BattleSnapshot
extends RefCounted
## What the moving pictures over the soldiers need from one simulated tick: marks over the
## soldiers (selection, hero rings, health bars), flyers, arrows and artillery flights.
## BattleFeedback takes it once per tick (or when the view moves to another cell) and draws
## every frame from it, so a frame that keeps away from the world while the background job
## still runs (BattleSession._hold_frame) still moves all of them. Nothing here refers to
## state the simulation changes later: positions and numbers are copied, arrows (recycled by
## ProjectilePool) are copied into a pool of their own, and artillery shots are never changed
## once they fly.

## Mark kinds, a bit each.
const HERO: int = 1
const FLYER: int = 2
const CAVALRY: int = 4
## A hero of the side the player commands: drawn with a crowned shield (HeroMarker).
const SHIELD: int = 8

var tick: int = -1
## The area the marks were taken for (snapped, like SoldierArt's cull).
var area := Rect2()

# Marks: one entry per soldier around the visible area.
var ids := PackedInt32Array()
var squads := PackedInt32Array()
var kinds := PackedInt32Array()
var radii := PackedFloat32Array()
## Remaining health share, 1 for an unhurt soldier (no bar).
var health := PackedFloat32Array()
var facings := PackedVector2Array()
var starts := PackedVector2Array()
var ends := PackedVector2Array()
var heights := PackedFloat32Array()

## Optional Android view indexes, in the same order as the full mark columns.
var indexed_marks: bool = false
var unselected_marks := PackedInt32Array()
var shield_marks := PackedInt32Array()

# Flyers, everywhere on the field (few, and FlyerArt draws them all).
var flyer_ids := PackedInt32Array()
var flyer_kinds: Array[StringName] = []
var flyer_starts := PackedVector2Array()
var flyer_ends := PackedVector2Array()
var flyer_heights := PackedFloat32Array()
var flyer_sides := PackedFloat32Array()

var arrows: Array[SimProjectile] = []
var arrow_count: int = 0
var shots: Array[SiegeShot] = []
var muzzles := PackedVector2Array()
## Screen-space copies. Holding a render frame never reads a tower owned by the sim worker.
var caster_decks: Array[TowerCasterArt.Deck] = []
## The side the player commands (0 defenders, 1 attackers).
var team: int = 0

var _caster_world: SimWorld
var _recent_casts: Dictionary[Vector2, SiegeShot] = {}
var _caster_muzzles: Dictionary[SiegeShot, Vector2] = {}


func reset() -> void:
	tick = -1
	area = Rect2()
	unselected_marks.clear()
	shield_marks.clear()
	caster_decks.clear()
	_recent_casts.clear()
	_caster_muzzles.clear()
	_caster_world = null


## Whether the world at [param world_tick] seen through [param cull] needs a new capture.
func stale(world_tick: int, cull: Rect2) -> bool:
	return world_tick != tick or cull != area


func capture(world: SimWorld, cull: Rect2, index_marks: bool = false) -> void:
	if _caster_world != world or tick > world.tick:
		_recent_casts.clear()
		_caster_muzzles.clear()
		_caster_world = world
	tick = world.tick
	area = cull
	team = int(world.attacker_controlled)
	indexed_marks = index_marks
	_capture_marks(world, cull)
	_capture_arrows(world)
	shots.clear()
	muzzles.resize(0)
	if world.siege != null:
		shots.assign(world.siege.shots)
		muzzles.resize(shots.size())
		_capture_casters(world)
		for i in shots.size():
			var shot := shots[i]
			muzzles[i] = _caster_muzzles.get(shot, Vector2.ZERO)
			if TowerCasterArt.index(shot.look) < 0:
				muzzles[i] = SiegeFlightArt.muzzle_offset(world.siege, shot)
	else:
		caster_decks.clear()
		_recent_casts.clear()
		_caster_muzzles.clear()


func _capture_casters(world: SimWorld) -> void:
	var siege := world.siege
	caster_decks.clear()
	for origin: Vector2 in _recent_casts.keys():
		if tick - _recent_casts[origin].start_tick >= TowerCasterArt.CAST_TICKS:
			_recent_casts.erase(origin)
	for shot: SiegeShot in _caster_muzzles.keys():
		if tick >= shot.hit_tick:
			_caster_muzzles.erase(shot)
	for shot in shots:
		if shot.team != 0 or shot.kind == SiegeShot.Target.RICOCHET:
			continue
		if TowerCasterArt.index(shot.look) < 0 or shot.start_tick > tick:
			continue
		if tick - shot.start_tick >= TowerCasterArt.CAST_TICKS:
			continue
		var previous: SiegeShot = _recent_casts.get(shot.origin)
		if previous == null or shot.start_tick > previous.start_tick:
			_recent_casts[shot.origin] = shot
	var light := BattleLight.at(world.front)
	for tower: SiegeTower in siege.towers.values():
		if tower.hp > 0 and TowerCasterArt.index(tower.profile.id) >= 0:
			_caster_deck(siege, tower, MarchFortress.tower_foot(siege, tower.site), light)
	for tower: SiegeTower in siege.works.towers:
		if tower.hp > 0 and TowerCasterArt.index(tower.profile.id) >= 0:
			_caster_deck(siege, tower, FieldWorksArt.tower_foot(siege, tower), light)


func _caster_deck(siege: SiegeBattle, tower: SiegeTower, foot: Vector2, light: Color) -> void:
	# Capture a launch anchor even when it started outside the viewport: during flight
	# the projectile must never snap when the camera pans or the tower is destroyed.
	var open_deck := WallTowerArt.shows(siege, tower)
	var width := INF if open_deck else TowerArt.module_width(siege, tower)
	var body := TowerArt.tower_body(foot, tower, width)
	var tone := Color("baa190") if tower.hp * 2 < tower.max_hp(siege.catalog) else Color.WHITE
	var kind := TowerCasterArt.index(tower.profile.id)
	var phase := posmod(tower.site, 47)
	var deck := TowerCasterArt.Deck.new(kind, body, tone * Color(light, 1.0), phase)
	if open_deck:
		deck.foot = foot
		deck.castle = WallTowerArt.sheet(siege.fortress)
	var shot: SiegeShot = _recent_casts.get(tower.point(siege.fortress))
	if shot != null and shot.look == tower.profile.id:
		deck.fired_at = shot.start_tick
		deck.side = TowerCasterArt.side_of(shot)
		if not _caster_muzzles.has(shot):
			var original := SiegeFlightArt.flight(shot, shot.start_tick)
			_caster_muzzles[shot] = TowerCasterArt.hand(deck, shot) - original
	else:
		# An accelerated worker can finish a point-blank shot before the next frame.
		# Elemental towers start this reload only on a real cast, never on a misfire.
		var elapsed := tick + SiegeWarfare.reload_ticks(siege.tower_rate, tower.profile.period)
		elapsed -= tower.ready_at
		if elapsed >= 0 and elapsed < TowerCasterArt.CAST_TICKS:
			if tower.ready_at > tower.sabotaged_until:
				deck.fired_at = tick - elapsed
				deck.side = -1.0 if tower.facing().x < 0.0 else 1.0
	if body.intersects(area):
		caster_decks.append(deck)


## Where soldier [param index] of the marks stands at [param alpha] (on screen, no smoothing).
func mark_position(index: int, alpha: float) -> Vector2:
	return BattleSpace.project(starts[index].lerp(ends[index], alpha), heights[index])


func _capture_marks(world: SimWorld, cull: Rect2) -> void:
	var units := world.units
	_resize_marks(units.size())
	var count := 0
	var last_squad: SimSquad
	unselected_marks.clear()
	shield_marks.clear()
	flyer_ids.resize(0)
	flyer_kinds.clear()
	flyer_starts.resize(0)
	flyer_ends.resize(0)
	flyer_heights.resize(0)
	flyer_sides.resize(0)
	var lift := BattleSpace.HEIGHT
	var projection := BattleSpace.PROJECTION
	var def: UnitDef
	var flyer := false
	var kind := 0
	for unit in units:
		# Soldiers of a squad stand together in the list and share all of this.
		if last_squad == null or last_squad.id != unit.squad_id or def != unit.def:
			last_squad = world.get_squad(unit.squad_id)
			def = unit.def
			flyer = def.flyer
			kind = _kind_of(unit)
		var pos := unit.pos
		var height := unit.z
		if flyer:
			flyer_ids.append(unit.id)
			flyer_kinds.append(def.id)
			flyer_starts.append(unit.prev_pos)
			flyer_ends.append(pos)
			flyer_heights.append(height)
			flyer_sides.append(last_squad.facing.x)
		# BattleSpace.project, written out: this line runs for every soldier on every tick.
		if not cull.has_point(projection * pos - Vector2(0.0, height * lift)):
			continue
		ids[count] = unit.id
		squads[count] = unit.squad_id
		kinds[count] = kind
		radii[count] = def.radius
		var hp := unit.hp
		var whole := unit.max_hp
		health[count] = float(hp) / float(whole) if hp < whole else 1.0
		if indexed_marks:
			# Read the stored float32 value just as the painter does, even for rounded HP.
			if (kind & HERO) != 0 or health[count] < 1.0:
				unselected_marks.append(count)
			if (kind & SHIELD) != 0:
				shield_marks.append(count)
		facings[count] = last_squad.facing
		starts[count] = unit.prev_pos
		ends[count] = pos
		heights[count] = height
		count += 1
	_resize_marks(count)


func _kind_of(unit: SimUnit) -> int:
	var kind := 0
	if unit.def.has_tag(&"hero"):
		kind |= HERO
		if HeroMarker.is_hero(unit, team):
			kind |= SHIELD
	if unit.def.flyer:
		kind |= FLYER
	if unit.def.has_tag(&"cavalry"):
		kind |= CAVALRY
	return kind


func _resize_marks(count: int) -> void:
	ids.resize(count)
	squads.resize(count)
	kinds.resize(count)
	radii.resize(count)
	health.resize(count)
	facings.resize(count)
	starts.resize(count)
	ends.resize(count)
	heights.resize(count)


## Arrows in flight, copied: the pool reuses a landed arrow for the next shot at once.
func _capture_arrows(world: SimWorld) -> void:
	var active := world.projectiles.active
	while arrows.size() < active.size():
		arrows.append(SimProjectile.new())
	arrow_count = active.size()
	for i in arrow_count:
		var source := active[i]
		var copy := arrows[i]
		copy.shooter_def = source.shooter_def
		copy.origin = source.origin
		copy.target = source.target
		copy.arc_height = source.arc_height
		copy.origin_height = source.origin_height
		copy.target_height = source.target_height
		copy.launch_tick = source.launch_tick
		copy.arrive_tick = source.arrive_tick
