class_name FieldGuide
extends PanelContainer
## The field guide (F1 or the Guide button): every troop with its numbers and counters, and
## short pages on how the game works. Read-only; it never sends orders.

const SIZE := Vector2(1060, 620)
const UNIT_SIZE := Vector2(132, 40)
## The guide's own "class" next to the troop classes: the enemy's troops.
const ENEMIES: StringName = &"enemies"

var _db: GameDB
var _tabs := TabContainer.new()
var _classes := UiTiles.flow()
var _units := UiTiles.flow()
var _card := StatCard.new()
var _matchups := Label.new()
var _topics := VBoxContainer.new()
var _page := RichTextLabel.new()
var _class: StringName = &"infantry"
var _topic_buttons: Array[Button] = []


func _init() -> void:
	custom_minimum_size = SIZE
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(UiTheme.PANEL_FILL, 0.96)
	style.border_color = Color("a48d60")
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	var head := HBoxContainer.new()
	body.add_child(head)
	var title := Label.new()
	title.text = "Field guide"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := UiTiles.tile("Close", "", &"neutral", Vector2(90, 34))
	close.pressed.connect(hide)
	head.add_child(close)
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_tabs)
	_tabs.add_child(_troops_tab())
	_tabs.add_child(_rules_tab())
	_tabs.set_tab_title(0, "Troops")
	_tabs.set_tab_title(1, "Manual")


func bind(db: GameDB) -> void:
	_db = db
	_card.rules_db = db
	show_class(_class)


func toggle() -> void:
	visible = not visible
	if visible and _db != null and _units.get_child_count() == 0:
		show_class(_class)


func _troops_tab() -> HBoxContainer:
	var tab := HBoxContainer.new()
	tab.name = "Troops"
	tab.add_theme_constant_override("separation", 12)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", UiTiles.GAP)
	tab.add_child(column)
	column.add_child(_classes)
	var group := ButtonGroup.new()
	for kind: StringName in UiTiles.TROOP_CLASSES + [ENEMIES]:
		var title := "Enemies" if kind == ENEMIES else UiTiles.CLASS_TITLES[kind]
		var kind_tile := UiTiles.tile(title, "", &"danger" if kind == ENEMIES else kind, UNIT_SIZE)
		kind_tile.toggle_mode = true
		kind_tile.button_group = group
		kind_tile.set_meta("kind", kind)
		kind_tile.pressed.connect(show_class.bind(kind))
		_classes.add_child(kind_tile)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_units.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_units)
	column.add_child(scroll)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 8)
	tab.add_child(side)
	_card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	side.add_child(_card)
	_matchups.custom_minimum_size.x = StatCard.WIDTH
	_matchups.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_matchups.add_theme_font_size_override("font_size", 14)
	_matchups.add_theme_color_override("font_color", Color("c9d3da"))
	side.add_child(_matchups)
	return tab


func _rules_tab() -> HBoxContainer:
	var tab := HBoxContainer.new()
	tab.name = "Rules"
	tab.add_theme_constant_override("separation", 12)
	_topics.add_theme_constant_override("separation", 6)
	var list := ScrollContainer.new()  # the manual has more topics than fit the window
	list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.add_child(_topics)
	tab.add_child(list)
	for index in GuideText.TOPICS.size():
		var topic := UiTiles.tile(str(GuideText.TOPICS[index][0]), "", &"squads", Vector2(210, 36))
		topic.toggle_mode = true
		topic.pressed.connect(show_topic.bind(index))
		_topics.add_child(topic)
		_topic_buttons.append(topic)
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.add_theme_font_size_override("normal_font_size", 17)
	tab.add_child(_page)
	show_topic(0)
	return tab


## Lists the troops of class [param kind] (or the enemy's own troops), cheapest first.
func show_class(kind: StringName) -> void:
	_class = kind
	for kind_tile in _classes.get_children():
		(kind_tile as Button).set_pressed_no_signal(
			StringName(str(kind_tile.get_meta("kind"))) == kind
		)
	for child in _units.get_children():
		_units.remove_child(child)
		child.free()
	if _db == null:
		return
	var listed := troops(_db, kind)
	for def in listed:
		var tile := UiTiles.tile(UiText.unit(def.id), "", _tint(def), UNIT_SIZE)
		UiTiles.set_icon(tile, UiIcons.unit(def))
		tile.mouse_entered.connect(show_unit.bind(def))
		tile.pressed.connect(show_unit.bind(def))
		_units.add_child(tile)
	if not listed.is_empty():
		show_unit(listed[0])


## The units the guide lists under [param kind]: hireable ones by class, or ENEMIES.
static func troops(db: GameDB, kind: StringName) -> Array[UnitDef]:
	var listed: Array[UnitDef] = []
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if def.has_tag(&"civilian") or def.hidden:  # hidden orders stay out of the guide
			continue
		var enemy := not def.is_hireable()
		if (kind == ENEMIES and enemy) or (not enemy and UiTiles.troop_class(def) == kind):
			listed.append(def)
	listed.sort_custom(
		func(a: UnitDef, b: UnitDef) -> bool:
			return a.cost_gold < b.cost_gold or (a.cost_gold == b.cost_gold and a.id < b.id)
	)
	return listed


func show_unit(def: UnitDef) -> void:
	_card.show_unit(def, def.cost_gold if def.is_hireable() else 0)
	var strong := _names(UnitCounters.prey(_db, def))
	var weak := _names(UnitCounters.threats(_db, def))
	_matchups.text = (
		"%s\n%s"
		% [
			tr("Beats: %s") % (strong if not strong.is_empty() else tr("no one in particular")),
			tr("Fears: %s") % (weak if not weak.is_empty() else tr("no one in particular")),
		]
	)


func show_topic(index: int) -> void:
	for i in _topic_buttons.size():
		_topic_buttons[i].set_pressed_no_signal(i == index)
	_page.text = tr(str(GuideText.TOPICS[index][1]))


func _names(ids: Array[StringName]) -> String:
	var names: PackedStringArray = []
	for id in ids:
		names.append(UiText.unit(id))
	return ", ".join(names)


static func _tint(def: UnitDef) -> StringName:
	return &"danger" if not def.is_hireable() else UiTiles.troop_class(def)
