extends Node
## Two players that pass the music from one piece to the next: the old one dies away while the
## new one comes in, so neither a menu nor a turn of the battle cuts a piece off.

## Seconds one piece takes to give way to another.
const FADE: float = 1.6
## Pieces mastered quieter or louder than the rest get so many dB (integrated loudness).
const TRIM_DB: Dictionary[String, float] = {
	"music_woyens.ogg": 13.0,
	"music_siege.ogg": 13.0,
	"music_undead.ogg": 8.0,
}
const SILENCE_DB: float = -80.0

var current: AudioStream
## How far the current piece has come in (0..1).
var share: float = 1.0
## The pieces that play once; any other starts again when it ends.
var once: Array[AudioStream] = []
var _players: Array[AudioStreamPlayer] = [AudioStreamPlayer.new(), AudioStreamPlayer.new()]
var _front: int = 0


func _init() -> void:
	for player in _players:
		player.bus = GameOptions.MUSIC_BUS
		player.volume_db = SILENCE_DB
		add_child(player)


## Turns to [param piece]; asking for the current one again changes nothing. The very first
## piece comes in at once.
func turn_to(piece: AudioStream) -> void:
	if piece == current:
		return
	share = 1.0 if current == null else 0.0
	current = piece
	_front = 1 - _front
	_players[_front].stream = piece
	if is_inside_tree():
		_players[_front].play()


## A frame of the change, with the music at [param volume] dB.
func step(delta: float, volume: float) -> void:
	if current == null:
		return
	share = move_toward(share, 1.0, delta / FADE)
	var front := _players[_front]
	var back := _players[1 - _front]
	front.volume_db = level(volume + trim(current), share)
	if back.stream != null:
		back.volume_db = level(volume + trim(back.stream), 1.0 - share)
		if share >= 1.0:
			back.stop()
			back.stream = null
	if is_inside_tree() and not front.playing and front.stream not in once:
		front.play()


## Players that still hold a stream at shutdown leak it (BattleFeedback._exit_tree).
func silence() -> void:
	current = null
	for player in _players:
		player.stop()
		player.stream = null


static func trim(piece: AudioStream) -> float:
	return TRIM_DB.get(piece.resource_path.get_file(), 0.0)


## Equal-power fade: the two pieces together stay about as loud as one.
static func level(volume: float, part: float) -> float:
	var heard := sin(clampf(part, 0.0, 1.0) * PI * 0.5)
	return maxf(SILENCE_DB, volume + linear_to_db(heard)) if heard > 0.0001 else SILENCE_DB
