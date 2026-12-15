class_name SoldierBatch
extends RefCounted
## UnitAI.update for a whole squad in one C++ call (NativeTargets.soldiers,
## native/src/native_soldiers.cpp; docs/CPP_MODULES.md, section 12), on the open field.
##
## Inside one squad the soldiers do not depend on each other: a soldier searches for and steps
## towards enemies only, and no enemy moves while his squad is updated. The kernel takes the
## soldiers in member order and hands back, untouched, the first one only GDScript can update
## (a blow, a shooter, a wounded man falling back, anything off the mirror). GDScript updates
## him with the reference (UnitAI) and the kernel goes on from the next soldier. The battle is
## the same, bit for bit (tests/sim/test_native_soldiers.gd); without the library, in a siege,
## on water or on a front, every soldier goes through UnitAI as before.

## Input header (native_soldiers.cpp, enum Header).
const TICK: int = 0
const IN_CONTACT: int = 1
const HOLD_GROUND: int = 2
const BRACE_MODE: int = 3
const ORDER_NONE: int = 4
const FLANK_SQUAD: int = 5
const MARCHING: int = 6
const FLEEING: int = 7
const STANDING: int = 8
const PACE: int = 9
const FILES: int = 10
const RIGHT_X: int = 11
const RIGHT_Y: int = 12
const SPACING: int = 13
const ANCHOR_X: int = 14
const ANCHOR_Y: int = 15
const FACING_X: int = 16
const FACING_Y: int = 17
const MORALE: int = 18
const MAX_RADIUS: int = 19
const MAX_BODY_RADIUS: int = 20
const MIN_X: int = 21
const MIN_Y: int = 22
const END_X: int = 23
const END_Y: int = 24
const COUNT: int = 25
const SETTLE_CANDIDATE: int = 26
const SQUAD_RANGE: int = 27
const AT_WILL: int = 28
const ENEMY_COUNT: int = 29
const ENEMIES_LISTED: int = 30
const HEADER: int = 31
## Numbers per soldier in the input (enum Member).
const STRIDE: int = 20
## The result (enums Result, Output): stop, stirred, rows, then a row per changed soldier.
const RESULT_STOP: int = 0
const RESULT_STIRRED: int = 1
const RESULT_ROWS: int = 2
const RESULT_HEADER: int = 3
const OUT_STRIDE: int = 12
## Bits of the result's change mask (enum Changed).
const CHANGED_POS: int = 1
const CHANGED_STATE: int = 2
const CHANGED_TARGET: int = 4
const CHANGED_COOLDOWN: int = 8
const CHANGED_ENGAGED: int = 16
const CHANGED_BLOCKED: int = 32
const CHANGED_FLANK: int = 64

## Switched off to compare with the reference (UnitAI for every soldier).
static var enabled: bool = true

## Diagnostics: kernel calls, soldiers it updated, soldiers it handed back to GDScript.
var calls: int = 0
var stepped: int = 0
var handed_back: int = 0

var _mirror: TargetMirror
var _input := PackedFloat64Array()


## The batch of a new world, or null without a mirror (no library, --no-native) or when the
## library does not step soldiers.
static func create(mirror: TargetMirror) -> SoldierBatch:
	if not enabled or mirror == null:
		return null
	var constants := PackedFloat64Array(
		[
			UnitAI.LEASH,
			UnitAI.RETARGET_PERIOD,
			UnitAI.BACKUP_REACH,
			UnitAI.CATCH_UP_SPEED,
			UnitAI.CATCH_UP_GAP,
			UnitAI.SLOT_REST,
			UnitAI.SLOT_YIELD,
			UnitAI.STICKY_REACH,
			Movement.SETTLED_TICKS,
			SimWorld.TICK_RATE,
			Flanking.BLOCKED_TICKS,
			Flanking.FLANK_TICKS,
			Flanking.COOLDOWN_TICKS,
			Flanking.LEASH,
			Flanking.SEARCH,
			Flanking.SIDESTEP,
			SimUnit.State.IDLE,
			SimUnit.State.MOVING,
			SimUnit.State.ATTACKING,
			SimUnit.State.BRACING,
			SimUnit.State.DEAD,
			SimUnit.State.FLED,
			STRIDE,
		]
	)
	if not mirror.configure_soldiers(constants):
		return null
	var batch := SoldierBatch.new()
	batch._mirror = mirror
	return batch


## Whether the kernel can step this world's soldiers at all: an open field. A siege (walls,
## gates, works, lines of fire), water and a front steer soldiers in GDScript.
static func fits(world: SimWorld) -> bool:
	return world.siege == null and world.water == null and world.front == null


## A siege, water or a front: the kernel never takes these soldiers. Its mirror goes too
## (moves stop queueing), unless the world asked for per-soldier native search. Returns null.
static func retire(world: SimWorld) -> SoldierBatch:
	if (
		SiegeSoldiers.enabled
		and world.siege != null
		and world.water == null
		and world.front == null
	):
		world.siege_soldiers = SiegeSoldiers.create(world.soldier_batch, world.grid.target_mirror)
	world.soldier_batch = null
	var mirror := world.grid.target_mirror
	if mirror != null and not mirror.searches and world.siege_soldiers == null:
		world.grid.target_mirror = null
	return null


## Whether the kernel may take this squad's soldiers (in a world that fits). Everything else
## is GDScript's: squads on a wall, focused attacks (the order's own target rules), routs.
static func takes(world: SimWorld, squad: SimSquad) -> bool:
	return (
		squad.wall_section < 0
		and squad.order != SimSquad.Order.ATTACK
		and not (world.morale != null and squad.routed)
		and not squad.members.is_empty()
	)


## UnitAI.update for every member of [param squad], as SquadCadence.soldiers did it. Returns
## whether the squad stays settled ([param settled]: it may settle at all).
func update(
	world: SimWorld, squad: SimSquad, query: Array[SimUnit], marching: bool, settled: bool
) -> bool:
	var members := squad.members
	var count := members.size()
	_gather(world, squad, marching, settled)
	var grid := world.grid
	var still_settled := settled
	var start := 0
	while start < count:
		if not _mirror.flush():
			return _reference(world, squad, query, marching, start, still_settled)
		var result := _mirror.soldiers(_input, start)
		calls += 1
		var stop := int(result[RESULT_STOP])
		var rows := int(result[RESULT_ROWS]) if result.size() >= RESULT_HEADER else -1
		if (
			stop < start
			or stop > count
			or rows < 0
			or result.size() != RESULT_HEADER + rows * OUT_STRIDE
		):
			return _reference(world, squad, query, marching, start, still_settled)
		if result[RESULT_STIRRED] != 0.0:
			still_settled = false
		apply_rows(members, grid, result, RESULT_HEADER, rows)
		stepped += stop - start
		if stop == count:
			break
		var member := members[stop]
		UnitAI.update(world, member, squad, query, marching)
		handed_back += 1
		if still_settled and (member.pos != member.prev_pos or not UnitAI.at_rest(member)):
			still_settled = false
		start = stop + 1
	return still_settled


static func apply_rows(
	members: Array[SimUnit], grid: SpatialHash, result: PackedFloat64Array, row: int, rows: int
) -> void:
	for i in rows:
		var member := members[int(result[row])]
		var mask := int(result[row + 1])
		# The mirror already holds these values: writing them back must not mark the
		# soldier (a mark made by someone else since the gather stays).
		var dirty := member.soldier_dirty
		if mask & CHANGED_STATE:
			member.state = int(result[row + 2]) as SimUnit.State
		if mask & CHANGED_TARGET:
			member.target_id = int(result[row + 3])
		if mask & CHANGED_COOLDOWN:
			member.cooldown_ticks = int(result[row + 4])
		if mask & CHANGED_ENGAGED:
			member.engaged_ticks = int(result[row + 5])
		if mask & CHANGED_BLOCKED:
			member.blocked_ticks = int(result[row + 6])
			member.blocked_gap = result[row + 7]
		if mask & CHANGED_FLANK:
			member.flank_until = int(result[row + 8])
			member.flank_side = int(result[row + 9])
		member.soldier_dirty = dirty
		if mask & CHANGED_POS:
			member.pos = Vector2(result[row + 10], result[row + 11])
			grid.move(member, true)
		row += OUT_STRIDE


func pack_siege(
	world: SimWorld, squad: SimSquad, marching: bool, settle: bool, start: int
) -> PackedFloat64Array:
	_gather(world, squad, marching, settle, start)
	return _input


func _gather(
	world: SimWorld, squad: SimSquad, marching: bool, settle: bool, start: int = 0
) -> void:
	var members := squad.members
	var count := members.size()
	var tick := world.tick
	# Shooters pick from the squad their squad engages (UnitAI._nearest_in_squad).
	var listed := not marching and squad.def.is_ranged()
	var enemy := world.get_squad(squad.target_squad_id) if listed else null
	var enemies := enemy.members.size() if enemy != null else 0
	_input.resize(HEADER + count * STRIDE + enemies)
	_input[TICK] = tick
	_input[IN_CONTACT] = (
		1.0 if squad.mode == SimSquad.Mode.ENGAGE or squad.mode == SimSquad.Mode.BRACE else 0.0
	)
	_input[HOLD_GROUND] = 1.0 if squad.stance == SimSquad.Stance.HOLD_GROUND else 0.0
	_input[BRACE_MODE] = 1.0 if squad.mode == SimSquad.Mode.BRACE else 0.0
	_input[ORDER_NONE] = 1.0 if squad.order == SimSquad.Order.NONE else 0.0
	# Flanking.allowed without its per-soldier part (the kernel's melee soldiers pass it).
	var flank := (
		(squad.mode == SimSquad.Mode.ENGAGE or squad.mode == SimSquad.Mode.HOLD)
		and squad.stance != SimSquad.Stance.HOLD_GROUND
		and squad.wall_section < 0
		and squad.order != SimSquad.Order.RETREAT
	)
	_input[FLANK_SQUAD] = 1.0 if flank else 0.0
	_input[MARCHING] = 1.0 if marching else 0.0
	_input[FLEEING] = 1.0 if UnitAI.disengaging(squad) else 0.0
	_input[STANDING] = 1.0 if squad.anchor == squad.prev_anchor else 0.0
	_input[PACE] = squad.pace()
	_input[FILES] = squad.slot_files()
	var right := squad.slot_right()
	_input[RIGHT_X] = right.x
	_input[RIGHT_Y] = right.y
	_input[SPACING] = squad.spacing()
	_input[ANCHOR_X] = squad.anchor.x
	_input[ANCHOR_Y] = squad.anchor.y
	_input[FACING_X] = squad.facing.x
	_input[FACING_Y] = squad.facing.y
	_input[MORALE] = 1.0 if world.morale != null else 0.0
	_input[MAX_RADIUS] = world.max_radius
	_input[MAX_BODY_RADIUS] = world.max_body_radius
	_input[MIN_X] = world.bounds.position.x
	_input[MIN_Y] = world.bounds.position.y
	var end := world.bounds.end
	_input[END_X] = end.x
	_input[END_Y] = end.y
	_input[COUNT] = count
	_input[SETTLE_CANDIDATE] = 1.0 if settle else 0.0
	_input[SQUAD_RANGE] = squad.attack_range()
	_input[AT_WILL] = 1.0 if squad.fire_mode == SimSquad.FireMode.AT_WILL else 0.0
	_input[ENEMY_COUNT] = enemies
	_input[ENEMIES_LISTED] = 1.0 if listed else 0.0
	# A handed-back soldier can now be dirty. Do not consume its mark when re-packing
	# only the suffix: the kernel has not seen the effects of the reference update.
	var at := HEADER + start * STRIDE
	for index in range(start, count):
		var member := members[index]
		_input[at] = member.id
		_input[at + 1] = member.state
		_input[at + 2] = member.still_ticks
		if (
			world.siege_soldiers != null
			and (member.rampart_slot.is_finite() or member.def.burrower)
		):
			_input[at + 2] = -1
		var shoved := member.shoved
		_input[at + 3] = shoved.x
		_input[at + 4] = shoved.y
		if member.soldier_dirty:
			# The mirror keeps these between ticks; send them only when GDScript changed one.
			member.soldier_dirty = false
			_input[at + 5] = 1.0
			_input[at + 6] = member.cooldown_ticks
			_input[at + 7] = member.engaged_ticks
			_input[at + 8] = member.target_id
			_input[at + 9] = member.slot_index
			_input[at + 10] = member.retarget_phase
			_input[at + 11] = 1.0 if member.withdrawing else 0.0
			_input[at + 12] = member.slow_factor
			_input[at + 13] = member.slow_until
			_input[at + 14] = member.blocked_ticks
			_input[at + 15] = member.blocked_gap
			_input[at + 16] = member.flank_until
			_input[at + 17] = member.flank_side
		else:
			_input[at + 5] = 0.0
		if settle:
			var prev := member.prev_pos
			_input[at + 18] = prev.x
			_input[at + 19] = prev.y
		at += STRIDE
	if enemies > 0:
		for other in enemy.members:
			_input[at] = other.id
			at += 1


## The rest of the squad on the GDScript reference (the mirror refused an update).
static func _reference(
	world: SimWorld,
	squad: SimSquad,
	query: Array[SimUnit],
	marching: bool,
	start: int,
	settled: bool
) -> bool:
	var still_settled := settled
	var members := squad.members
	for index in range(start, members.size()):
		var member := members[index]
		member.soldier_dirty = true  # the gather may have sent fields the kernel never took
		UnitAI.update(world, member, squad, query, marching)
		if still_settled and (member.pos != member.prev_pos or not UnitAI.at_rest(member)):
			still_settled = false
	return still_settled
