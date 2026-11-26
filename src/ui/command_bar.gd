class_name CommandBar
extends PanelContainer
## The bottom command bar. A row of tabs (squad orders, walls, towers, traps, enemy engines,
## army, keep) and below it the page of the chosen tab, so each kind of action has its own
## place instead of one crowded siege panel. Pages scroll when they hold many choices.

signal page_changed(id: StringName)

const ORDERS: StringName = &"orders"

var current: StringName = &""
var _tabs := HBoxContainer.new()
var _stack := VBoxContainer.new()
var _pages: Dictionary[StringName, Control] = {}
var _tab_buttons: Dictionary[StringName, Button] = {}
var _group := ButtonGroup.new()


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172028")
	style.border_color = Color("33424f")
	style.border_width_top = 2
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 8.0
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	_tabs.add_theme_constant_override("separation", 4)
	body.add_child(_tabs)
	_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_stack)


## Adds a tab titled [param title] that shows [param page].
func add_page(id: StringName, title: String, hint: String, page: Control) -> void:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(page)
	scroll.visible = false
	_stack.add_child(scroll)
	_pages[id] = scroll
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
	tab.button_group = _group
	tab.focus_mode = Control.FOCUS_NONE
	tab.add_theme_font_size_override("font_size", 18)
	tab.pressed.connect(show_page.bind(id))
	_tabs.add_child(tab)
	_tab_buttons[id] = tab
	if current.is_empty():
		show_page(id)


func show_page(id: StringName) -> void:
	if not _pages.has(id) or not _tab_buttons[id].visible:
		return
	for key: StringName in _pages:
		_pages[key].visible = key == id
		_tab_buttons[key].set_pressed_no_signal(key == id)
	if current != id:
		current = id
		page_changed.emit(id)


## Shows or hides a tab; a hidden current tab falls back to the squad orders.
func set_available(id: StringName, available: bool) -> void:
	if not _tab_buttons.has(id) or _tab_buttons[id].visible == available:
		return
	_tab_buttons[id].visible = available
	if not available and current == id:
		show_page(ORDERS)


func has_tab(id: StringName) -> bool:
	return _tab_buttons.has(id) and _tab_buttons[id].visible


func page_ids() -> Array[StringName]:
	return _pages.keys()


## Opens the next ([param step] 1) or previous (-1) visible tab.
func cycle(step: int) -> void:
	var ids: Array[StringName] = []
	for id: StringName in _tab_buttons:
		if _tab_buttons[id].visible:
			ids.append(id)
	if ids.is_empty():
		return
	var at := maxi(0, ids.find(current))
	show_page(ids[posmod(at + step, ids.size())])


## Screen point of the tab [param id] (for the tutorial's arrow).
func tab_center(id: StringName) -> Vector2:
	return _tab_buttons[id].get_global_rect().get_center() if _tab_buttons.has(id) else -Vector2.ONE
