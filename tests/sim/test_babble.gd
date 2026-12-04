extends TestCase
## Speech bubbles mumbled aloud (Babble, view only): every speaker has a voice, a line follows
## the vowels of its text and its punctuation, fits its bubble, is heard only zoomed in, and
## the more important moment takes a voice when all are busy. Headless runs are silent, so the
## choices are checked, and the synthesizer on its own.

const FIELD := Rect2(0, 0, 2400, 900)

var _db: GameDB
var _soldier: VoiceCatalog.Voice


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_soldier = _db.voices.voice_for(&"line")


func test_every_speaker_has_a_voice() -> void:
	assert_empty(_db.voices.errors)
	for profile: StringName in _db.talk.unit_profile.values():
		assert_true(_db.voices.by_profile.has(profile), "no voice for " + String(profile))
	assert_true(_db.voices.by_profile.has(_db.talk.veteran_profile), "veterans")
	assert_eq(_db.voices.voice_for(&"nobody"), _db.voices.voices[_db.voices.fallback])
	var voices := _db.voices
	var troll := voices.voice_for(&"brute").pitch
	var man := voices.voice_for(&"officer").pitch
	assert_true(troll < man, "a troll is deeper than a man")
	assert_true(man < voices.voice_for(&"goblin").pitch, "a goblin squeaks")


func test_the_catalog_rejects_unknown_voices_and_numbers_out_of_range() -> void:
	var bad := VoiceCatalog.parse(
		(
			'{"default": "a", "voices": {"a": {"pitch": 9000}},'
			+ ' "profiles": {"militia": "b", "ghosts": "a"}}'
		),
		_db.talk
	)
	assert_eq(bad.errors.size(), 3, str(bad.errors))
	assert_eq(bad.voices[&"a"].pitch, 500.0, "clamped")
	assert_false(VoiceCatalog.parse("[]", _db.talk).errors.is_empty())


func test_a_line_is_mumbled_by_its_vowels_and_consonants() -> void:
	var plan := Babble.plan_of("For the keep", BattleTalk.Style.NEUTRAL, _soldier, 9.0)
	var vowels: Array[int] = []
	var onsets: Array[int] = []
	for syllable in plan:
		if syllable != BabbleSynth.GAP:
			vowels.append(BabbleSynth.vowel_of(syllable))
			onsets.append(BabbleSynth.onset_of(syllable))
	assert_eq(vowels, [3, 1, 1, 1] as Array[int], "o, e, e-e")
	assert_eq(onsets, [2, 1, 1, 0] as Array[int], "f hisses, t and k click, the second e none")
	assert_eq(plan.count(BabbleSynth.GAP), 2, "three words")
	var russian := Babble.plan_of("Держать строй", BattleTalk.Style.NEUTRAL, _soldier, 9.0)
	assert_eq(russian.size(), 4, "е, а | о: Russian is mumbled too")
	var hum := Babble.plan_of("Hmm", BattleTalk.Style.NEUTRAL, _soldier, 9.0)
	assert_eq(hum.size(), 1, "a word without vowels is a hum")
	assert_eq(BabbleSynth.onset_of(hum[0]), BabbleSynth.Onset.NASAL)
	assert_eq(Babble.plan_of("...", 0, _soldier, 9.0).size(), 0, "nothing to say")
	assert_eq(
		Babble.plan_of("For the keep", 0, _soldier, 9.0), plan, "the same line sounds the same"
	)


func test_intonation_follows_the_line() -> void:
	var statement := Babble.plan_of("We hold the gate", 0, _soldier, 9.0)
	var question := Babble.plan_of("We hold the gate?", 0, _soldier, 9.0)
	var cry := Babble.plan_of("We hold the gate!", 0, _soldier, 9.0)
	var last := statement.size() - 1
	assert_eq(BabbleSynth.level_of(statement[last]), 0, "a statement falls")
	assert_eq(BabbleSynth.level_of(question[last]), 2, "a question rises")
	assert_eq(BabbleSynth.level_of(cry[0]), 2, "a cry starts high")
	assert_eq(BabbleSynth.level_of(cry[last]), 1, "and stays up")
	var cheer := Babble.plan_of("We hold the gate", BattleTalk.Style.CHEER, _soldier, 9.0, false)
	assert_eq(BabbleSynth.level_of(cheer[0]), 2, "a cheer is a cry")
	var fear := Babble.plan_of("Oh no no no no", BattleTalk.Style.FEAR, _soldier, 9.0, false)
	assert_eq(BabbleSynth.level_of(fear[0]), 2)
	assert_eq(BabbleSynth.level_of(fear[2]), 1, "fear trembles")


func test_a_line_fits_its_bubble() -> void:
	var text := "Saints preserve us, there are so many of them and the walls are so very thin"
	var plan := Babble.plan_of(text, 0, _soldier, 9.0)
	var syllables := plan.size() - plan.count(BabbleSynth.GAP)
	assert_eq(syllables, Babble.MAX_SYLLABLES, "a long line is cut")
	assert_true(plan[plan.size() - 1] != BabbleSynth.GAP, "never ends on a pause")
	var short := Babble.plan_of(text, 0, _soldier, 1.0)
	assert_true(BabbleSynth.seconds_of(short, _soldier) <= 1.0, "within its seconds")
	assert_true(short.size() > 3)
	assert_true(Babble.plan_of(text, 0, _soldier, 0.05).is_empty(), "no time, no words")


func test_cries_laughs_and_gasps_come_with_their_lines() -> void:
	var cheer := _with_exclaim(BattleTalk.Style.CHEER)
	var line := Babble.plan_of(cheer, BattleTalk.Style.CHEER, _soldier, 9.0, false)
	var plan := Babble.plan_of(cheer, BattleTalk.Style.CHEER, _soldier, 9.0)
	assert_eq(plan.size(), line.size() + 4, "hu-ra-aah and a pause before the words")
	assert_eq(BabbleSynth.length_of(plan[2]), 2, "the aah is long")
	assert_eq(plan[3], BabbleSynth.GAP)
	assert_eq(plan.slice(4), line, "then the line as before")
	var joke := _with_exclaim(BattleTalk.Style.JOKE)
	var laugh := Babble.plan_of(joke, BattleTalk.Style.JOKE, _soldier, 9.0)
	var last := laugh[laugh.size() - 1]
	assert_eq(BabbleSynth.length_of(last), 1, "a joke ends in short ha-ha")
	assert_eq(BabbleSynth.onset_of(last), BabbleSynth.Onset.FRICATIVE)
	assert_eq(BabbleSynth.level_of(last), 0, "the laugh falls")
	var quiet := 0
	for i in 40:
		quiet += 1 if Babble.exclaim_of("Line %d" % i, BattleTalk.Style.CHEER).is_empty() else 0
	assert_true(quiet > 8 and quiet < 32, "only some lines cry out: %d of 40 quiet" % quiet)
	assert_true(Babble.exclaim_of(cheer, BattleTalk.Style.NEUTRAL).is_empty(), "plain talk")
	var tight := Babble.plan_of(cheer, BattleTalk.Style.CHEER, _soldier, 0.5)
	assert_true(BabbleSynth.seconds_of(tight, _soldier) <= 0.5, "a cry still fits its bubble")
	assert_false(tight.is_empty(), "the words before the cry")


func test_short_and_long_syllables() -> void:
	var synth := BabbleSynth.new(_soldier)
	var normal := synth.bake(BabbleSynth.code(0, 2, 1, 0)).size()
	var short := synth.bake(BabbleSynth.code(0, 2, 1, 1)).size()
	var long := synth.bake(BabbleSynth.code(0, 2, 1, 2)).size()
	assert_true(short < normal and normal < long, "%d %d %d" % [short, normal, long])
	var code := BabbleSynth.code(3, 1, 2, 2)
	assert_eq(BabbleSynth.vowel_of(code), 3)
	assert_eq(BabbleSynth.onset_of(code), 1)
	assert_eq(BabbleSynth.level_of(code), 2)
	assert_eq(BabbleSynth.length_of(code), 2)
	assert_eq(BabbleSynth.length_of(BabbleSynth.with_level(code, 0)), 2, "a long one stays long")
	assert_eq(BabbleSynth.length_of(synth.ready(PackedInt32Array([code]), 0)[0]), 2, "stand-in")


func test_the_music_steps_back_while_a_line_is_heard() -> void:
	var babble := Babble.new()
	assert_eq(babble.heard_share(), 0.0, "nobody speaks")
	babble.zoom = 2.0
	babble.say(1, _soldier, "Hold!", 0, 5, Vector2.ZERO, 3.0)
	assert_near(babble.heard_share(), 1.0, 0.001, "zoomed in")
	babble.zoom = 1.5
	assert_true(babble.heard_share() > 0.0 and babble.heard_share() < 1.0, "fades zooming out")
	assert_eq(BattleFeedback.music_volume(0.0), BattleFeedback.MUSIC_DB)
	assert_true(BattleFeedback.music_volume(1.0) < BattleFeedback.MUSIC_DB - 5.0)
	babble.free()


func test_each_squad_keeps_its_own_pitch() -> void:
	var pitches: Dictionary[float, bool] = {}
	for squad in 20:
		var pitch := Babble.personal_pitch(_soldier, squad)
		assert_true(absf(pitch - 1.0) <= _soldier.spread + 0.0001, str(pitch))
		assert_eq(Babble.personal_pitch(_soldier, squad), pitch, "the same every time")
		pitches[snappedf(pitch, 0.001)] = true
	assert_true(pitches.size() >= 15, "squads sound different: %d" % pitches.size())


func test_syllables_are_baked_once_and_stand_in_until_warm() -> void:
	var synth := BabbleSynth.new(_soldier)
	var code := BabbleSynth.code(0, BabbleSynth.Onset.PLOSIVE, 1)
	var bytes := synth.bake(code)
	assert_eq(bytes.size(), int(BabbleSynth.MIX_RATE / _soldier.rate) * 2)
	var peak := 0
	for i in range(0, bytes.size(), 2):
		peak = maxi(peak, absi(bytes.decode_s16(i)))
	assert_true(peak > 20000 and peak <= 32767 * BabbleSynth.PEAK + 1, "loud, unclipped: %d" % peak)
	assert_true(bytes.decode_s16(bytes.size() - 2) == 0, "ends silent: no click at the cut")
	synth.bake(code)
	assert_eq(synth.baked, 1, "baked once")
	var plan := PackedInt32Array([code, BabbleSynth.GAP, BabbleSynth.code(2, 0, 2)])
	var ready := synth.ready(plan, 0)
	assert_eq(ready[2], code, "a baked syllable stands in")
	assert_eq(synth.baked, 1, "nothing baked on the spot")
	synth.want_all()
	while not synth.warm(Time.get_ticks_usec() + 1000):
		pass
	assert_eq(synth.baked, BabbleSynth.VOWELS * BabbleSynth.ONSETS * BabbleSynth.LEVELS)
	assert_eq(synth.ready(plan, 0), plan, "warm: the line as written")
	var stream := synth.utterance(plan)
	assert_near(stream.get_length(), BabbleSynth.seconds_of(plan, _soldier), 0.01)


func test_every_voice_sounds() -> void:
	for voice: VoiceCatalog.Voice in _db.voices.voices.values():
		var bytes := BabbleSynth.new(voice).bake(BabbleSynth.code(3, BabbleSynth.Onset.NASAL, 1))
		var energy := 0.0
		for i in range(0, bytes.size(), 2):
			energy += absf(bytes.decode_s16(i))
		assert_true(energy / (bytes.size() / 2.0) > 1500.0, "%s is heard" % voice.id)


func test_a_line_is_heard_only_zoomed_in_and_by_importance() -> void:
	var babble := Babble.new()
	var spot := Vector2(100, 100)
	babble.zoom = 1.0
	assert_false(babble.say(1, _soldier, "Hold!", 0, 5, spot, 3.0), "battle view: the din")
	babble.zoom = 2.0
	assert_true(babble.say(1, _soldier, "Hold!", 0, 5, spot, 3.0), "zoomed in: heard")
	assert_true(babble.say(2, _soldier, "Hold!", 0, 5, spot, 3.0))
	assert_false(babble.say(3, _soldier, "Hold!", 0, 3, spot, 3.0), "both voices matter more")
	assert_true(babble.say(3, _soldier, "Run!", 0, 8, spot, 3.0), "a rout takes a voice")
	assert_true(babble.speaking(3))
	assert_eq(babble.said, 3)
	babble.hush(3)
	assert_false(babble.speaking(3))
	babble.update(5.0, 2.0)
	assert_false(babble.speaking(1) or babble.speaking(2), "lines end")
	babble.enabled = false
	assert_false(babble.say(1, _soldier, "Hold!", 0, 5, spot, 3.0), "switched off")
	babble.free()


func test_bubbles_speak_with_their_squads_voice() -> void:
	var world := SimWorld.new(_db, 5, FIELD)
	var militia := world.spawn_squad(&"militia", 0, Vector2(400, 400), Vector2.RIGHT)
	var orcs := world.spawn_squad(&"orc_raider", 1, Vector2(900, 400), Vector2.LEFT)
	var view := TalkView.new()
	assert_eq(view.voice_of(militia.id), null, "no world yet")
	view.set("_zoom", 2.0)
	view.events([_talk(militia, "Hold the line!", 5)], world, FIELD)
	assert_eq(view.voice_of(militia.id).id, &"rustic")
	assert_eq(view.voice_of(orcs.id).id, &"orc")
	assert_eq(view.babble.said, 1)
	assert_true(view.babble.speaking(militia.id))
	var options := GameOptions.new()
	options.talk_voices = false
	view.configure(options)
	assert_false(view.babble.speaking(militia.id), "switched off mid-line")
	view.events([_talk(orcs, "Smash!", 5)], world, FIELD)
	assert_eq(view.bubbles.size(), 2, "the bubble still shows")
	assert_eq(view.babble.said, 1, "but nobody mumbles")
	view.free()


func test_the_option_is_kept() -> void:
	var options := GameOptions.new()
	assert_true(options.talk_voices, "on by default")
	options.talk_voices = false
	var restored := GameOptions.new()
	restored.apply(options.snapshot())
	assert_false(restored.talk_voices)


func _talk(squad: SimSquad, text: String, priority: int) -> SimEvent:
	var event := SimEvent.new()
	event.type = SimEvent.Type.TALK
	event.source_id = squad.id
	event.target_id = squad.members[0].id
	event.from = squad.members[0].pos
	event.line = text
	event.plain = text
	event.priority = priority
	return event


## A line of [param style] that comes with its exclamation.
func _with_exclaim(style: int) -> String:
	for i in 100:
		var text := "Line number %d" % i
		if not Babble.exclaim_of(text, style).is_empty():
			return text
	fail("no line cries out")
	return ""
