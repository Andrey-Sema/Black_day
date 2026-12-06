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

var _status := Label.new()
var _rows: Array[Label] = []
var _reason := Label.new()
var _buy := Button.new()
var _next: int = 1


func _init() -> void:
	visible = false
	add_child(_status)
	for stage in BowSchool.STAGES:
		var label := Label.new()
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 320.0
		add_child(label)
		_rows.append(label)
	add_child(_buy)
	_buy.pressed.connect(func() -> void: research.emit(_next))
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_reason)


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
	for index in _rows.size():
		var name := (
			tr("Completed")
			if index < stage
			else tr("Available") if index == stage else tr("Locked")
		)
		_rows[index].text = tr("%d. %s — %s") % [index + 1, name, tr(EFFECTS[index]) % stats[index]]
	_next = stage + 1
	var reason := BowSchool.upgrade_refusal(state, _next)
	_buy.visible = stage < BowSchool.STAGES
	_buy.text = tr("Research stage %d · %d gold") % [_next, rules.school_upgrade_cost]
	_buy.disabled = not reason.is_empty()
	_reason.text = tr(reason) if not reason.is_empty() else ""
	_reason.visible = not reason.is_empty()
