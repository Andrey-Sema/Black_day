class_name StatsPanel
extends PanelContainer
## Battle statistics at the side of the screen, folded to one line on request.

var stats := BattleStats.new()
var _toggle := Button.new()
var _body := Label.new()
var _last_stats: BattleStats
var _last_revision: int = -1
var _last_locale: String


func _ready() -> void:
	var style := UiTheme.panel_style(8.0, 0.9)
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	add_child(box)
	_toggle.text = "Battle statistics"
	_toggle.toggle_mode = true
	_toggle.button_pressed = true
	_toggle.flat = true
	_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.tooltip_text = "Show or hide the battle statistics."
	_toggle.toggled.connect(set_expanded)
	box.add_child(_toggle)
	_body.add_theme_font_size_override("font_size", 16)
	box.add_child(_body)


func set_expanded(expanded: bool) -> void:
	_toggle.set_pressed_no_signal(expanded)
	_body.visible = expanded
	if expanded:
		refresh()


func refresh() -> void:
	if not _body.is_visible_in_tree():
		return
	var locale := TranslationServer.get_locale()
	if _last_stats == stats and _last_revision == stats.display_revision and _last_locale == locale:
		return
	_last_stats = stats
	_last_revision = stats.display_revision
	_last_locale = locale
	_body.text = stats.describe()
