class_name Jukebox
extends Node
## Plays the music: the game's own score, which follows the battle (scene), or what the player
## has put together (MusicChoice). The score's lists remember where they were left: when the
## danger at the gate is over, the siege's theme goes on from the same bar.
##
## BattleFeedback says what is happening (follow) and drives it (step); the music window
## (MusicWindow) shows and changes it.

## Another piece plays, or the music was stopped or let go on.
signal turned

const Deck := preload("res://src/view/art/music_deck.gd")
## Pressing "previous" later than this into a piece starts it again.
const RESTART_AFTER: float = 4.0
const CUES: Dictionary[StringName, AudioStream] = {
	&"retort": preload("res://assets/audio/cue_retort.ogg"),
	&"oops": preload("res://assets/audio/cue_oops.ogg"),
	&"luck": preload("res://assets/audio/cue_luck.ogg"),
}

var library := MusicLibrary.load_default()
var choice := MusicChoice.new()
var deck := Deck.new()
var queue := MusicQueue.new()
var scene: StringName = &"menu"
## The id of the piece being played ("" before the first).
var track: String = ""
## What the queue holds now: "score:<scene>" or a source of MusicChoice.
var _key: String = ""
## Where each of the score's lists was left: [piece, seconds].
var _left_at: Dictionary[String, Array] = {}
## The scene's piece has played to its end and nothing follows it.
var _ended: bool = false
var _cue_player := AudioStreamPlayer.new()
var _duck_db: float = 0.0


func _init() -> void:
	add_child(deck)
	_cue_player.bus = GameOptions.MUSIC_BUS
	_cue_player.volume_db = Deck.SILENCE_DB
	_cue_player.finished.connect(stop_cue)
	add_child(_cue_player)


## Brief story accents share the music bus without moving the playlist cursor.
func play_cue(id: StringName) -> void:
	if deck.paused or not deck.audible or not is_inside_tree() or not CUES.has(id):
		return
	if choice.source != MusicChoice.SCORE and not choice.cues:
		return
	if _cue_player.playing:
		return
	_cue_player.stream = CUES[id]
	_cue_player.play()


func stop_cue() -> void:
	_cue_player.stop()
	_cue_player.stream = null


## What happens on the screen (one of MusicLibrary.SCENES). A new battle's preparations forget
## the last one: its siege starts with the first piece.
func follow(new_scene: StringName) -> void:
	scene = new_scene
	_settle()
	if scene == &"calm":
		_left_at.erase("score:siege")
		_left_at.erase("score:evacuation")


## A frame of music at [param volume] dB.
func step(delta: float, volume: float) -> void:
	_settle()
	if deck.paused or not deck.audible:
		stop_cue()
	_cue_player.volume_db = volume + 13.0
	var target := -5.0 if _cue_player.playing else 0.0
	_duck_db = move_toward(_duck_db, target, delta * (40.0 if target < 0.0 else 12.0))
	deck.step(delta, volume + _duck_db)
	if deck.paused or _ended or deck.current == null or _looping():
		return
	if deck.left() <= Deck.HANDOVER:
		if _ending():
			_ended = deck.left() <= 0.0
		else:
			_turn(queue.next(choice.order), Deck.HANDOVER)


## Whether the game's score plays now: the player's choice, or a cue over the player's list.
func scored() -> bool:
	return _key.begins_with("score:")


## Hands the music back to the game or to a list; an empty playlist has nothing to play.
func choose(source: String) -> void:
	if source != MusicChoice.SCORE and choice.tracks_of(source, library).is_empty():
		return
	choice.source = source
	deck.paused = false
	_settle()
	turned.emit()


## Plays piece [param position] of [param source] at once.
func play(source: String, position: int) -> void:
	if position >= choice.tracks_of(source, library).size():
		return
	choice.source = source
	deck.paused = false
	_key = source
	_ended = false
	queue.set_list(choice.tracks_of(source, library))
	_turn(queue.play_at(position), Deck.FADE)


func toggle_pause() -> void:
	deck.paused = not deck.paused
	turned.emit()


func next() -> void:
	if queue.list.is_empty():
		return
	_ended = false
	deck.paused = false
	_turn(queue.next(choice.order, true), Deck.HANDOVER)


func previous() -> void:
	if queue.list.is_empty():
		return
	_ended = false
	deck.paused = false
	if deck.heard > RESTART_AFTER:
		deck.seek(0.0)
		return
	_turn(queue.previous(), Deck.HANDOVER)


func silence() -> void:
	stop_cue()
	_duck_db = 0.0
	deck.silence()
	_key = ""
	track = ""


## Brings the queue in line with the scene and the choice. Editing the list that plays does not
## interrupt the piece.
func _settle() -> void:
	var key := choice.source
	var pieces := choice.tracks_of(key, library)
	if key == MusicChoice.SCORE or pieces.is_empty() or (choice.cues and _cue()):
		key = "score:%s" % scene
		pieces = library.scene(scene)
		if scene == &"siege":
			pieces = choice.tracks_of(MusicChoice.BATTLE, library)
	if key == _key:
		queue.set_list(pieces)
		_loop()
		return
	if not _key.is_empty():
		_left_at[_key] = [track, deck.heard]
	_key = key
	_ended = false
	queue.set_list(pieces)
	var left: Array = _left_at.get(key, [])
	var position := pieces.find(str(left[0])) if not left.is_empty() else -1
	if position >= 0 and not _ending():
		queue.play_at(position)
		_turn(queue.current(), Deck.FADE, DataConvert.to_float(left[1]))
	else:
		var fade := Deck.FADE
		if key == "score:retreat" and track == "before_dusk":
			# The chase has ten seconds of release after the three-minute sprint.
			fade = deck.left() if deck.left() <= 10.05 else 2.5
		_turn(queue.begin(choice.order, track), fade)


func _cue() -> bool:
	return scene in [&"alarm", &"evacuation"] or library.ends(scene)


func _ending() -> bool:
	return scored() and library.ends(scene)


func _turn(id: String, fade: float, from: float = 0.0) -> void:
	if id.is_empty():
		return
	var again := id == track and deck.current != null
	track = id
	if again and from > 0.0:
		return  # the same piece goes on
	_loop()
	var piece := library.tracks[id]
	deck.turn_to(piece.stream(), piece.gain, from, fade)
	_loop()
	turned.emit()


func _looping() -> bool:
	return deck.current is AudioStreamOggVorbis and (deck.current as AudioStreamOggVorbis).loop


## One piece alone runs round by its own loop, without a seam; in a list the queue turns to the
## next one before the end.
func _loop() -> void:
	var stream := deck.current as AudioStreamOggVorbis
	if stream == null:
		return
	var alone := choice.order == MusicChoice.Order.REPEAT_ONE or queue.list.size() == 1
	var loop := alone and not _ending() and track in queue.list
	if stream.loop != loop:
		stream.loop = loop
