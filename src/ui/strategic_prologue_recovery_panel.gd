extends PanelContainer
## Specific strategic-prologue recovery. The prompt cannot touch a save file.

signal confirmed
signal cancelled

const Layout = preload("res://src/ui/strategic_retinue_layout.gd")
const LOOK = preload("res://src/ui/strategic_map_look.gd")
const REASONS: Dictionary[String, String] = {
	"stale": "This battle checkpoint is older than the last recorded tactical save.",
	"scope": "This battle checkpoint does not match the current expedition preparations.",
	"unreadable": "This battle checkpoint cannot be verified on this build.",
	"changed": "The battle checkpoint changed while checking it.",
}

var _layout := Layout.new()
var _title := Label.new()
var _detail := Label.new()
var _profile := Label.new()
var _notice := Label.new()
var _actions := BoxContainer.new()
var _confirm := Button.new()
var _back := Button.new()


func _init() -> void:
	hide()
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(_layout)
	_layout.frame_limit = Vector2(760.0, 470.0)
	_layout.use_window_safe_area = true
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_layout.frame.add_child(body)
	LOOK.setup_label(_title, body, 26, LOOK.GOLD)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 64
	body.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 8)
	scroll.add_child(stack)
	LOOK.setup_label(_profile, stack, 20, LOOK.GOLD)
	LOOK.setup_label(_detail, stack, 19, LOOK.INK)
	LOOK.setup_label(_notice, stack, 18, Color("eb9b82"))
	_notice.hide()
	_actions.vertical = true
	_actions.add_theme_constant_override("separation", 6)
	body.add_child(_actions)
	LOOK.setup_button(_confirm, _actions, tr("Keep battle record and open preparations"), false)
	LOOK.setup_button(_back, _actions, tr("Back to chapter"), true)
	for button: Button in [_confirm, _back]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm.pressed.connect(_request)
	_back.pressed.connect(dismiss)
	_layout.fitted.connect(_fit)


func _ready() -> void:
	set_anchors_and_offsets_preset.call_deferred(PRESET_FULL_RECT)


func offer(plan: Dictionary, mission_title: String) -> void:
	_confirm.text = tr("Keep battle record and open preparations")
	_back.text = tr("Back to chapter")
	_title.text = tr("Tactical checkpoint needs recovery")
	_profile.text = (
		tr("Your current signed expedition profile is intact.")
		if DataConvert.to_bool(plan.get("profile_ok", false))
		else tr("The current expedition profile could not be rechecked. It was not changed.")
	)
	var reason := tr(str(REASONS.get(str(plan.get("reason", "")), REASONS["unreadable"])))
	var restart := DataConvert.to_bool(plan.get("can_restart", false))
	if restart:
		var phase := (
			tr("Morning")
			if DataConvert.to_int(plan.get("phase", -1)) == CampaignState.Phase.MORNING
			else tr("Night")
		)
		_detail.text = (
			reason
			+ "\n"
			+ mission_title
			+ " · "
			+ tr("Day %d") % DataConvert.to_int(plan.get("day", 0))
			+ " · "
			+ phase
			+ "\n"
			+ tr("Open the signed preparations instead. Tactical progress will not be restored.")
			+ " "
			+ tr("The previous battle record will be kept separately.")
		)
	else:
		_detail.text = (
			reason
			+ "\n"
			+ tr(
				"A safe restart could not be prepared. Return to the chapter; nothing was overwritten."
			)
		)
	_confirm.visible = restart
	_confirm.disabled = not restart
	_notice.hide()
	_layout.use_art()
	show()
	if is_inside_tree():
		_back.grab_focus()


func _fit(extent: Vector2) -> void:
	var pixels := LOOK.window_transform(self).get_scale().abs()
	var gain := clampf(1.0 / maxf(0.2, minf(pixels.x, pixels.y)), 1.0, Layout.MAX_ENLARGEMENT)
	var projection := minf(1.0, pixels.y * gain)
	_actions.vertical = extent.x * projection < 600.0
	LOOK.resize_controls(self, projection, 44)


func refused(message: String) -> void:
	_notice.text = tr(message)
	_notice.show()
	_confirm.disabled = true
	if is_inside_tree():
		_back.grab_focus()


func _request() -> void:
	if not visible or not _confirm.visible or _confirm.disabled:
		return
	_confirm.disabled = true
	confirmed.emit()


func dismiss() -> void:
	if visible:
		hide()
		cancelled.emit()
