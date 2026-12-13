class_name SimUnit
extends RefCounted
## Per-instance state of one soldier. Shared stats live in [member def] (Type Object).
## Only the simulation mutates units; views read them.

enum State { IDLE, MOVING, ATTACKING, BRACING, DEAD, WITHDRAWING, ROUTING, FLED }

var id: int
var player_selectable: bool = true
var squad_id: int = -1
var slot_index: int = 0:
	set(value):
		slot_index = value
		soldier_dirty = true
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
var velocity: Vector2 = Vector2.ZERO  ## px/s measured over the last tick (used for aim lead)
var rampart_slot: Vector2 = Vector2.INF
var z: float = 0.0:  ## height above ground
	set(value):
		z = value
		_mark_target_dirty()
var slow_until: int = 0:
	set(value):
		slow_until = value
		soldier_dirty = true
var slow_factor: float = 1.0:
	set(value):
		slow_factor = value
		soldier_dirty = true
var hp: int
## Health when whole: the type's max_hp plus what a doctrine adds (0.18.0, DoctrineDrill).
var max_hp: int
var cursed_until: int = 0
var withdrawing: bool = false:
	set(value):
		withdrawing = value
		soldier_dirty = true
var state: State = State.IDLE:
	set(value):
		if target_mirror == null:
			state = value
			return
		var was_alive := is_alive()
		state = value
		if was_alive != is_alive():
			_mark_target_dirty()
var target_id: int = -1:
	set(value):
		target_id = value
		soldier_dirty = true
var cooldown_ticks: int = 0:
	set(value):
		cooldown_ticks = value
		soldier_dirty = true
var retarget_phase: int = 0:
	set(value):
		retarget_phase = value
		soldier_dirty = true
var run_ticks: int = 0  ## consecutive ticks of real movement (builds a cavalry charge)
var still_ticks: int = 0  ## consecutive ticks standing still (pikes need it to brace)
var engaged_ticks: int = 0:  ## > 0 while locked in melee
	set(value):
		engaged_ticks = value
		soldier_dirty = true
## Body separation: half of a push is applied at once, the other half (this) on the next
## tick, so a soldier in a crowd is nudged every tick instead of shoved every other tick.
var push_carry: Vector2 = Vector2.ZERO
## The rest of a push for two and three ticks later (Movement.PUSH_TICKS).
var push_later: Vector2 = Vector2.ZERO
var push_last: Vector2 = Vector2.ZERO
var shoved: Vector2 = Vector2.ZERO  ## the push applied in the last separation pass
## His squad squeezes through a friendly crowd (CrowdSqueeze): he slips through it.
var squeezing: bool = false
## Going round the line (Flanking): ticks held up short of the foe, until when he goes round
## and on which side of his squad (1 or -1).
var blocked_ticks: int = 0:
	set(value):
		blocked_ticks = value
		soldier_dirty = true
var blocked_gap: float = 0.0:
	set(value):
		blocked_gap = value
		soldier_dirty = true
var flank_until: int = -1000:
	set(value):
		flank_until = value
		soldier_dirty = true
var flank_side: int = 1:
	set(value):
		flank_side = value
		soldier_dirty = true
var grid_cell: Vector2i = Vector2i.ZERO  ## owned by SpatialHash
var in_grid: bool = false  ## owned by SpatialHash
var target_mirror: WeakRef  ## owned by SpatialHash
## Set by every write to the fields the native mirror keeps (the setters above): SoldierBatch
## then sends them again (NativeTargets version 3).
var soldier_dirty: bool = true


func _init(p_id: int, p_def: UnitDef, p_team: int, p_pos: Vector2) -> void:
	id = p_id
	def = p_def
	team = p_team
	pos = p_pos
	prev_pos = p_pos
	hp = p_def.max_hp
	max_hp = p_def.max_hp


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
