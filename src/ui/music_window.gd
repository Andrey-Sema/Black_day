class_name MusicWindow
extends Window
## The music player: what plays now, whose choice it is (the game's score, every piece, the
## siege's sequence or one of the player's five playlists) and the pieces of the chosen list.
## Changes are heard at once and saved when the window closes or a list changes.
##
## The left column picks the list that is shown; "Listen" or a piece's play button makes it the
## one that plays. "By the course of the game" gives the music back to the battle.

const TARGET_SIZE := Vector2i(980, 700)
const MUTED := UiTheme.MUTED
const GOLD := UiTheme.GOLD
const ORDER_NAMES: Array[String] = ["In order", "Shuffle", "Repeat one"]
const ORDER_HINTS: Array[String] = [
	"One piece after another, then from the start again.",
	"In a random order: every piece once, never the same one twice running.",
	"The same piece again and again.",
]
const NOTES: Dictionary[String, String] = {
	MusicChoice.SCORE:
	"Music for the moment: the menu, the preparations, the siege, danger, the end.",
	MusicChoice.ALL: "Every piece of music in the game.",
	MusicChoice.BATTLE:
	"What is heard during a siege, from its first minute. Put the pieces in the order you like.",
}

var options: GameOptions
var jukebox: Jukebox
## The source shown on the right (not necessarily the one that plays).
var shown: String = MusicChoice.SCORE
var _now := Label.new()
var _from := Label.new()
var _time := Label.new()
var _bar := HSlider.new()
var _pause := MusicButton.new(MusicButton.Sign.PAUSE, "Pause or go on", 46.0)
var _orders: Array[Button] = []
var _volume := HSlider.new()
var _sources := VBoxContainer.new()
var _title := Label.new()
var _note := Label.new()
var _name := LineEdit.new()
var _listen := Button.new()
var _add := MenuButton.new()
var _reset := Button.new()
var _delete := Button.new()
var _cues := CheckButton.new()
var _rows := VBoxContainer.new()
var _dragging: bool = false
## Slots of the "add to" menus: menu id -> source.
var _targets: PackedStringArray = []


func _init() -> void:
	title = "Music"
	exclusive = true
	transient = true
	unresizable = true
	visible = false
	close_requested.connect(close)
	var surface := PanelContainer.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.add_theme_stylebox_override(
		"panel", UiTheme.plate(UiTheme.SURFACE, Color.TRANSPARENT, 18.0, 0, 0)
	)
	add_child(surface)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	surface.add_child(column)
	_build_deck(column)
	var halves := HBoxContainer.new()
	halves.size_flags_vertical = Control.SIZE_EXPAND_FILL
	halves.add_theme_constant_override("separation", 14)
	column.add_child(halves)
	var left := ScrollContainer.new()
	left.custom_minimum_size.x = 270
	left.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	halves.add_child(left)
	_sources.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sources.add_theme_constant_override("separation", 5)
	left.add_child(_sources)
	_build_page(halves)
	var done := Button.new()
	done.text = "Close"
	done.custom_minimum_size = Vector2(130.0, 40.0)
	done.size_flags_horizontal = Control.SIZE_SHRINK_END
	UiTheme.primary(done)
	done.pressed.connect(close)
	column.add_child(done)
	set_process(false)


func bind(player: Jukebox, state: GameOptions) -> void:
	jukebox = player
	options = state
	jukebox.choice = state.music
	if not jukebox.turned.is_connected(_on_turned):
		jukebox.turned.connect(_on_turned)


func open() -> void:
	if jukebox == null:
		return
	shown = jukebox.choice.source
	title = tr("Music")
	_volume.set_value_no_signal(options.volumes[1])
	refresh()
	popup_centered_clamped(TARGET_SIZE, 0.95)
	set_process(true)


func close() -> void:
	hide()
	set_process(false)
	_name.release_focus()
	_save()


## Shows [param source] on the right.
func show_source(source: String) -> void:
	_rename()
	shown = source
	refresh()


func refresh() -> void:
	if jukebox == null:
		return
	if MusicChoice.LIST in shown and jukebox.choice.list_index(shown) < 0:
		shown = MusicChoice.SCORE
	_show_now()
	_show_sources()
	_show_page()


func _process(_delta: float) -> void:
	var length := _length()
	_time.text = "%s / %s" % [clock(jukebox.deck.heard), clock(length)]
	if not _dragging:
		_bar.max_value = maxf(length, 1.0)
		_bar.set_value_no_signal(minf(jukebox.deck.heard, length))


static func clock(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


# --- The deck: what plays now -----------------------------------------------------------


func _build_deck(column: VBoxContainer) -> void:
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override(
		"panel", UiTheme.plate(Color("14171c"), Color("8d714a"), 14.0)
	)
	column.add_child(plate)
	var deck := VBoxContainer.new()
	deck.add_theme_constant_override("separation", 8)
	plate.add_child(deck)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	deck.add_child(top)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	top.add_child(words)
	_now.add_theme_font_size_override("font_size", 24)
	_now.add_theme_color_override("font_color", GOLD)
	_now.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(_now)
	_from.add_theme_color_override("font_color", MUTED)
	_from.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(_from)
	var previous := MusicButton.new(MusicButton.Sign.PREVIOUS, "Previous piece", 46.0)
	previous.pressed.connect(func() -> void: jukebox.previous())
	top.add_child(previous)
	_pause.pressed.connect(func() -> void: jukebox.toggle_pause())
	top.add_child(_pause)
	var next := MusicButton.new(MusicButton.Sign.NEXT, "Next piece", 46.0)
	next.pressed.connect(func() -> void: jukebox.next())
	top.add_child(next)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	deck.add_child(line)
	_bar.step = 0.1
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.tooltip_text = "Drag to another place in the piece"
	_bar.drag_started.connect(func() -> void: _dragging = true)
	_bar.drag_ended.connect(_on_dragged)
	line.add_child(_bar)
	_time.custom_minimum_size.x = 104
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(_time)
	var ways := HBoxContainer.new()
	ways.add_theme_constant_override("separation", 6)
	deck.add_child(ways)
	var group := ButtonGroup.new()
	for i in ORDER_NAMES.size():
		var button := Button.new()
		button.text = ORDER_NAMES[i]
		button.tooltip_text = ORDER_HINTS[i]
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size = Vector2(120.0, 36.0)
		button.pressed.connect(_set_order.bind(i))
		ways.add_child(button)
		_orders.append(button)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ways.add_child(gap)
	var label := Label.new()
	label.text = "Volume"
	ways.add_child(label)
	_volume.custom_minimum_size.x = 170
	_volume.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_volume.value_changed.connect(_set_volume)
	ways.add_child(_volume)


func _show_now() -> void:
	var library := jukebox.library
	_now.text = tr(library.name_of(jukebox.track)) if not jukebox.track.is_empty() else "..."
	_from.text = (
		tr("By the course of the game") if jukebox.scored() else source_name(jukebox.choice.source)
	)
	_pause.sign_shown = MusicButton.Sign.PLAY if jukebox.deck.paused else MusicButton.Sign.PAUSE
	_orders[jukebox.choice.order].set_pressed_no_signal(true)


func _length() -> float:
	return jukebox.deck.current.get_length() if jukebox.deck.current != null else 0.0


func _on_dragged(_changed: bool) -> void:
	_dragging = false
	jukebox.deck.seek(_bar.value)


func _set_order(order: int) -> void:
	jukebox.choice.order = order as MusicChoice.Order
	_save()


func _set_volume(value: float) -> void:
	options.volumes[1] = roundi(value)
	options.apply_audio()


func _on_turned() -> void:
	if visible:
		refresh()


# --- The sources -------------------------------------------------------------------------


func source_name(source: String) -> String:
	var index := jukebox.choice.list_index(source)
	if index >= 0:
		return jukebox.choice.playlists[index].name
	match source:
		MusicChoice.ALL:
			return tr("All music")
		MusicChoice.BATTLE:
			return tr("Siege music")
	return tr("By the course of the game")


func _show_sources() -> void:
	_clear(_sources)
	for source: String in [MusicChoice.SCORE, MusicChoice.ALL, MusicChoice.BATTLE]:
		_sources.add_child(_source_button(source))
	var choice := jukebox.choice
	var heading := UiTheme.heading("My playlists", 17)
	_sources.add_child(heading)
	for i in choice.playlists.size():
		_sources.add_child(_source_button(MusicChoice.list_source(i)))
	var create := Button.new()
	create.text = tr("New playlist (%d of %d)") % [choice.playlists.size(), choice.MAX_PLAYLISTS]
	create.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	create.custom_minimum_size.y = 40
	create.disabled = choice.playlists.size() >= MusicChoice.MAX_PLAYLISTS
	create.pressed.connect(_create)
	_sources.add_child(create)


func _source_button(source: String) -> Button:
	var button := Button.new()
	button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	button.text = source_name(source)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.custom_minimum_size.y = 40
	button.toggle_mode = true
	button.set_pressed_no_signal(source == shown)
	if source == jukebox.choice.source:
		button.add_theme_color_override("font_color", GOLD)
		button.add_theme_color_override("font_pressed_color", GOLD)
		button.tooltip_text = tr("Playing now")
	button.pressed.connect(show_source.bind(source))
	return button


func _create() -> void:
	_rename()
	var index := jukebox.choice.add_playlist(
		tr("Playlist %d") % (jukebox.choice.playlists.size() + 1)
	)
	if index < 0:
		return
	shown = MusicChoice.list_source(index)
	_save()
	refresh()


# --- The page of one source ----------------------------------------------------------------


func _build_page(halves: HBoxContainer) -> void:
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 8)
	halves.add_child(page)
	_title.add_theme_font_size_override("font_size", 21)
	_title.add_theme_color_override("font_color", GOLD)
	_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	page.add_child(_title)
	_name.max_length = MusicChoice.MAX_NAME
	_name.tooltip_text = "The playlist's name"
	_name.text_submitted.connect(func(_text: String) -> void: _name.release_focus())
	_name.focus_exited.connect(_on_named)
	page.add_child(_name)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_color_override("font_color", MUTED)
	page.add_child(_note)
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", 8)
	tools.add_theme_constant_override("v_separation", 6)
	page.add_child(tools)
	_listen.text = "Listen"
	UiTheme.primary(_listen)
	_listen.pressed.connect(_on_listen)
	_add.text = "Add a piece"
	_add.flat = false
	_add.get_popup().id_pressed.connect(_on_add)
	_reset.text = "The game's own order"
	_reset.pressed.connect(func() -> void: _change(PackedStringArray()))
	_delete.text = "Delete playlist"
	_delete.pressed.connect(_on_delete)
	for button: Button in [_listen, _add, _reset, _delete]:
		button.custom_minimum_size = Vector2(120.0, 38.0)
		tools.add_child(button)
	_cues.text = "Alarm and the end of a battle over my music"
	_cues.tooltip_text = "The gate in danger, a victory or a defeat still have their own music."
	_cues.toggled.connect(_set_cues)
	page.add_child(_cues)
	var sheet := PanelContainer.new()
	sheet.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sheet.add_theme_stylebox_override("panel", UiTheme.plate(Color("14171c"), Color("2f3238"), 8.0))
	page.add_child(sheet)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sheet.add_child(scroll)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 4)
	scroll.add_child(_rows)


func _show_page() -> void:
	var choice := jukebox.choice
	var tracks := choice.tracks_of(shown, jukebox.library)
	var own := choice.list_index(shown) >= 0
	var editable := choice.editable(shown)
	_title.visible = not own
	_title.text = source_name(shown)
	_name.visible = own
	if own and not _name.has_focus():
		_name.text = source_name(shown)
	_note.text = tr(str(NOTES.get(shown, "")))
	if own and tracks.is_empty():
		_note.text = tr("Empty so far. Add the pieces you like: any music of the game will do.")
	_note.visible = not _note.text.is_empty()
	_listen.disabled = choice.source == shown or (shown != MusicChoice.SCORE and tracks.is_empty())
	_listen.text = "Playing now" if choice.source == shown else "Listen"
	_add.visible = editable
	_add.disabled = tracks.size() >= MusicChoice.MAX_TRACKS
	_reset.visible = shown == MusicChoice.BATTLE and not choice.battle.is_empty()
	_delete.visible = own
	_cues.visible = shown != MusicChoice.SCORE
	_cues.set_pressed_no_signal(choice.cues)
	var menu := _add.get_popup()
	menu.clear()
	for i in jukebox.library.order.size():
		menu.add_item(tr(jukebox.library.name_of(jukebox.library.order[i])), i)
	_clear(_rows)
	if shown == MusicChoice.SCORE:
		_show_score()
	for i in tracks.size():
		_rows.add_child(_track_row(tracks, i, editable))


## The game's own plan: which piece belongs to which moment.
func _show_score() -> void:
	var names: Dictionary[StringName, String] = {
		&"menu": "Menu and world map",
		&"calm": "Before the battle",
		&"siege": "The siege",
		&"alarm": "Danger at the gate",
		&"evacuation": "Evacuation",
		&"retreat": "Retreat",
		&"planning": "Route planning",
		&"personal": "Personal conversation",
		&"decision": "Council decision",
		&"victory": "Victory",
		&"defeat": "Defeat",
	}
	for scene in MusicLibrary.SCENES:
		var pieces := jukebox.library.scene(scene)
		if scene == &"siege":
			pieces = jukebox.choice.tracks_of(MusicChoice.BATTLE, jukebox.library)
		var titles := PackedStringArray()
		for id in pieces:
			titles.append(tr(jukebox.library.name_of(id)))
		var row := HBoxContainer.new()
		var when := _cell(tr(names[scene]), MUTED)
		when.custom_minimum_size.x = 210
		row.add_child(when)
		var what := _cell(" · ".join(titles), UiTheme.INK)
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(what)
		_rows.add_child(row)


func _track_row(tracks: PackedStringArray, index: int, editable: bool) -> HBoxContainer:
	var library := jukebox.library
	var id := tracks[index]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var play := MusicButton.new(MusicButton.Sign.PLAY, "Play this piece")
	play.pressed.connect(_on_play.bind(index))
	row.add_child(play)
	var number := _cell(str(index + 1), MUTED)
	number.custom_minimum_size.x = 26
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(number)
	var playing := jukebox.queue.index == index and jukebox.choice.source == shown
	playing = playing and not jukebox.scored()
	var name_label := _cell(tr(library.name_of(id)), GOLD if playing else UiTheme.INK)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(name_label)
	row.add_child(_cell(clock(library.tracks[id].length()), MUTED))
	if not editable:
		row.add_child(_add_to(id))
		return row
	var up := MusicButton.new(MusicButton.Sign.UP, "Earlier")
	up.disabled = index == 0
	up.pressed.connect(_move.bind(index, -1))
	row.add_child(up)
	var down := MusicButton.new(MusicButton.Sign.DOWN, "Later")
	down.disabled = index == tracks.size() - 1
	down.pressed.connect(_move.bind(index, 1))
	row.add_child(down)
	var remove := MusicButton.new(MusicButton.Sign.REMOVE, "Remove from the list")
	remove.disabled = shown == MusicChoice.BATTLE and tracks.size() == 1
	remove.pressed.connect(_remove.bind(index))
	row.add_child(remove)
	return row


## "Add to...": the siege's sequence and every playlist.
func _add_to(id: String) -> MenuButton:
	var button := MenuButton.new()
	button.text = "Add to..."
	button.flat = false
	button.custom_minimum_size = Vector2(120.0, 34.0)
	button.about_to_popup.connect(_fill_targets.bind(button.get_popup()))
	button.get_popup().id_pressed.connect(
		func(slot: int) -> void:
			_append(_targets[slot], id)
			refresh.call_deferred()
	)
	return button


func _fill_targets(menu: PopupMenu) -> void:
	_targets = PackedStringArray([MusicChoice.BATTLE])
	for i in jukebox.choice.playlists.size():
		_targets.append(MusicChoice.list_source(i))
	menu.clear()
	for i in _targets.size():
		menu.add_item(source_name(_targets[i]), i)


func _cell(text: String, color: Color) -> Label:
	var label := Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


# --- Changes ---------------------------------------------------------------------------------


func _on_listen() -> void:
	jukebox.choose(shown)
	_save()


func _on_play(index: int) -> void:
	jukebox.play(shown, index)
	_save()


func _on_add(slot: int) -> void:
	_append(shown, jukebox.library.order[slot])
	refresh()


func _append(source: String, id: String) -> void:
	var tracks := jukebox.choice.tracks_of(source, jukebox.library).duplicate()
	tracks.append(id)
	jukebox.choice.set_tracks(source, tracks)
	_save()


func _move(index: int, step: int) -> void:
	var tracks := jukebox.choice.tracks_of(shown, jukebox.library).duplicate()
	var moved := tracks[index]
	tracks[index] = tracks[index + step]
	tracks[index + step] = moved
	_change(tracks)


func _remove(index: int) -> void:
	var tracks := jukebox.choice.tracks_of(shown, jukebox.library).duplicate()
	tracks.remove_at(index)
	_change(tracks)


func _change(tracks: PackedStringArray) -> void:
	jukebox.choice.set_tracks(shown, tracks)
	_save()
	refresh()


func _on_delete() -> void:
	jukebox.choice.remove_playlist(jukebox.choice.list_index(shown))
	shown = MusicChoice.SCORE
	_save()
	refresh()


func _on_named() -> void:
	_rename()
	_save()
	if visible:
		refresh.call_deferred()


## Keeps the name typed for the playlist that is shown.
func _rename() -> void:
	var index := jukebox.choice.list_index(shown)
	if index >= 0 and _name.visible:
		jukebox.choice.rename(index, _name.text)


func _set_cues(on: bool) -> void:
	jukebox.choice.cues = on
	_save()


func _save() -> void:
	if options != null:
		options.save_local()


## The rows are rebuilt from their own buttons' signals: freed when the signal is over.
static func _clear(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
