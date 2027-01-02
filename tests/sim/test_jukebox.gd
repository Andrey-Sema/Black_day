extends TestCase
## The music player: the score follows the battle, the player's lists, shuffle without a piece
## heard twice running, five playlists, and the window that shows it all.

const Deck := preload("res://src/view/art/music_deck.gd")


func _silent_player() -> Jukebox:
	var player := Jukebox.new()
	player.deck.audible = false
	return player


## Lets the current piece run to its end.
func _finish(player: Jukebox) -> void:
	player.step(player.deck.left() - Deck.HANDOVER * 0.5, 0.0)
	player.step(0.01, 0.0)


func test_the_library_is_complete() -> void:
	var library := MusicLibrary.load_default()
	assert_eq(library.errors, PackedStringArray())
	assert_eq(library.scene(&"siege"), PackedStringArray(["vaults", "streets", "walls"]))
	for id in library.order:
		assert_true(library.tracks[id].length() > 5.0, id)
	var files := 0
	for file in DirAccess.get_files_at("res://assets/audio"):
		if file.begins_with("music_") and file.get_extension() == "ogg":
			files += 1
	assert_eq(library.order.size(), files, "every piece in the game can be chosen")


func test_a_broken_library_says_what_is_wrong() -> void:
	var library := MusicLibrary.new()
	library.read({"tracks": [{"id": "a", "name": "A", "file": "none.ogg"}], "scenes": {}})
	assert_true(library.errors.size() > MusicLibrary.SCENES.size())
	assert_true(library.tracks.is_empty())


func test_a_siege_opens_under_the_vaults_and_goes_on_to_the_walls() -> void:
	var player := _silent_player()
	player.follow(&"menu")
	assert_eq(player.track, "woyens")
	player.follow(&"calm")
	assert_eq(player.track, "quiet")
	player.follow(&"siege")
	var heard: Array[String] = [player.track]
	for i in 3:
		_finish(player)
		heard.append(player.track)
	assert_eq(heard, ["vaults", "streets", "walls", "vaults"] as Array[String])
	player.free()


func test_the_siege_goes_on_from_the_same_bar_after_an_alarm() -> void:
	var player := _silent_player()
	player.follow(&"siege")
	_finish(player)
	player.step(30.0, 0.0)
	var bar := player.deck.heard
	player.follow(&"alarm")
	assert_eq(player.track, "tension")
	player.step(5.0, 0.0)
	player.follow(&"siege")
	assert_eq(player.track, "streets")
	assert_near(player.deck.heard, bar, 0.01)
	player.follow(&"calm")
	player.follow(&"siege")
	assert_eq(player.track, "vaults", "a new siege starts from the beginning")
	player.free()


func test_a_fanfare_plays_once() -> void:
	var player := _silent_player()
	player.follow(&"siege")
	player.follow(&"victory")
	for i in 3:
		player.step(player.deck.left() + 1.0, 0.0)
	assert_eq(player.track, "victory")
	assert_eq(player.deck.left(), 0.0)
	player.free()


func test_shuffle_plays_everything_and_never_one_piece_twice_running() -> void:
	for seed_value in 40:
		var queue := MusicQueue.new(seed_value)
		var list := PackedStringArray(["a", "b", "c", "d", "e"])
		queue.set_list(list)
		var last := queue.begin(MusicChoice.Order.SHUFFLE)
		var first_round := {last: true}
		for i in 60:
			var now := queue.next(MusicChoice.Order.SHUFFLE)
			assert_true(now != last, "seed %d, turn %d" % [seed_value, i])
			if i < list.size() - 1:
				first_round[now] = true
			last = now
		assert_eq(first_round.size(), list.size(), "all of them before any comes back")


func test_the_queue_goes_back_and_repeats() -> void:
	var queue := MusicQueue.new(1)
	assert_eq(queue.next(MusicChoice.Order.SHUFFLE), "", "nothing to play")
	queue.set_list(PackedStringArray(["a", "b", "c"]))
	assert_eq(queue.begin(MusicChoice.Order.IN_ORDER), "a")
	assert_eq(queue.next(MusicChoice.Order.REPEAT_ONE), "a")
	assert_eq(queue.next(MusicChoice.Order.REPEAT_ONE, true), "b", "asked, it moves on")
	assert_eq(queue.play_at(2), "c")
	assert_eq(queue.previous(), "b")
	assert_eq(queue.previous(), "a")
	assert_eq(queue.previous(), "c", "the end of the list")
	assert_true(queue.set_list(PackedStringArray(["c", "b"])), "the piece keeps playing")
	assert_eq(queue.current(), "c")
	queue.set_list(PackedStringArray(["b"]))
	assert_eq(queue.next(MusicChoice.Order.SHUFFLE), "b", "one piece is all there is")


func test_the_players_list_plays_over_the_score() -> void:
	var player := _silent_player()
	var index := player.choice.add_playlist("Night")
	var source := MusicChoice.list_source(index)
	player.follow(&"menu")
	player.choose(source)
	assert_true(player.scored(), "an empty playlist changes nothing")
	player.choice.set_tracks(source, PackedStringArray(["defeat", "walls"]))
	player.choose(source)
	assert_eq(player.track, "defeat")
	player.follow(&"siege")
	assert_eq(player.track, "defeat", "the battle does not touch it")
	_finish(player)
	assert_eq(player.track, "walls", "in a list a lament is a piece like any other")
	player.follow(&"alarm")
	assert_eq(player.track, "walls")
	player.choice.cues = true
	player.follow(&"alarm")
	assert_eq(player.track, "tension", "the player asked for the alarm")
	player.follow(&"siege")
	assert_eq(player.track, "walls")
	player.choose(MusicChoice.SCORE)
	assert_eq(player.track, "vaults")
	player.free()


func test_the_player_puts_the_siege_in_order() -> void:
	var player := _silent_player()
	player.choice.set_tracks(MusicChoice.BATTLE, PackedStringArray(["walls", "woyens"]))
	player.follow(&"siege")
	assert_eq(player.track, "walls")
	_finish(player)
	assert_eq(player.track, "woyens")
	player.choice.set_tracks(MusicChoice.BATTLE, PackedStringArray())
	player.follow(&"calm")
	player.follow(&"siege")
	assert_eq(player.track, "vaults", "an empty list is the game's own order")
	player.free()


func test_the_buttons_of_the_player() -> void:
	var player := _silent_player()
	player.play(MusicChoice.ALL, 1)
	assert_eq(player.track, player.library.order[1])
	player.toggle_pause()
	var bar := player.deck.heard
	player.step(3.0, 0.0)
	assert_eq(player.deck.heard, bar, "paused")
	player.next()
	assert_eq(player.track, player.library.order[2])
	assert_false(player.deck.paused)
	player.step(Jukebox.RESTART_AFTER + 1.0, 0.0)
	player.previous()
	assert_eq(player.track, player.library.order[2], "late in a piece: from its start")
	assert_eq(player.deck.heard, 0.0)
	player.previous()
	assert_eq(player.track, player.library.order[1])
	player.free()


func test_one_piece_gives_way_to_the_next() -> void:
	var library := MusicLibrary.load_default()
	var deck := Deck.new()
	deck.audible = false
	deck.turn_to(library.tracks["quiet"].stream(), 0.0)
	deck.step(0.1, -21.0)
	assert_near(deck._players[deck._front].volume_db, -21.0, 0.1)
	var old := deck._front
	deck.turn_to(library.tracks["vaults"].stream(), 13.0)
	assert_eq(deck.share, 0.0)
	deck.step(Deck.FADE * 0.5, -21.0)
	assert_near(deck._players[old].volume_db, -24.0, 0.1)
	assert_near(deck._players[1 - old].volume_db, -24.0 + 13.0, 0.1)
	deck.step(Deck.FADE, -21.0)
	assert_true(deck._players[old].stream == null, "the old piece is let go")
	deck.silence()
	deck.free()


func test_deleting_what_is_no_playlist_changes_nothing() -> void:
	var choice := MusicChoice.new()
	choice.add_playlist("Kept")
	choice.source = MusicChoice.ALL
	for index: int in [choice.list_index(MusicChoice.SCORE), 1]:
		choice.remove_playlist(index)
	assert_eq(choice.playlists.size(), 1)
	assert_eq(choice.source, MusicChoice.ALL, "the music that plays goes on")


func test_there_are_at_most_five_playlists() -> void:
	var choice := MusicChoice.new()
	for i in MusicChoice.MAX_PLAYLISTS:
		assert_eq(choice.add_playlist("List %d" % i), i)
	assert_eq(choice.add_playlist("One more"), -1)
	choice.source = MusicChoice.list_source(3)
	choice.remove_playlist(1)
	assert_eq(choice.source, MusicChoice.list_source(2), "the same list goes on")
	assert_eq(choice.playlists[2].name, "List 3")
	choice.remove_playlist(2)
	assert_eq(choice.source, MusicChoice.SCORE)
	choice.rename(0, "   ")
	assert_eq(choice.playlists[0].name, "List 0", "a playlist keeps a name")


func test_the_choice_is_saved_with_the_options() -> void:
	var options := GameOptions.new()
	options.music.add_playlist("Night watch")
	options.music.set_tracks("list:0", PackedStringArray(["walls", "quiet"]))
	options.music.set_tracks(MusicChoice.BATTLE, PackedStringArray(["streets"]))
	options.music.source = "list:0"
	options.music.order = MusicChoice.Order.SHUFFLE
	options.music.cues = true
	var again := GameOptions.new()
	again.apply(DataConvert.parse_json(JSON.stringify(options.snapshot())) as Dictionary)
	assert_eq(again.music.snapshot(), options.music.snapshot())
	assert_eq(again.music.playlists[0].name, "Night watch")


func test_a_broken_choice_falls_back_to_the_score() -> void:
	var choice := MusicChoice.new()
	choice.apply("nonsense")
	assert_eq(choice.source, MusicChoice.SCORE)
	choice.apply({"source": "list:7", "order": 99, "playlists": [3, {"tracks": [1, "gone"]}]})
	assert_eq(choice.source, MusicChoice.SCORE)
	assert_eq(choice.order, MusicChoice.Order.REPEAT_ONE)
	assert_eq(choice.playlists.size(), 1)
	assert_eq(choice.tracks_of("list:0", MusicLibrary.load_default()).size(), 0, "no such piece")


func test_the_window_shows_and_rearranges_a_playlist() -> void:
	var options := GameOptions.new()
	options._path = "user://test-music-options.json"
	options.music.add_playlist("Mine")
	options.music.set_tracks("list:0", PackedStringArray(["walls", "quiet"]))
	var player := _silent_player()
	tree.root.add_child(player)
	var window := MusicWindow.new()
	tree.root.add_child(window)
	window.bind(player, options)
	player.follow(&"menu")
	window.open()
	await frames(1)
	assert_true(window.visible)
	for source: String in [MusicChoice.SCORE, MusicChoice.ALL, MusicChoice.BATTLE, "list:0"]:
		window.show_source(source)
		assert_eq(window.shown, source)
	assert_eq(window._rows.get_child_count(), 2)
	window._listen.pressed.emit()
	assert_eq(player.track, "walls", "the options' lists are the ones that play")
	window.hide()
	window.queue_free()
	player.silence()
	player.queue_free()
	await frames(2)
	DirAccess.remove_absolute("user://test-music-options.json")


func test_both_menus_open_the_player() -> void:
	var menu := GameMenu.new()
	tree.root.add_child(menu)
	await frames(1)
	assert_true(menu.has_item(&"music"))
	menu.open(GameMenu.Mode.PAUSE)
	assert_true(menu.has_item(&"music"), "in a battle too")
	menu.queue_free()
	await frames(1)


func test_evacuation_hands_over_to_retreat_once() -> void:
	for seconds: float in [140.0, 180.0]:
		var player := _silent_player()
		player.follow(&"evacuation")
		assert_eq(player.track, "before_dusk")
		player.step(seconds, 0.0)
		player.follow(&"retreat")
		assert_eq(player.track, "still_alive")
		player.step(1.25, 0.0)
		var expected := 0.5 if seconds == 140.0 else 0.125
		assert_true(absf(player.deck.share - expected) < 0.01)
		_finish(player)
		assert_true(player.deck.left() < Deck.HANDOVER)
		player.follow(&"calm")
		player.follow(&"evacuation")
		assert_eq(player.deck.heard, 0.0)
		player.free()


func test_story_cues_leave_the_music_running() -> void:
	var player := Jukebox.new()
	tree.root.add_child(player)
	player.follow(&"personal")
	player.step(0.1, -21.0)
	var song := player.deck.current
	for id in Jukebox.CUES:
		var clip := Jukebox.CUES[id] as AudioStreamOggVorbis
		assert_true(not clip.loop and clip.get_length() >= 5.9)
		player.play_cue(id)
		assert_eq(player._cue_player.stream, clip)
		player.step(0.2, -21.0)
		assert_true(player._duck_db < 0.0)
		assert_eq(player.deck.current, song)
		player.stop_cue()
		player.step(1.0, -21.0)
		assert_eq(player._duck_db, 0.0)
	player.toggle_pause()
	player.play_cue(&"luck")
	assert_true(player._cue_player.stream == null)
	player.silence()
	player.free()
