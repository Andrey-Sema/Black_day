class_name CaptainRosterWindow
extends Window
## The campaign details shortcut opens the same officer management as the School of War.

var _panel := CaptainRosterPanel.new()
var _state: CampaignState
var _db: GameDB


static func install(host: Control, actions: Control, deliver: Callable) -> CaptainRosterWindow:
	var window := CaptainRosterWindow.new()
	host.add_child(window)
	window._panel.requested.connect(deliver)
	var button := Button.new()
	button.text = window.tr("Officers")
	button.pressed.connect(window._open)
	actions.add_child(button)
	return window


func _ready() -> void:
	title = tr("Officer roster")
	transient = true
	close_requested.connect(hide)
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_stylebox_override("panel", UiTheme.panel_style(10.0, 0.98))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_panel)
	frame.add_child(scroll)
	add_child(frame)
	hide()


func observe(state: CampaignState, db: GameDB) -> void:
	_state = state
	_db = db
	if visible:
		_panel.refresh(state, db)


func _open() -> void:
	if _state == null or _db == null:
		return
	var available := (
		Vector2i(get_parent().get_viewport().get_visible_rect().size) - Vector2i(24, 24)
	)
	_panel.refresh(_state, _db)
	popup_centered(Vector2i(clampi(available.x, 1, 520), clampi(available.y, 1, 425)))
