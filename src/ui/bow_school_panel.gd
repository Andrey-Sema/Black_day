class_name BowSchoolPanel
extends VBoxContainer
## Clickable school details. The action goes through CampaignFlow with the exact expected
## stage, so a second click queued before refresh cannot buy a different stage.

signal research(stage: int)

const EFFECTS: Array[String] = [
	"Gunpowder shooters: %d%% chance to save a charge.",
	"Shooters: +%d%% critical chance, +%d%% shot damage and −%d%% hire cost.",
	"Earn +%d gold for each enemy killed by a shooter.",
	"Train %d squads; +%d range, +%d health and +%d%% damage against siege engines.",
]

const COMPLETE := Color("b8d2a4")
const CURRENT := Color("f6db9b")
const LOCKED := Color("a7b1b7")
const STAGE_TEXT: Array[Color] = [COMPLETE, CURRENT, LOCKED]

var _status := Label.new()
var _rows: Array[Label] = []
var _frames: Array[PanelContainer] = []
var _faces: Array[StyleBoxFlat] = []
var _reason := Label.new()
var _buy := Button.new()
var _next: int = 1


func _init() -> void:
	visible = false
	add_theme_constant_override("separation", 5)
	_status.add_theme_color_override("font_color", CURRENT)
	_faces = [
		_stage_face(Color("252b24"), COMPLETE),
		_stage_face(Color("322b1d"), CURRENT),
		_stage_face(Color("20282e"), Color("45535e")),
	]
	add_child(_status)
	for stage in BowSchool.STAGES:
		var frame := PanelContainer.new()
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(frame)
		var label := Label.new()
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 320.0
		frame.add_child(label)
		_rows.append(label)
		_frames.append(frame)
	UiTiles.paint(_buy, &"ranged", Vector2(0, 42))
	add_child(_buy)
	_buy.pressed.connect(
		func() -> void:
			if _buy.visible and not _buy.disabled:
				research.emit(_next)
	)
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.add_theme_color_override("font_color", CURRENT)
	add_child(_reason)


static func _stage_face(background: Color, stripe: Color) -> StyleBoxFlat:
	var face := StyleBoxFlat.new()
	face.bg_color = background
	face.border_color = stripe
	face.border_width_left = 3
	face.set_corner_radius_all(3)
	face.set_content_margin_all(6)
	return face


func refresh(state: CampaignState, db: GameDB = null) -> void:
	var rules := state.settlement_rules
	if rules == null:
		return
	var stage := state.bow_school_stage
	var operating := state.working("school")
	var limit := rules.school_master_drill if stage == BowSchool.STAGES else rules.drilled_squads
	var drilled := (
		BowSchool.trained(state.roster, db, limit).size() if db != null and operating else 0
	)
	_status.text = (
		tr("Research %d/%d · squads drilled %d/%d") % [stage, BowSchool.STAGES, drilled, limit]
	)
	var stats: Array[Array] = [
		[rules.school_powder_save_percent],
		[rules.school_stage_crit, rules.school_shot_percent, rules.school_hire_discount],
		[rules.school_kill_gold],
		[
			rules.school_master_drill,
			rules.school_extra_reach,
			rules.school_extra_hp,
			rules.school_engine_percent
		],
	]
	_next = stage + 1
	var reason := BowSchool.upgrade_refusal(state, _next)
	for index in _rows.size():
		var name := (
			tr("Completed")
			if index < stage
			else tr("Available") if index == stage and reason.is_empty() else tr("Locked")
		)
		_rows[index].text = tr("%d. %s — %s") % [index + 1, name, tr(EFFECTS[index]) % stats[index]]
		var face := 0 if index < stage else (1 if index == stage and reason.is_empty() else 2)
		if _frames[index].get_theme_stylebox("panel") != _faces[face]:
			_frames[index].add_theme_stylebox_override("panel", _faces[face])
			_rows[index].add_theme_color_override("font_color", STAGE_TEXT[face])
	_buy.visible = stage < BowSchool.STAGES
	_buy.text = tr("Research stage %d · %d gold") % [_next, rules.school_upgrade_cost]
	_buy.disabled = not reason.is_empty()
	_reason.text = tr(reason) if not reason.is_empty() else ""
	_reason.visible = not reason.is_empty()
