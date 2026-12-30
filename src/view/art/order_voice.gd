class_name OrderVoice
extends Node2D
## Squads answer an order: a short horn or drum call and a spoken line in a bubble over the
## squad ("For the keep!"). The call is synthesized (tools/audio/build_sfx.py); the shout
## under the line is a recorded soldier's yell (tools/audio/fetch_sounds.py).

enum Kind { MOVE, ATTACK, HOLD, WALL, RETREAT, FORM }

const MOVE_CALL := preload("res://assets/audio/ack_move.wav")
const ATTACK_CALL := preload("res://assets/audio/ack_attack.wav")
const HOLD_CALL := preload("res://assets/audio/ack_hold.wav")
const CALLS: Dictionary[int, AudioStreamWAV] = {
	Kind.MOVE: MOVE_CALL,
	Kind.ATTACK: ATTACK_CALL,
	Kind.HOLD: HOLD_CALL,
	Kind.WALL: MOVE_CALL,
	Kind.RETREAT: HOLD_CALL,
	Kind.FORM: MOVE_CALL,
}
const SHOUTS: Array[AudioStream] = [
	preload("res://assets/audio/shout_1.ogg"),
	preload("res://assets/audio/shout_2.ogg"),
	preload("res://assets/audio/shout_3.ogg"),
	preload("res://assets/audio/shout_4.ogg"),
	preload("res://assets/audio/shout_5.ogg"),
	preload("res://assets/audio/shout_6.ogg"),
]
const LINES: Dictionary[int, Array] = {
	Kind.MOVE: ["Moving!", "On our way!", "At once!"],
	Kind.ATTACK: ["For the keep!", "At them!", "Charge!"],
	Kind.HOLD: ["We hold here!", "Not one step back!"],
	Kind.WALL: ["To the wall!", "Up the stairs!"],
	Kind.RETREAT: ["Fall back!", "Back to the keep!"],
	Kind.FORM: ["Forming up!", "Dress the ranks!"],
}
## Seconds a bubble stays, and the quiet time between two answers.
const BUBBLE_SECONDS: float = 1.6
const COOLDOWN: float = 0.35

## Off in tests and headless runs (no audio mixing).
var audible: bool = true
## A title or map can cover the battle while the last worker job is still completing.
var covered: bool = false:
	set(value):
		if covered == value:
			return
		covered = value
		if covered:
			reset()
var bubbles: Array[Bubble] = []
## How many times the bubbles were drawn (for tests and profiling).
var redraws: int = 0
var _call := AudioStreamPlayer.new()
var _shout := AudioStreamPlayer.new()
var _time: float = 0.0
var _quiet_until: float = 0.0
var _turn: int = 0
var _world: SimWorld
var _drawn: Dictionary[int, Vector2] = {}


class Bubble:
	extends RefCounted
	var squad_id: int
	var text: String
	var until: float

	func _init(p_squad: int, p_text: String, p_until: float) -> void:
		squad_id = p_squad
		text = p_text
		until = p_until


func _ready() -> void:
	z_index = 6
	audible = DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
	_call.volume_db = -13.0
	_shout.volume_db = -8.0
	_call.bus = GameOptions.VOICE_BUS
	_shout.bus = GameOptions.VOICE_BUS
	add_child(_call)
	add_child(_shout)


func _exit_tree() -> void:
	for player: AudioStreamPlayer in [_call, _shout]:
		player.stop()
		player.stream = null


func reset() -> void:
	for player: AudioStreamPlayer in [_call, _shout]:
		player.stop()
		player.stream = null
	_quiet_until = _time
	bubbles.clear()
	queue_redraw()


## The kind of answer an order deserves, or -1 for orders squads take silently.
static func kind_of(command: SimCommand) -> int:
	if command is AttackCommand or command is AttackMoveCommand or command is SortieCommand:
		return Kind.ATTACK
	if command is RetreatCommand:
		return Kind.RETREAT
	if command is MoveCommand or command is FormLineCommand:
		return Kind.MOVE
	if command is SetFormationCommand:
		return Kind.FORM
	if command is SetStanceCommand:
		return (
			Kind.HOLD
			if (command as SetStanceCommand).stance != SimSquad.Stance.AGGRESSIVE
			else Kind.ATTACK
		)
	if command is SiegeCommand:
		var operation := (command as SiegeCommand).operation
		if operation == SiegeCommand.Action.MOUNT:
			return Kind.WALL
		if operation in SiegeCommand.ENGINE_ACTIONS:
			return Kind.ATTACK
	return -1


static func squads_of(command: SimCommand) -> PackedInt32Array:
	if command is SquadCommand:
		return (command as SquadCommand).squad_ids
	if command is SiegeCommand:
		return (command as SiegeCommand).squad_ids
	return PackedInt32Array()


## The first squad of [param command] answers it.
func acknowledge(command: SimCommand) -> void:
	if covered:
		return
	var kind := kind_of(command)
	var squads := squads_of(command)
	if kind < 0 or squads.is_empty() or _time < _quiet_until:
		return
	_quiet_until = _time + COOLDOWN
	var lines: Array = LINES[kind]
	_turn += 1
	var line := str(lines[_turn % lines.size()])
	for bubble in bubbles:
		if bubble.squad_id == squads[0]:
			bubbles.erase(bubble)
			break
	bubbles.append(Bubble.new(squads[0], line, _time + BUBBLE_SECONDS))
	if audible:
		_call.stream = CALLS[kind]
		_call.play()
		_shout.stream = SHOUTS[_turn % SHOUTS.size()]
		_shout.pitch_scale = 0.94 + 0.04 * float(_turn % 4)
		_shout.play()


func update(delta: float) -> void:
	_time += delta
	var shown := not bubbles.is_empty()
	for i in range(bubbles.size() - 1, -1, -1):
		if bubbles[i].until <= _time:
			bubbles.remove_at(i)
	if shown:  # nothing to draw or erase without bubbles: skip the empty redraw every frame
		queue_redraw()


## Draws the bubbles above the squads' first soldier, where SoldierArt drew them.
func paint(world: SimWorld, drawn: Dictionary[int, Vector2]) -> void:
	_world = world
	_drawn = drawn


func _draw() -> void:
	redraws += 1
	if _world == null:
		return
	var font := ThemeDB.fallback_font
	for bubble in bubbles:
		var squad := _world.get_squad(bubble.squad_id)
		if squad == null or squad.members.is_empty():
			continue
		var leader := squad.members[0]
		var foot: Vector2 = _drawn.get(leader.id, BattleSpace.unit_position(leader, 1.0))
		var text := tr(bubble.text)
		var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
		var box := Rect2(foot + Vector2(-size.x * 0.5 - 7, -86), size + Vector2(14, 8))
		draw_rect(box, Color(0.97, 0.94, 0.85, 0.94))
		draw_rect(box, Color(0.2, 0.16, 0.1), false, 1.5)
		draw_colored_polygon(
			PackedVector2Array(
				[
					box.get_center() + Vector2(-5, box.size.y * 0.5),
					box.get_center() + Vector2(5, box.size.y * 0.5),
					foot + Vector2(0, -66)
				]
			),
			Color(0.97, 0.94, 0.85, 0.94)
		)
		draw_string(
			font,
			box.position + Vector2(7, size.y),
			text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			15,
			Color(0.15, 0.1, 0.05)
		)
