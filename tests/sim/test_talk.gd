extends TestCase
## Battle chatter (0.15.0): the catalog, the 25-second cooldown, the rank weight, words on the
## enemy, fading repeats and caps, conversations and their interruption, self-awareness, and
## that what a line says never changes a battle.

const FIELD := Rect2(0, 0, 2400, 900)
const Progress = preload("res://src/core/platform_progress.gd")

var _db: GameDB
var _world: SimWorld
var _talk: BattleTalk
var _rules: TalkRules


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_rules = _db.rules.talk
	_world = SimWorld.new(_db, 13, FIELD)
	_world.morale = BattleMorale.new()
	_talk = BattleTalk.new(_db.talk, _rules, 13)
	_world.talk = _talk


func test_every_unit_speaks_and_every_profile_has_twelve_lines() -> void:
	assert_empty(_db.talk.errors)
	for id: StringName in _db.units:
		assert_true(_db.talk.profile_of(_db.get_unit(id)) != null, String(id))
	for profile: TalkCatalog.Profile in _db.talk.profiles.values():
		var count := 0
		for situation: StringName in profile.lines:
			count += profile.lines[situation].size()
		assert_true(count >= TalkCatalog.MIN_LINES, "%s: %d" % [profile.id, count])


func test_every_line_has_a_russian_translation() -> void:
	var po := FileAccess.get_file_as_string("res://data/i18n/ru.po")
	for text in _db.talk.all_texts():
		var key := 'msgid "%s"' % text.replace("\\", "\\\\").replace('"', '\\"')
		assert_true(po.contains(key), "untranslated: " + text)


func test_a_squad_speaks_at_most_once_in_twenty_five_seconds() -> void:
	assert_eq(_rules.cooldown_ticks, 25 * SimWorld.TICK_RATE)
	var line := _spawn(&"swordsman", Vector2(600, 400), 0)
	_say(line, &"success")
	assert_eq(_lines(), 1)
	for i in 5:
		_world.tick += 40
		_talk.tokens = 3.0
		_say(line, &"success")
		assert_eq(_lines(), 0, "still cooling down")
	_world.tick = line.talk_ready
	_say(line, &"success")
	assert_eq(_lines(), 1, "after 25 s it may speak again")


func test_rank_three_reaches_and_weighs_one_point_three_times() -> void:
	assert_near(_rules.rank_factor, 1.3)
	var plain := _spawn(&"swordsman", Vector2(600, 400), 0)
	var veteran := _spawn(&"swordsman", Vector2(600, 700), 0)
	veteran.veteran_grade = 3
	var near_plain := _spawn(&"militia", Vector2(700, 400), 0)
	var near_veteran := _spawn(&"militia", Vector2(700, 700), 0)
	var edge := _spawn(&"militia", Vector2(600 + _rules.effect_range * 1.2, 760), 0)
	var profile := _db.talk.profiles[&"line"]
	TalkMood.apply(_talk, _world, plain, profile, BattleTalk.Effect.CHEER)
	TalkMood.apply(_talk, _world, veteran, profile, BattleTalk.Effect.CHEER)
	assert_eq(near_plain.heart, _rules.cheer_heart)
	assert_eq(near_veteran.heart, roundi(_rules.cheer_heart * 1.3))
	assert_true(edge.heart > 0, "rank 3 reaches 1.3x further")
	assert_eq(TalkMood.rank_of(veteran), 3)
	assert_eq(TalkMood.rank_of(plain), 0)


func test_the_rank_bonus_is_applied_once_whatever_the_rank() -> void:
	var a := _spawn(&"swordsman", Vector2(600, 400), 0)
	a.veteran_grade = 3
	var b := _spawn(&"captain", Vector2(600, 700), 0)
	b.veteran_grade = 3
	b.hero_level = 9
	var hear_a := _spawn(&"militia", Vector2(680, 400), 0)
	var hear_b := _spawn(&"militia", Vector2(680, 700), 0)
	var profile := _db.talk.profiles[&"line"]
	TalkMood.apply(_talk, _world, a, profile, BattleTalk.Effect.CHEER)
	TalkMood.apply(_talk, _world, b, profile, BattleTalk.Effect.CHEER)
	assert_eq(hear_a.heart, hear_b.heart)


func test_words_reach_the_enemy_weaker_and_by_temperament() -> void:
	var troll := _spawn(&"troll", Vector2(600, 400), 1)
	var militia := _spawn(&"militia", Vector2(680, 400), 0)
	var veteran := _spawn(&"swordsman", Vector2(600, 330), 0)
	veteran.veteran_grade = 3
	var bones := _spawn(&"bone_guard", Vector2(520, 470), 0)
	var brute := _db.talk.profiles[&"brute"]
	TalkMood.apply(_talk, _world, troll, brute, BattleTalk.Effect.TAUNT)
	var full := _rules.taunt_shock * _rules.enemy_factor
	assert_true(full < _rules.taunt_shock, "weaker than on friends")
	assert_eq(militia.shock, roundi(full * _db.talk.profiles[&"militia"].susceptible))
	assert_eq(bones.shock, 0, "the undead do not care")
	var provoked := _spawn(&"orc_raider", Vector2(1500, 400), 1)
	var taunter := _spawn(&"gendarme", Vector2(1420, 400), 0)
	TalkMood.apply(_talk, _world, taunter, _db.talk.profiles[&"noble"], BattleTalk.Effect.TAUNT)
	assert_eq(provoked.shock, 0)
	assert_true(provoked.heart > 0, "orcs take a taunt as a challenge")


func test_repeated_words_fade_and_heart_is_capped() -> void:
	var speaker := _spawn(&"captain", Vector2(600, 400), 0)
	var listener := _spawn(&"militia", Vector2(680, 400), 0)
	var profile := _db.talk.profiles[&"officer"]
	TalkMood.apply(_talk, _world, speaker, profile, BattleTalk.Effect.CHEER)
	var first := listener.heart
	TalkMood.apply(_talk, _world, speaker, profile, BattleTalk.Effect.CHEER)
	assert_eq(
		listener.heart - first, roundi(_rules.cheer_heart * 1.3 / 2.0), "half the second time"
	)
	for i in 30:
		TalkMood.apply(_talk, _world, speaker, profile, BattleTalk.Effect.CHEER)
	assert_true(listener.heart <= _rules.heart_cap)


func test_one_line_reaches_a_limited_number_of_squads() -> void:
	var speaker := _spawn(&"captain", Vector2(600, 400), 0)
	var heard := []
	for i in 12:
		heard.append(_spawn(&"militia", Vector2(560 + (i % 4) * 30, 340 + (i / 4) * 50), 0))
	TalkMood.apply(_talk, _world, speaker, _db.talk.profiles[&"officer"], BattleTalk.Effect.CHEER)
	var count := 0
	for squad: SimSquad in heard:
		count += int(squad.heart > 0)
	assert_eq(count, _rules.max_recipients)


func test_words_alone_never_break_a_steady_squad_nor_raise_new_talk() -> void:
	var panicking := _spawn(&"militia", Vector2(600, 400), 0)
	var neighbour := _spawn(&"militia", Vector2(680, 400), 0)
	neighbour.shock = BattleTalk.FEAR_CEILING - 2
	for i in 20:
		TalkMood.apply(
			_talk, _world, panicking, _db.talk.profiles[&"militia"], BattleTalk.Effect.FEAR
		)
	assert_eq(neighbour.shock, BattleTalk.FEAR_CEILING, "panic from words stops at the ceiling")
	assert_eq(_talk.pending.size(), 0, "effects never note new moments")


func test_officers_steady_their_men() -> void:
	var officer := _spawn(&"captain", Vector2(600, 400), 0)
	var shaken := _spawn(&"militia", Vector2(680, 400), 0)
	shaken.shock = 30
	TalkMood.apply(_talk, _world, officer, _db.talk.profiles[&"officer"], BattleTalk.Effect.STEADY)
	assert_true(shaken.shock < 30)
	var effect := BattleTalk.effect_of(&"panic", _db.talk.profiles[&"officer"])
	assert_eq(effect, BattleTalk.Effect.STEADY)
	assert_eq(BattleTalk.effect_of(&"panic", _db.talk.profiles[&"militia"]), BattleTalk.Effect.FEAR)


## In a conversation, as in a single line, only officers' words steady others: a pikeman's
## joke with a "steady" step (shot_pikes used to have one) must not take shock away.
func test_only_officers_steady_in_a_conversation() -> void:
	for kind: StringName in [&"pikeman", &"captain"]:
		before_each()
		var speaker := _spawn(kind, Vector2(600, 400), 0)
		var shaken := _spawn(&"militia", Vector2(680, 400), 0)
		shaken.shock = 30
		var step := TalkCatalog.Step.new()
		step.by = &"opener"
		step.text = "Steady."
		step.effect = &"steady"
		var chat := BattleTalk.Chat.new()
		chat.talk = TalkCatalog.Talk.new()
		chat.talk.steps.append(step)
		chat.squads[&"opener"] = speaker.id
		TalkChat.say_step(_talk, _world, chat, 0)
		if kind == &"captain":
			assert_true(shaken.shock < 30, "an officer steadies")
		else:
			assert_eq(shaken.shock, 30, "a pikeman does not")


func test_a_conversation_runs_its_steps_and_breaks_off_when_someone_falls() -> void:
	var troll := _spawn(&"troll", Vector2(800, 400), 1)
	var pikes := _spawn(&"pikeman", Vector2(650, 400), 0)
	_spawn(&"swordsman", Vector2(620, 520), 0)
	var opened := _open_chat(troll, &"approach", &"brute_pikes")
	assert_true(opened, "the troll's taunt found its answer")
	var spoken := 1
	for i in _rules.step_ticks * 3:
		_world.tick += 1
		_world.events.clear()
		TalkChat.advance(_talk, _world)
		spoken += _lines()
	assert_eq(spoken, 3, "taunt, answer, and a third voice")
	before_each()
	troll = _spawn(&"troll", Vector2(800, 400), 1)
	pikes = _spawn(&"pikeman", Vector2(650, 400), 0)
	_spawn(&"swordsman", Vector2(620, 520), 0)
	assert_true(_open_chat(troll, &"approach", &"brute_pikes"))
	for unit in pikes.members:
		unit.state = SimUnit.State.DEAD
	pikes.routed = true
	_world.tick += _rules.step_ticks
	_world.events.clear()
	TalkChat.advance(_talk, _world)
	assert_eq(_lines(), 0, "the answer died with the pikemen")
	assert_true(_talk.chats.is_empty())


func test_rewritten_bombardment_banter_replies_in_order() -> void:
	var mage := _spawn(&"fire_mage", Vector2(600, 400), 0)
	var soldier := _spawn(&"swordsman", Vector2(680, 400), 0)
	assert_true(_open_chat(mage, &"bombard", &"mage_crew"))
	var english := PackedStringArray(
		[
			"A falling stone is beyond our power.",
			"My father said to mind what's in your power. Your knees, for one. Down here!",
			"Move over. I mean to make use of them."
		]
	)
	var russian := PackedStringArray(
		[
			"Летящий камень не в нашей власти.",
			"Отец говорил: распоряжайся тем, что в твоей власти. Колени — в вашей. Пригнитесь!",
			"Подвинься. Сейчас ими и воспользуюсь."
		]
	)
	var speakers := PackedInt32Array([mage.id, soldier.id, mage.id])
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	for i in english.size():
		if i > 0:
			_world.tick += _rules.step_ticks
			_world.events.clear()
			TalkChat.advance(_talk, _world)
		assert_eq(_lines(), 1)
		if _world.events.is_empty():
			break
		var event := _world.events[0]
		assert_eq(event.source_id, speakers[i])
		assert_eq(event.line, english[i])
		assert_eq(str(TranslationServer.translate(event.line)), russian[i])
	TranslationServer.set_locale(locale)
	assert_true(_talk.chats.is_empty())


func test_rewritten_grave_exchange_replies_from_the_enemy() -> void:
	var hunter := _spawn(&"witch_hunter", Vector2(600, 400), 0)
	_spawn(&"necromancer", Vector2(650, 400), 0)
	var enemy := _spawn(&"necromancer", Vector2(720, 400), 1)
	assert_true(_open_chat(hunter, &"dread", &"new_grave_debt"))
	assert_eq(
		_said(_world),
		"Getting a dead man on his feet doesn't give you the right to tell him where to walk."
	)
	_world.tick += _rules.step_ticks
	_world.events.clear()
	TalkChat.advance(_talk, _world)
	assert_eq(_lines(), 1)
	if _world.events.is_empty():
		return
	assert_eq(_world.events[0].source_id, enemy.id)
	assert_eq(_world.events[0].source_team, 1)
	assert_eq(_said(_world), "Did the men who gave you your orders explain that distinction?")
	assert_true(_talk.chats.is_empty())


func test_self_awareness_is_rare_and_capped() -> void:
	var awoke := 0
	for i in 2000:
		var squad := _spawn(&"militia", Vector2(200 + (i % 40) * 50, 100 + (i / 40) * 10), 0)
		TalkAwareness.strange(_talk, _world, squad)
		awoke += int(squad.awareness > 0)
	var share := awoke / 2000.0
	assert_true(share > 0.02 and share < 0.06, "%.3f of strange moments, rules 4%%" % share)
	assert_true(_talk.awakened <= _rules.aware_max)


func test_a_brave_awakening_turns_a_fleeing_squad_around() -> void:
	var squad := _spawn(&"militia", Vector2(400, 400), 0)
	squad.routed = true
	squad.awareness = 2
	var profile := _db.talk.profiles[&"aware_common"]
	_rules.aware_positive = 100
	TalkAwareness.react(_talk, _world, squad, profile)
	assert_false(squad.routed, "drawn, so why be afraid")
	assert_true(_talk.stats.has("aware_rally"))


func test_awareness_effects_can_be_switched_off_by_the_scenario() -> void:
	_talk.awareness_effects = false
	var squad := _spawn(&"militia", Vector2(400, 400), 0)
	squad.routed = true
	squad.awareness = 2
	_rules.aware_positive = 100
	TalkAwareness.react(_talk, _world, squad, _db.talk.profiles[&"aware_common"])
	assert_true(squad.routed, "the words come, the effect does not")
	assert_eq(_lines(), 1)


func test_what_a_line_says_never_changes_the_battle() -> void:
	var source := FileAccess.get_file_as_string(TalkCatalog.PATH)
	var data: Dictionary = DataConvert.parse_json(source)
	var lines: Dictionary = data["lines"]
	for profile: String in lines:
		var by_situation: Dictionary = lines[profile]
		for situation: String in by_situation:
			(by_situation[situation] as Array).append(
				"An extra %s line for %s." % [situation, profile]
			)
	var reworded := TalkCatalog.parse(JSON.stringify(data), _db)
	assert_empty(reworded.errors)
	var a := BattleSetup.from_replay(_db, BattleSetup.commander_replay(31, 1, 0))
	var b := BattleSetup.from_replay(_db, BattleSetup.commander_replay(31, 1, 0))
	b.talk = BattleTalk.new(reworded, _rules, 31)
	var different := false
	for i in SimWorld.TICK_RATE * 60:
		a.step()
		b.step()
		different = different or _said(a) != _said(b)
	assert_true(different, "the words differ")
	assert_eq(a.checksum(), b.checksum(), "the battle does not")


func test_chatter_leaves_the_combat_dice_alone() -> void:
	var line := _spawn(&"swordsman", Vector2(600, 400), 0)
	_spawn(&"militia", Vector2(680, 400), 0)
	var dice := _world.rng.state
	for i in 50:
		_talk.note(line, &"success")
		TalkAwareness.strange(_talk, _world, line)
		_talk.update(_world)
		_world.tick += 1
	assert_eq(_world.rng.state, dice)


func test_old_replays_play_without_chatter() -> void:
	var replay := BattleSetup.commander_replay(5, 1, 0)
	replay.setup.erase("talk")
	assert_true(BattleSetup.from_replay(_db, replay).talk == null)
	assert_true(BattleSetup.from_replay(_db, BattleSetup.commander_replay(5, 1, 0)).talk != null)


func test_a_battle_with_chatter_is_deterministic() -> void:
	var a := BattleSetup.from_replay(_db, BattleSetup.commander_replay(44, 2, 0))
	var b := BattleSetup.from_replay(_db, BattleSetup.commander_replay(44, 2, 0))
	for i in SimWorld.TICK_RATE * 90:
		a.step()
		b.step()
	assert_true(a.talk.spoken > 0, "they talked")
	assert_eq(a.talk.spoken, b.talk.spoken)
	assert_eq(a.checksum(), b.checksum())


func _spawn(kind: StringName, point: Vector2, team: int) -> SimSquad:
	return _world.spawn_squad(kind, team, point, Vector2.RIGHT if team == 0 else Vector2.LEFT)


func _say(squad: SimSquad, situation: StringName) -> void:
	_world.events.clear()
	_talk.note(squad, situation)
	_talk.update(_world)


func _lines() -> int:
	var count := 0
	for event in _world.events:
		count += int(event.type == SimEvent.Type.TALK)
	return count


func _said(world: SimWorld) -> String:
	var words := ""
	for event in world.events:
		if event.type == SimEvent.Type.TALK:
			words += event.line
	return words


## Opens conversation [param id] for [param opener] on [param situation] (forcing the dice).
func _open_chat(opener: SimSquad, situation: StringName, id: StringName) -> bool:
	var keep: Array = _db.talk.talks[situation]
	var only: Array = keep.filter(func(talk: TalkCatalog.Talk) -> bool: return talk.id == id)
	_db.talk.talks[situation] = only
	_world.events.clear()
	var opened := false
	for i in 40:  # the dice decide whether a talk opens: give them a few tries
		if TalkChat.try_chat(_talk, _world, opener, situation):
			opened = true
			break
	_db.talk.talks[situation] = keep
	return opened


func test_hidden_awareness_achievements_are_earned_from_the_battle_stats() -> void:
	var path := "user://talk-achievements-test.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var progress := Progress.new(path)
	progress._ready()
	var listing := progress.listing()
	assert_false(listing.contains("Beyond the screen"), "hidden until earned")
	var world := BattleSetup.from_replay(_db, BattleSetup.commander_replay(8, 1, 0))
	world.talk.stats["aware_first"] = true
	world.talk.stats["vets_question"] = true
	progress.record_battle(world, BattleSetup.commander_replay(8, 1, 0), true)
	var unlocked := progress.unlocked
	assert_true("AWARE_FIRST" in unlocked and "AWARE_VETERANS" in unlocked)
	assert_false("AWARE_RALLY" in unlocked)
	progress.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_rough_alternates_cover_barks_and_conversations() -> void:
	assert_eq(_db.talk.rough.size(), 120)
	var rough := "Closer, you bastard. Come see what we sharpen."
	var base := "Come closer. You'll see which end we sharpen."
	assert_eq(_db.talk.rough.get(base), rough)
	assert_true(_db.talk.all_texts().has(rough), "included in existing localization check")


func test_rough_alternatives_cannot_point_to_other_rough_alternatives() -> void:
	var source := FileAccess.get_file_as_string(TalkCatalog.PATH)
	var data: Dictionary = DataConvert.parse_json(source)
	data["rough"] = {
		"Come closer. You'll see which end we sharpen.": "Only this is allowed.",
		"Only this is allowed.": "A rough line must never become a base line.",
	}
	var catalog := TalkCatalog.parse(JSON.stringify(data), _db)
	assert_eq(catalog.rough.size(), 1)
	assert_eq(catalog.errors.size(), 1)
