class_name UiTiles
extends RefCounted
## Big colour-coded buttons ("tiles") for the command bar pages. The colour says what a
## button does (build, repair, upgrade, hire a kind of soldier, buy supplies...), so the
## player finds an action by its colour before reading a word.

## Accent colour per function or troop class.
const COLORS: Dictionary[StringName, Color] = {
	&"infantry": Color("c0584a"),
	&"ranged": Color("5f9e4c"),
	&"cavalry": Color("c99a3a"),
	&"mages": Color("8a62c4"),
	&"heroes": Color("d4783a"),
	&"support": Color("3e9e9a"),
	&"mercenaries": Color("b5893f"),
	&"squads": Color("5a7f9e"),
	&"build": Color("4f9e5a"),
	&"repair": Color("d08a34"),
	&"upgrade": Color("4a7fc4"),
	&"buildings": Color("9a64b0"),
	&"supplies": Color("3e9e9a"),
	&"gate": Color("7d8a96"),
	&"traps": Color("a8603c"),
	&"danger": Color("b8473f"),
	&"neutral": Color("6c7a86"),
}
const TILE_SIZE := Vector2(128, 54)
## Width of the picture on a tile with an icon (set_icon); the tile grows by this much.
const ICON_WIDTH: int = 38
const SMALL_SIZE := Vector2(110, 46)
const GAP: int = 8
## Roster rows from which the squad picker lists them by kind, under a heading per kind
## (a big garrison: 40 squads and more in one long list).
const ROSTER_KEY: StringName = &"roster_key"
const ROSTER_GROUP_FROM: int = 24
const MIN_FONT: int = 12
const BACKGROUND := Color("1c252d")
## Troop classes of a hireable unit, in the order the army page shows them.
const TROOP_CLASSES: Array[StringName] = [
	&"infantry", &"ranged", &"cavalry", &"mages", &"support", &"mercenaries"
]
const CLASS_TITLES: Dictionary[StringName, String] = {
	&"infantry": "Infantry",
	&"ranged": "Ranged",
	&"cavalry": "Cavalry",
	&"mages": "Mages",
	&"heroes": "Heroes",
	&"support": "Support",
	&"mercenaries": "Mercenaries",
}


static func color(kind: StringName) -> Color:
	return COLORS.get(kind, COLORS[&"neutral"])


## A big button titled [param title] with an optional second line [param detail].
static func tile(
	title: String, detail: String, kind: StringName, size: Vector2 = TILE_SIZE
) -> Button:
	var button := Button.new()
	button.text = title
	if not detail.is_empty():  # a joined text has no translation of its own: join translations
		button.text = "%s\n%s" % [_translate(title), _translate(detail)]
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = size
	if detail.is_empty():
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # long names take two lines
	else:
		button.clip_text = true
	paint(button, kind)
	fit(button)
	return button


## Allow an unavailable tile to explain itself on touch as well as on pointer hover.
static func inspect_tile(button: Button, describe: Callable) -> void:
	button.mouse_entered.connect(describe)
	button.gui_input.connect(_inspect_disabled.bind(button, describe))


static func _inspect_disabled(event: InputEvent, button: Button, describe: Callable) -> void:
	if not button.disabled:
		return
	var click := event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT and click.pressed:
		describe.call()
		return
	var touch := event as InputEventScreenTouch
	if touch != null and touch.pressed:
		describe.call()


## Puts [param picture] (UiIcons) at the left of tile [param button]; the tile grows to keep
## room for its words. No picture: the tile stays as it is.
static func set_icon(button: Button, picture: Texture2D) -> void:
	if picture == null:
		return
	if button.icon == null:
		button.custom_minimum_size.x += ICON_WIDTH + 4.0
	button.icon = picture
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_constant_override("icon_max_width", ICON_WIDTH)
	fit(button)


## Shrinks the font of [param button] until its words (or, without wrapping, its lines) fit
## the tile's width in the current language.
static func fit(button: Button) -> void:
	var font := button.get_theme_font(&"font")
	var room := button.custom_minimum_size.x - 18.0
	if button.icon != null:
		room -= ICON_WIDTH + 4.0
	var pieces: PackedStringArray = []
	for line in button.text.split("\n"):
		line = _translate(line)
		if button.autowrap_mode == TextServer.AUTOWRAP_OFF:
			pieces.append(line)
		else:
			pieces.append_array(line.split(" "))
	var size := button.get_theme_font_size(&"font_size")
	while size > MIN_FONT and _widest(font, pieces, size) > room:
		size -= 1
	button.add_theme_font_size_override("font_size", size)


static func _translate(text: String) -> String:
	return String(TranslationServer.translate(text))


static func _widest(font: Font, pieces: PackedStringArray, size: int) -> float:
	var widest := 0.0
	for piece in pieces:
		widest = maxf(widest, font.get_string_size(piece, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	return widest


## Gives [param button] the colours of [param kind]: a tinted face with a coloured edge.
static func paint(button: Button, kind: StringName, size: Vector2 = Vector2.ZERO) -> void:
	var accent := color(kind)
	if size != Vector2.ZERO:
		button.custom_minimum_size = size
	button.add_theme_stylebox_override("normal", _face(BACKGROUND.lerp(accent, 0.28), accent))
	button.add_theme_stylebox_override("hover", _face(BACKGROUND.lerp(accent, 0.48), accent))
	button.add_theme_stylebox_override(
		"pressed", _face(accent.darkened(0.15), accent.lightened(0.3))
	)
	button.add_theme_stylebox_override("hover_pressed", _face(accent, accent.lightened(0.4)))
	button.add_theme_stylebox_override(
		"disabled", _face(Color("20262b"), Color("3a434b").lerp(accent, 0.35))
	)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", Color("eef2f4"))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_color_override("font_disabled_color", Color("7b858d"))
	var small := button.custom_minimum_size.y < TILE_SIZE.y
	button.add_theme_font_size_override("font_size", 15 if small else 16)


## A flow of tiles with even gaps.
static func flow() -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", GAP)
	row.add_theme_constant_override("v_separation", GAP)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return row


## A small coloured caption that names a group of tiles.
static func caption(text: String, kind: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color(kind).lightened(0.35))
	label.add_theme_font_size_override("font_size", 15)
	return label


static func _face(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.border_width_left = 5
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.set_corner_radius_all(5)
	style.content_margin_left = 8.0
	style.content_margin_right = 4.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


static func troop_class(def: UnitDef) -> StringName:
	if def.has_tag(&"mercenary"):
		return &"mercenaries"
	if def.has_tag(&"cavalry"):
		return &"cavalry"
	if def.has_tag(&"mage"):
		return &"mages"
	if def.has_tag(&"hero"):
		return &"heroes"
	if def.is_ranged():
		return &"ranged"
	for tag: StringName in [&"specialist", &"healer", &"banner", &"drum", &"saboteur"]:
		if def.has_tag(tag):
			return &"support"
	return &"infantry"


## Adds [param label] to [param picker], carrying [param value].
static func picker_item(picker: OptionButton, label: String, value: String) -> void:
	picker.add_item(label)
	picker.set_item_metadata(picker.item_count - 1, value)


## Fills the squad picker with [param roster], keeping the chosen squad. A big roster is
## sorted by kind (the roster's order within a kind) under a heading with the kind's squads
## and fit soldiers.
static func fill_roster(picker: OptionButton, db: GameDB, roster: Array[Dictionary]) -> void:
	# A fortification order binds the same roster again.
	var filled := hash([db.get_instance_id(), TranslationServer.get_locale(), roster])
	if picker.item_count > 0 and picker.get_meta(ROSTER_KEY, 0) == filled:
		return
	picker.set_meta(ROSTER_KEY, filled)
	var chosen := picker_value(picker)
	picker.clear()
	var rows := roster
	var grouped := roster.size() >= ROSTER_GROUP_FROM
	if grouped:
		rows = _by_kind(roster)
	var heading := ""
	for row: Dictionary in rows:
		var kind := str(row["kind"])
		if grouped and kind != heading:
			heading = kind
			picker.add_separator(_kind_heading(rows, kind))
		picker_item(picker, UiText.roster_row(db, row), str(DataConvert.to_int(row["id"])))
	picker_select(picker, chosen)
	if picker.selected < 0 or picker.is_item_separator(picker.selected):
		for index in picker.item_count:
			if not picker.is_item_separator(index):
				picker.select(index)
				break


static func _by_kind(roster: Array[Dictionary]) -> Array[Dictionary]:
	var kinds: PackedStringArray = []
	for row: Dictionary in roster:
		if str(row["kind"]) not in kinds:
			kinds.append(str(row["kind"]))
	var rows: Array[Dictionary] = []
	for kind in kinds:
		for row: Dictionary in roster:
			if str(row["kind"]) == kind:
				rows.append(row)
	return rows


static func _kind_heading(rows: Array[Dictionary], kind: String) -> String:
	var squads := 0
	var soldiers := 0
	for row: Dictionary in rows:
		if str(row["kind"]) == kind:
			squads += 1
			soldiers += DataConvert.to_int(row["fit"])
	return UiText.t("%s ×%d · %d fit") % [UiText.unit(StringName(kind)), squads, soldiers]


## The value of the item chosen in [param picker] ("" for none).
static func picker_value(picker: OptionButton) -> String:
	return str(picker.get_selected_metadata()) if picker.selected >= 0 else ""


## The value carried by item [param index] of [param picker].
static func picker_value_at(picker: OptionButton, index: int) -> String:
	return str(picker.get_item_metadata(index))


## Chooses the item of [param picker] carrying [param value].
static func picker_select(picker: OptionButton, value: String) -> void:
	for index in picker.item_count:
		if str(picker.get_item_metadata(index)) == value:
			picker.select(index)
			return


## A grey caption label in [param parent].
static func add_caption(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color("9fb0bd"))
	parent.add_child(label)


## Frees every child of [param parent].
static func clear(parent: Control) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


## A new row in [param parent].
static func add_row(parent: Control) -> HBoxContainer:
	var line := HBoxContainer.new()
	parent.add_child(line)
	return line
