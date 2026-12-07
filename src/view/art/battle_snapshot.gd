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
## The side the player commands (0 defenders, 1 attackers).
var team: int = 0


func reset() -> void:
	tick = -1
	area = Rect2()
	unselected_marks.clear()
	shield_marks.clear()


## Whether the world at [param world_tick] seen through [param cull] needs a new capture.
func stale(world_tick: int, cull: Rect2) -> bool:
	return world_tick != tick or cull != area


func capture(world: SimWorld, cull: Rect2, index_marks: bool = false) -> void:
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
		for i in shots.size():
			muzzles[i] = SiegeFlightArt.muzzle_offset(world.siege, shots[i])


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
	for unit in units:
		var flyer := unit.def.flyer
		if flyer:
			flyer_ids.append(unit.id)
			flyer_kinds.append(unit.def.id)
			flyer_starts.append(unit.prev_pos)
			flyer_ends.append(unit.pos)
			flyer_heights.append(unit.z)
			flyer_sides.append(world.get_squad(unit.squad_id).facing.x)
		if not cull.has_point(BattleSpace.project(unit.pos, unit.z)):
			continue
		var kind := 0
		if unit.def.has_tag(&"hero"):
			kind |= HERO
			if HeroMarker.is_hero(unit, team):
				kind |= SHIELD
		if flyer:
			kind |= FLYER
		if unit.def.has_tag(&"cavalry"):
			kind |= CAVALRY
		ids[count] = unit.id
		squads[count] = unit.squad_id
		kinds[count] = kind
		radii[count] = unit.def.radius
		var whole := unit.max_hp
		health[count] = float(unit.hp) / float(whole) if unit.hp < whole else 1.0
		if indexed_marks:
			# Read the stored float32 value just as the painter does, even for rounded HP.
			if (kind & HERO) != 0 or health[count] < 1.0:
				unselected_marks.append(count)
			if (kind & SHIELD) != 0:
				shield_marks.append(count)
		if indexed_marks:
			# The snapshot is taken between sim jobs; adjacent members share this facing.
			if last_squad == null or last_squad.id != unit.squad_id:
				last_squad = world.get_squad(unit.squad_id)
			facings[count] = last_squad.facing
		else:
			facings[count] = world.get_squad(unit.squad_id).facing
		starts[count] = unit.prev_pos
		ends[count] = unit.pos
		heights[count] = unit.z
		count += 1
	_resize_marks(count)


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
