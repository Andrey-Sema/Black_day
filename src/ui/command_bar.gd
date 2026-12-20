class_name CommandBar
extends PanelContainer
## The bottom command bar. A few big sections with a picture and a name (squad orders, the
## army, building) and, inside a section with several pages, a row of smaller tabs (walls and
## gate, towers, traps, keep). Below them the page of the chosen tab. Pages scroll when they
## hold many choices. Players found the old row of seven words hard to read.

signal page_changed(id: StringName)
signal expansion_changed

const ORDERS: StringName = &"orders"
const SECTION_SIZE := Vector2(150, 50)
const PAGE_SIZE := Vector2(0, 36)

var current: StringName = &""
var _sections := HBoxContainer.new()
var _subtabs := HBoxContainer.new()
var _stack := VBoxContainer.new()
var _pages: Dictionary[StringName, Control] = {}
var _tab_buttons: Dictionary[StringName, Button] = {}
## Page -> its section, section -> its button and pages in order of adding.
var _section_of: Dictionary[StringName, StringName] = {}
var _section_buttons: Dictionary[StringName, Button] = {}
var _section_pages: Dictionary[StringName, Array] = {}
## The page each section opened last, so a section reopens where the player left it.
var _last_page: Dictionary[StringName, StringName] = {}
var _group := ButtonGroup.new()
var _compact: bool = false
var _expanded: bool = true
var _fold := Button.new()
var _page_group := ButtonGroup.new()


func _ready() -> void:
	var style := UiTheme.panel_style(0.0, 0.95)
	style.border_width_bottom = 0
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 8.0
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	body.add_child(head)
	_sections.add_theme_constant_override("separation", 6)
	head.add_child(_sections)
	_subtabs.add_theme_constant_override("separation", 4)
	_subtabs.alignment = BoxContainer.ALIGNMENT_BEGIN
	head.add_child(_subtabs)
	_fold.text = "Close battle tabs"
	_fold.focus_mode = Control.FOCUS_NONE
	_fold.pressed.connect(set_expanded.bind(false))
	head.add_child(_fold)
	_fold.hide()
	_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_stack)


## Adds a section [param id] of pages: a big tab with [param icon] and [param title].
func add_section(id: StringName, title: String, hint: String, icon: Texture2D = null) -> void:
	if _section_buttons.has(id):
		return
	var big := _tab(title, hint, icon, SECTION_SIZE, 18)
	big.button_group = _group
	big.pressed.connect(_press_section.bind(id))
	_sections.add_child(big)
	_section_buttons[id] = big
	_section_pages[id] = []


## Adds a page [param id] titled [param title] that shows [param page], in section
## [param section] (add_section first), or in a section of its own with [param icon] when
## [param section] is empty. A page of a shared section gets a small tab with [param icon].
func add_page(
	id: StringName,
	title: String,
	hint: String,
	page: Control,
	section: StringName = &"",
	icon: Texture2D = null
) -> void:
	var group_id := id if section.is_empty() else section
	if not _section_buttons.has(group_id):
		add_section(group_id, title, hint, icon)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(page)
	scroll.visible = false
	_stack.add_child(scroll)
	_pages[id] = scroll
	_section_of[id] = group_id
	_section_pages[group_id].append(id)
	var tab := _tab(title, hint, icon, PAGE_SIZE, 16)
	tab.button_group = _page_group
	tab.pressed.connect(show_page.bind(id))
	tab.visible = false
	_subtabs.add_child(tab)
	_tab_buttons[id] = tab
	if current.is_empty():
		show_page(id)


func _tab(title: String, hint: String, icon: Texture2D, size: Vector2, font: int) -> Button:
	var tab := Button.new()
	tab.text = title
	tab.tooltip_text = (
		tr(hint)
		+ "\n"
		+ (
			tr("%s / %s: previous / next tab")
			% [InputConfig.shortcut(&"tab_previous"), InputConfig.shortcut(&"tab_next")]
		)
	)
	tab.toggle_mode = true
	tab.focus_mode = Control.FOCUS_NONE
	tab.custom_minimum_size = size
	tab.add_theme_font_size_override("font_size", font)
	if icon != null:
		# Wide pictures (a gate, a trap, a building) may be wider than tall.
		var room := int(size.y * 1.4)
		tab.icon = icon
		tab.expand_icon = true
		tab.add_theme_constant_override("icon_max_width", room)
		# An expanded icon adds no width of its own: make room for it beside the words.
		var words := tab.get_theme_font(&"font").get_string_size(
			tr(title), HORIZONTAL_ALIGNMENT_LEFT, -1, font
		)
		tab.custom_minimum_size.x = maxf(size.x, words.x + room + 24.0)
	return tab


func show_section(section: StringName) -> void:
	if _section_pages.has(section):
		_open_section(section)


func set_compact(compact: bool) -> void:
	if _compact == compact:
		return
	_compact = compact
	set_expanded(not compact)


func is_expanded() -> bool:
	return _expanded


func set_expanded(expanded: bool) -> void:
	if _expanded == expanded:
		return
	_expanded = expanded
	_stack.visible = expanded
	_subtabs.visible = expanded
	_fold.visible = _compact and expanded
	_select_section_of(current)
	expansion_changed.emit()


func _press_section(section: StringName) -> void:
	if _compact and _expanded and section_of(current) == section:
		set_expanded(false)
	else:
		_open_section(section)


func _open_section(section: StringName) -> void:
	var last: StringName = _last_page.get(section, &"")
	if not last.is_empty() and _available(last):
		show_page(last)
		return
	for id: StringName in _section_pages[section]:
		if _available(id):
			show_page(id)
			return


func show_page(id: StringName) -> void:
	if not _pages.has(id) or not _available(id):
		_select_section_of(current)
		return
	set_expanded(true)
	var section := _section_of[id]
	for key: StringName in _pages:
		_pages[key].visible = key == id
		_tab_buttons[key].set_pressed_no_signal(key == id)
	_last_page[section] = id
	_select_section_of(id)
	if current != id:
		current = id
		page_changed.emit(id)


## Lights the section of page [param id] and shows the small tabs of that section (only when
## it holds more than one available page).
func _select_section_of(id: StringName) -> void:
	if not _section_of.has(id):
		return
	var section := _section_of[id]
	for key: StringName in _section_buttons:
		_section_buttons[key].set_pressed_no_signal(key == section and _expanded)
	var shown := _section_pages[section].filter(_available)
	for key: StringName in _tab_buttons:
		_tab_buttons[key].visible = shown.size() > 1 and key in shown


## Shows or hides a page; a hidden current page falls back to the squad orders. A section
## whose pages are all hidden is hidden too.
func set_available(id: StringName, available: bool) -> void:
	if not _pages.has(id) or _available(id) == available:
		return
	if available:
		_pages[id].remove_meta("hidden")
	else:
		_pages[id].set_meta("hidden", true)
	var section := _section_of[id]
	_section_buttons[section].visible = _section_pages[section].any(_available)
	if not available and current == id:
		var was_open := _expanded
		show_page(ORDERS)
		set_expanded(was_open)
	else:
		_select_section_of(current)


func _available(id: StringName) -> bool:
	return _pages.has(id) and not _pages[id].has_meta("hidden")


func has_tab(id: StringName) -> bool:
	return _available(id)


func page_ids() -> Array[StringName]:
	return _pages.keys()


## The section page [param id] belongs to.
func section_of(id: StringName) -> StringName:
	return _section_of.get(id, &"")


## Opens the next ([param step] 1) or previous (-1) available page.
func cycle(step: int) -> void:
	var ids: Array[StringName] = []
	for id: StringName in _pages:
		if _available(id):
			ids.append(id)
	if ids.is_empty():
		return
	var at := maxi(0, ids.find(current))
	show_page(ids[posmod(at + step, ids.size())])


## Screen point of the tab of page [param id] (its section's when it has no small tab shown),
## for the tutorial's arrow.
func tab_center(id: StringName) -> Vector2:
	if not _pages.has(id):
		return -Vector2.ONE
	var tab := _tab_buttons[id]
	if not tab.is_visible_in_tree():
		tab = _section_buttons[_section_of[id]]
	return tab.get_global_rect().get_center()
