class_name Babble
extends Node2D
## Speech bubbles mumbled aloud (view only): a line is spoken as made-up syllables that follow
## the vowels of its text, in the voice of the speaker's talk profile (data/voices.json), so a
## militiaman, an officer, an orc and a skeleton sound different. Each squad strays a little
## from its voice's pitch. Intonation follows the line: a question rises, a cry stays high, a
## statement falls; a frightened squad trembles, a joking one bounces.
##
## Heard by the rule of battle sounds (BattleSounds "voice"): only zoomed in on the soldiers,
## louder the closer the camera; zooming out mid-line fades it. At most PLAYERS lines at once:
## a more important moment takes the voice of a lesser one. A line always ends before its
## bubble fades. What is mumbled is picked by the text, never by a die, so the same line
## always sounds the same.

const PLAYERS: int = 2
const MAX_SYLLABLES: int = 16
## Syllables a line may bake when it starts (the rest stand in until warm() bakes them), and
## the time warm() may spend a frame.
const BAKE_AT_ONCE: int = 2
const WARM_USEC: int = 1500
## By BattleTalk.Style: pitch scale (also the pace) and loudness (dB) of the delivery.
const STYLE_SCALE: Array[float] = [1.0, 1.06, 1.12, 1.04, 0.97, 1.05, 0.95, 0.92]
const STYLE_DB: Array[float] = [0.0, 2.0, -1.0, 2.0, 2.0, 0.0, 2.0, -1.0]
## Exclamations by BattleTalk.Style, said before a line (or after it, for laughs) in
## EXCLAIM_PERCENT of the lines of that style (picked by the text, so a line always sounds the
## same). Syllables: [vowel, onset, level, length] (BabbleSynth.code). Cheer: "hu-ra-aah";
## fear: a gasp; anger: a growl; order: "hey!"; joke: a laugh; threat: a low "ho-ho-hoo";
## odd: a long "hmm".
const EXCLAIMS: Array[Array] = [
	[],
	[[4, 2, 1, 0], [0, 3, 2, 0], [0, 0, 2, 2]],
	[[0, 2, 2, 1]],
	[[4, 3, 0, 2]],
	[[1, 2, 2, 1]],
	[[0, 2, 2, 1], [0, 2, 1, 1], [0, 2, 1, 1], [0, 2, 0, 1]],
	[[3, 2, 0, 1], [3, 2, 0, 1], [3, 2, 0, 0]],
	[[4, 3, 1, 2]],
]
const EXCLAIM_AFTER: Array[int] = [BattleTalk.Style.JOKE, BattleTalk.Style.THREAT]
const EXCLAIM_PERCENT: int = 55
## Letters to vowels (a e i o u) and to onsets (BabbleSynth.Onset), Latin and Cyrillic.
const VOWEL_OF: Dictionary[String, int] = {
	"a": 0,
	"e": 1,
	"i": 2,
	"o": 3,
	"u": 4,
	"y": 2,
	"а": 0,
	"я": 0,
	"е": 1,
	"э": 1,
	"и": 2,
	"ы": 2,
	"о": 3,
	"ё": 3,
	"у": 4,
	"ю": 4,
}
const ONSET_OF: Dictionary[String, int] = {
	"b": 1,
	"d": 1,
	"g": 1,
	"k": 1,
	"p": 1,
	"t": 1,
	"c": 1,
	"q": 1,
	"f": 2,
	"h": 2,
	"s": 2,
	"v": 2,
	"z": 2,
	"x": 2,
	"j": 2,
	"l": 3,
	"m": 3,
	"n": 3,
	"r": 3,
	"w": 3,
	"б": 1,
	"д": 1,
	"г": 1,
	"к": 1,
	"п": 1,
	"т": 1,
	"ф": 2,
	"х": 2,
	"с": 2,
	"в": 2,
	"з": 2,
	"ж": 2,
	"ш": 2,
	"щ": 2,
	"ц": 2,
	"ч": 2,
	"л": 3,
	"м": 3,
	"н": 3,
	"р": 3,
	"й": 3,
}

var enabled: bool = true
## Off in tests and headless runs (no audio mixing): the choices are still made and counted.
var audible: bool = false
## Lines mumbled since the start, and the plan of the last one (for tests).
var said: int = 0
## The camera's zoom (update keeps it): lines are heard only zoomed in.
var zoom: float = 1.0
var last_plan: PackedInt32Array = PackedInt32Array()
var _synths: Dictionary[StringName, BabbleSynth] = {}
var _players: Array[AudioStreamPlayer2D] = []
var _squads: PackedInt32Array = PackedInt32Array()
var _priority: PackedInt32Array = PackedInt32Array()
var _loudness: PackedFloat32Array = PackedFloat32Array()
var _ends: PackedFloat32Array = PackedFloat32Array()
var _time: float = 0.0


func _init() -> void:
	audible = DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
	for i in PLAYERS:
		var player := AudioStreamPlayer2D.new()
		player.bus = GameOptions.VOICE_BUS
		player.attenuation = 1.35
		player.max_distance = 950.0
		add_child(player)
		_players.append(player)
		_squads.append(-1)
		_priority.append(0)
		_loudness.append(0.0)
		_ends.append(0.0)


func _exit_tree() -> void:
	for player in _players:
		player.stop()
		player.stream = null


## Silences every line (a new battle).
func reset() -> void:
	for slot in PLAYERS:
		_free(slot)


## Mumbles [param text] for squad [param squad_id] at [param point] in [param voice], within
## [param seconds]. Returns whether it is heard (false off, too far out or no voice free).
func say(
	squad_id: int,
	voice: VoiceCatalog.Voice,
	text: String,
	style: int,
	priority: int,
	point: Vector2,
	seconds: float
) -> bool:
	if not enabled or voice == null or BattleSounds.level("voice", zoom) <= 0.0:
		return false
	style = clampi(style, 0, STYLE_SCALE.size() - 1)
	var pace := STYLE_SCALE[style] * personal_pitch(voice, squad_id)
	var plan := plan_of(text, style, voice, seconds * pace)
	if plan.is_empty():
		return false
	var slot := _slot(squad_id, priority)
	if slot < 0:
		return false
	_free(slot)
	_squads[slot] = squad_id
	_priority[slot] = priority
	_loudness[slot] = voice.volume + STYLE_DB[style]
	_ends[slot] = _time + BabbleSynth.seconds_of(plan, voice) / pace
	last_plan = plan
	said += 1
	if audible and is_inside_tree():
		var player := _players[slot]
		var voice_synth := synth(voice)
		player.stream = voice_synth.utterance(voice_synth.ready(plan, BAKE_AT_ONCE))
		player.pitch_scale = pace
		player.position = point
		player.volume_db = _volume(slot)
		player.max_distance = maxf(400.0, 900.0 / maxf(zoom, 0.1))
		player.play()
	return true


## Starts baking [param voice] a little each frame: a voice heard in this battle.
func prepare(voice: VoiceCatalog.Voice) -> void:
	if audible and enabled and voice != null:
		var voice_synth := synth(voice)
		voice_synth.want(all_exclaims())
		voice_synth.want_all()


## Bakes wanted syllables for at most WARM_USEC.
func warm() -> void:
	if not audible:
		return
	var deadline := Time.get_ticks_usec() + WARM_USEC
	for voice_synth: BabbleSynth in _synths.values():
		if not voice_synth.warm(deadline):
			return


## Stops the line of [param squad_id] (its bubble was pushed off).
func hush(squad_id: int) -> void:
	for slot in PLAYERS:
		if _squads[slot] == squad_id:
			_free(slot)


## How loud the lines are heard now (0 silence .. 1 zoomed in fully): the music steps back.
func heard_share() -> float:
	for slot in PLAYERS:
		if _squads[slot] >= 0:
			return BattleSounds.level("voice", zoom)
	return 0.0


## Whether [param squad_id] is mumbling now.
func speaking(squad_id: int) -> bool:
	for slot in PLAYERS:
		if _squads[slot] == squad_id:
			return true
	return false


## Once a frame: ends finished lines and follows the camera's zoom.
func update(delta: float, camera_zoom: float) -> void:
	_time += delta
	zoom = camera_zoom
	warm()
	for slot in PLAYERS:
		if _squads[slot] < 0:
			continue
		if _time >= _ends[slot]:
			_free(slot)
		elif audible:
			_players[slot].volume_db = _volume(slot)
			_players[slot].max_distance = maxf(400.0, 900.0 / maxf(zoom, 0.1))


## Keeps the line of [param squad_id] on its speaker.
func place(squad_id: int, point: Vector2) -> void:
	for slot in PLAYERS:
		if _squads[slot] == squad_id:
			_players[slot].position = point


## The synthesizer of [param voice] (one per voice, syllables cached in it).
func synth(voice: VoiceCatalog.Voice) -> BabbleSynth:
	var known: BabbleSynth = _synths.get(voice.id)
	if known == null:
		known = BabbleSynth.new(voice)
		_synths[voice.id] = known
	return known


## Each squad's own voice: within the voice's spread of its pitch, the same every battle.
static func personal_pitch(voice: VoiceCatalog.Voice, squad_id: int) -> float:
	var share := float(posmod(hash(squad_id * 7919 + 17), 2001)) / 1000.0 - 1.0
	return 1.0 + voice.spread * share


## The syllables of [param text]: one per vowel, its onset from the consonant before, words
## apart; cut to MAX_SYLLABLES and to [param seconds], then given its intonation.
static func plan_of(
	text: String, style: int, voice: VoiceCatalog.Voice, seconds: float, exclaims: bool = true
) -> PackedInt32Array:
	var cry := exclaim_of(text, style) if exclaims else PackedInt32Array()
	if not cry.is_empty():
		var room := seconds - BabbleSynth.seconds_of(cry, voice)
		if room < 1.0 / voice.rate:
			cry.clear()  # no room for both: the words matter more
		else:
			seconds = room
	var plan := PackedInt32Array()
	var onset := 0
	var hum := false  # a word of consonants only so far ("Hmm", "Pst"): hummed at its end
	for letter: String in text.to_lower() + " ":
		if VOWEL_OF.has(letter):
			plan.append(BabbleSynth.code(VOWEL_OF[letter], onset, 1))
			onset = 0
			hum = false
		elif letter == "'" or letter == "’" or letter.to_upper() != letter:
			if onset == 0:
				onset = ONSET_OF.get(letter, 0)
			if plan.is_empty() or plan[plan.size() - 1] == BabbleSynth.GAP:
				hum = true
		else:  # a word ends
			if hum:
				plan.append(BabbleSynth.code(4, BabbleSynth.Onset.NASAL, 1))
			hum = false
			onset = 0
			if not plan.is_empty() and plan[plan.size() - 1] != BabbleSynth.GAP:
				plan.append(BabbleSynth.GAP)
	var syllables := 0
	var cut := PackedInt32Array()
	for syllable in plan:
		if syllable != BabbleSynth.GAP:
			if syllables >= MAX_SYLLABLES:
				break
			if BabbleSynth.seconds_of(cut, voice) + 1.0 / voice.rate > seconds:
				break
			syllables += 1
		cut.append(syllable)
	while not cut.is_empty() and cut[cut.size() - 1] == BabbleSynth.GAP:
		cut.remove_at(cut.size() - 1)
	var line := intone(cut, text, style)
	if cry.is_empty() or line.is_empty():
		return line
	if style in EXCLAIM_AFTER:
		return line + cry
	return cry + line


## The exclamation said with [param text] in [param style] (with its pause), or nothing.
static func exclaim_of(text: String, style: int) -> PackedInt32Array:
	var cry := PackedInt32Array()
	if style < 0 or style >= EXCLAIMS.size() or EXCLAIMS[style].is_empty():
		return cry
	if posmod(hash(text), 100) >= EXCLAIM_PERCENT:
		return cry
	for row: Array in EXCLAIMS[style]:
		cry.append(
			BabbleSynth.code(
				DataConvert.to_int(row[0]),
				DataConvert.to_int(row[1]),
				DataConvert.to_int(row[2]),
				DataConvert.to_int(row[3])
			)
		)
	if style in EXCLAIM_AFTER:
		cry.insert(0, BabbleSynth.GAP)
	else:
		cry.append(BabbleSynth.GAP)
	return cry


## Every exclamation's syllables (baked early with a voice: heard at once).
static func all_exclaims() -> PackedInt32Array:
	var all := PackedInt32Array()
	for style in EXCLAIMS.size():
		for row: Array in EXCLAIMS[style]:
			all.append(
				BabbleSynth.code(
					DataConvert.to_int(row[0]),
					DataConvert.to_int(row[1]),
					DataConvert.to_int(row[2]),
					DataConvert.to_int(row[3])
				)
			)
	return all


## Pitch levels of [param plan]: a statement falls at its end, a question rises, a cry starts
## high and stays up; the first syllables of every other word are stressed; fear trembles
## (high, higher), a joke bounces (low, high), an odd line stays flat.
static func intone(plan: PackedInt32Array, text: String, style: int) -> PackedInt32Array:
	var ending := text.strip_edges()
	var question := ending.ends_with("?")
	var cry := (
		ending.ends_with("!")
		or (
			style
			in [
				BattleTalk.Style.CHEER,
				BattleTalk.Style.ANGER,
				BattleTalk.Style.ORDER,
				BattleTalk.Style.THREAT,
			]
		)
	)
	var last := -1
	for i in plan.size():
		if plan[i] != BabbleSynth.GAP:
			last = i
	var word := 0
	var first_of_word := true
	var count := 0
	for i in plan.size():
		if plan[i] == BabbleSynth.GAP:
			word += 1
			first_of_word = true
			continue
		var level := 1
		match style:
			BattleTalk.Style.FEAR:
				level = 2 if count % 2 == 0 else 1
			BattleTalk.Style.JOKE:
				level = 0 if count % 2 == 0 else 2
			BattleTalk.Style.ODD:
				level = 1
			_:
				level = 2 if first_of_word and word % 2 == 0 else 1
		if count == 0 and cry:
			level = 2
		if i == last and count > 0:
			level = 2 if question else (1 if cry else 0)
		plan[i] = BabbleSynth.with_level(plan[i], level)
		first_of_word = false
		count += 1
	return plan


func _volume(slot: int) -> float:
	var level := BattleSounds.level("voice", zoom)
	return _loudness[slot] + linear_to_db(maxf(level, 0.0001))


## A voice for a line of [param priority]: the squad's own, a free one, or the least important
## line playing if it matters no more; -1 when every voice says something more important.
func _slot(squad_id: int, priority: int) -> int:
	for slot in PLAYERS:
		if _squads[slot] == squad_id:
			return slot
	for slot in PLAYERS:
		if _squads[slot] < 0:
			return slot
	var weakest := 0
	for slot in PLAYERS:
		if _priority[slot] < _priority[weakest]:
			weakest = slot
	return weakest if _priority[weakest] <= priority else -1


func _free(slot: int) -> void:
	_squads[slot] = -1
	_priority[slot] = 0
	if audible:
		_players[slot].stop()
		_players[slot].stream = null
