class_name SimUnit
extends RefCounted
## Per-instance state of one soldier. Shared stats live in [member def] (Type Object).
## Only the simulation mutates units; views read them.

enum State { IDLE, MOVING, ATTACKING, BRACING, DEAD, WITHDRAWING, ROUTING, FLED }

var id: int
var squad_id: int = -1
var slot_index: int = 0
var def: UnitDef:
	set(value):
		def = value
		_mark_target_dirty()
var team: int:
	set(value):
		team = value
		_mark_target_dirty()
var pos: Vector2  ## x = along the battlefield, y = depth
var prev_pos: Vector2  ## position at the previous tick, for render interpolation
## px/s measured over the last tick (used for aim lead).
var velocity: Vector2 = Vector2.ZERO:
	get:
		return velocity if _motion == null else _motion.velocity[motion_row]
	set(value):
		if _motion == null:
			velocity = value
		else:
			_motion.velocity[motion_row] = value
var rampart_slot: Vector2 = Vector2.INF
var z: float = 0.0:  ## height above ground
	set(value):
		z = value
		_mark_target_dirty()
var slow_until: int = 0
var slow_factor: float = 1.0
var hp: int
## Health when whole: the type's max_hp plus what a doctrine adds (0.18.0, DoctrineDrill).
var max_hp: int
var cursed_until: int = 0
var withdrawing: bool = false
var state: State = State.IDLE:
	set(value):
		if target_mirror == null:
			state = value
			return
		var was_alive := is_alive()
		state = value
		if was_alive != is_alive():
			_mark_target_dirty()
var target_id: int = -1
var cooldown_ticks: int = 0
var retarget_phase: int = 0
## Consecutive ticks of real movement (builds a cavalry charge).
var run_ticks: int = 0:
	get:
		return run_ticks if _motion == null else _motion.run[motion_row]
	set(value):
		if _motion == null:
			run_ticks = value
		else:
			_motion.run[motion_row] = value
## Consecutive ticks standing still (pikes need it to brace).
var still_ticks: int = 0:
	get:
		return still_ticks if _motion == null else _motion.still[motion_row]
	set(value):
		if _motion == null:
			still_ticks = value
		else:
			_motion.still[motion_row] = value
var engaged_ticks: int = 0  ## > 0 while locked in melee
## Body separation: half of a push is applied at once, the other half (this) on the next
## tick, so a soldier in a crowd is nudged every tick instead of shoved every other tick.
var push_carry: Vector2 = Vector2.ZERO
## The rest of a push for two and three ticks later (Movement.PUSH_TICKS).
var push_later: Vector2 = Vector2.ZERO
var push_last: Vector2 = Vector2.ZERO
var shoved: Vector2 = Vector2.ZERO  ## the push applied in the last separation pass
## Going round the line (Flanking): ticks held up short of the foe, until when he goes round
## and on which side of his squad (1 or -1).
var blocked_ticks: int = 0
var blocked_gap: float = 0.0
var flank_until: int = -1000
var flank_side: int = 1
var grid_cell: Vector2i = Vector2i.ZERO  ## owned by SpatialHash
var in_grid: bool = false  ## owned by SpatialHash
var target_mirror: WeakRef  ## owned by SpatialHash
var motion_row: int = -1  ## internal handle, owned by SimWorld
var _motion: MotionColumns


func _init(
	p_id: int, p_def: UnitDef, p_team: int, p_pos: Vector2, motion: MotionColumns = null
) -> void:
	id = p_id
	def = p_def
	team = p_team
	pos = p_pos
	prev_pos = p_pos
	hp = p_def.max_hp
	max_hp = p_def.max_hp
	if motion != null:
		motion_row = motion.allocate(velocity, run_ticks, still_ticks)
		_motion = motion


## Lifecycle hook for SimWorld's compaction, including routed units that leave the field.
func detach_motion() -> void:
	if _motion == null:
		return
	var last_velocity := velocity
	var last_run := run_ticks
	var last_still := still_ticks
	_motion.release(motion_row)
	motion_row = -1
	_motion = null
	# A temporary object reference (such as a test fixture) must not alias a reused row.
	velocity = last_velocity
	run_ticks = last_run
	still_ticks = last_still


func _mark_target_dirty() -> void:
	if target_mirror == null:
		return
	var mirror := target_mirror.get_ref() as TargetMirror
	if mirror != null:
		mirror.mark(self)


func is_alive() -> bool:
	return state != State.DEAD and state != State.FLED


func is_engaged() -> bool:
	return engaged_ticks > 0
