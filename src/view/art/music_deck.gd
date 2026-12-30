extends Node
## Two players that pass the music from one piece to the next: the old one dies away while the
## new one comes in, so neither a menu nor a turn of the battle cuts a piece off.

## Seconds one piece takes to give way to another when the scene changes, and between two
## pieces of a list: the siege's themes are written to run on into each other.
const FADE: float = 1.6
const HANDOVER: float = 0.4
const SILENCE_DB: float = -80.0

var current: AudioStream
## How far the current piece has come in (0..1).
var share: float = 1.0
var paused: bool = false:
	set(value):
		paused = value
		for player in _players:
			player.stream_paused = value
## Seconds of the current piece heard so far: the player's own count, or this node's where
## nothing is mixed (tests).
var heard: float = 0.0
## Off where there is no sound to mix: the pieces are chosen and counted, never played.
var audible: bool = true
var _players: Array[AudioStreamPlayer] = [AudioStreamPlayer.new(), AudioStreamPlayer.new()]
var _gains: Array[float] = [0.0, 0.0]
var _front: int = 0
var _fade: float = FADE
## A piece chosen before the node entered the tree starts with the first frame.
var _waiting: bool = false


func _init() -> void:
	for player in _players:
		player.bus = GameOptions.MUSIC_BUS
		player.volume_db = SILENCE_DB
		add_child(player)


## Turns to [param piece], louder by [param gain] dB, from its second [param from] on. The very
## first piece comes in at once, any other in [param fade] seconds.
func turn_to(piece: AudioStream, gain: float = 0.0, from: float = 0.0, fade: float = FADE) -> void:
	share = 1.0 if current == null else 0.0
	current = piece
	heard = from
	_fade = fade
	_front = 1 - _front
	_gains[_front] = gain
	_players[_front].stream = piece
	_start(from)


## A frame of the change, with the music at [param volume] dB.
func step(delta: float, volume: float) -> void:
	if current == null or paused:
		return
	if _waiting:
		_start(heard)
	share = move_toward(share, 1.0, delta / maxf(_fade, 0.01))
	var front := _players[_front]
	var back := _players[1 - _front]
	front.volume_db = level(volume + _gains[_front], share)
	if back.stream != null:
		back.volume_db = level(volume + _gains[1 - _front], 1.0 - share)
		if share >= 1.0:
			back.stop()
			back.stream = null
	heard += delta
	if audible and front.playing:
		heard = front.get_playback_position()


## Seconds left of the current piece (none once it has ended by itself).
func left() -> float:
	if current == null:
		return 0.0
	if audible and not _waiting and not paused and not _players[_front].playing:
		return 0.0
	return maxf(0.0, current.get_length() - heard)


func seek(seconds: float) -> void:
	if current == null:
		return
	heard = clampf(seconds, 0.0, maxf(0.0, current.get_length() - HANDOVER * 2.0))
	_start(heard)


## Stops the music; players that still hold a stream at shutdown leak it
## (BattleFeedback._exit_tree).
func silence() -> void:
	current = null
	for player in _players:
		player.stop()
		player.stream = null


func _start(from: float) -> void:
	_waiting = audible and not is_inside_tree()
	if audible and not _waiting:
		_players[_front].play(from)
		_players[_front].stream_paused = paused


## Equal-power fade: the two pieces together stay about as loud as one.
static func level(volume: float, part: float) -> float:
	var loud := sin(clampf(part, 0.0, 1.0) * PI * 0.5)
	return maxf(SILENCE_DB, volume + linear_to_db(loud)) if loud > 0.0001 else SILENCE_DB
