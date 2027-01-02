class_name StrategicMapRetinue
extends Control
## P8 map overlay binding. UI owns choice controls; only the campaign facade
## commits preparations, starts training or recruits. The map owns the clock.

signal battle_ready(campaign: StrategicCampaign)
signal updated
signal modal_changed(open: bool)

var preparation := StrategicRetinuePanel.new()
var base := StrategicBasePanel.new()
var base_button := Button.new()
var before_open: Callable
var _campaign: StrategicCampaign
var _base_offer: Dictionary = {}
var _busy := false


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for panel: PanelContainer in [preparation, base]:
		add_child(panel)
		panel.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	preparation.requested.connect(_prepare)
	preparation.dismissed.connect(_dismiss)
	preparation.rename_requested.connect(_rename_preparation)
	base.dismissed.connect(_dismiss)
	base.rename_requested.connect(_rename_base)
	base.training_requested.connect(_train)
	base.recruit_requested.connect(_recruit)
	base_button.text = "Retinue base"
	base_button.custom_minimum_size.y = 50
	base_button.add_theme_font_size_override("font_size", 19)
	base_button.pressed.connect(_open_base)
	base_button.hide()


## The direct map button shares chart touch metrics only on compact windows.
## Retinue overlays and the ordinary desktop base layout keep their own sizes.
func resize_projection(projection: float, compact: bool) -> void:
	if compact:
		base_button.set_meta(&"chart_font", 19)
		base_button.set_meta(&"chart_target", 44)
		StrategicMapLook.resize_controls(base_button, projection, 44)
	elif base_button.has_meta(&"chart_font"):
		base_button.remove_meta(&"chart_font")
		base_button.remove_meta(&"chart_target")
		base_button.custom_minimum_size = Vector2(0.0, 50.0)
		base_button.add_theme_font_size_override("font_size", 19)


func bind(campaign: StrategicCampaign) -> void:
	_campaign = campaign
	_base_offer = _campaign.base_offer()
	base_button.visible = DataConvert.to_bool(_base_offer.get("available", false))
	base_button.text = (
		"Retinue base"
		if DataConvert.to_bool(_base_offer.get("training_available", false))
		else "Retinue reinforcements"
	)


func roster(campaign: StrategicCampaign) -> Array[Dictionary]:
	_campaign = campaign
	var current := _campaign.retinue_offer()
	if DataConvert.to_bool(current.get("enabled", false)):
		var rows: Array[Dictionary] = []
		for row: Dictionary in current.get("roster", []) as Array:
			rows.append(row)
		return rows
	var existing: StrategicArmyRoster = campaign.snapshot.estate.rosters.get(campaign.chapter.army)
	return existing.squads() if existing != null else []


func reset() -> void:
	preparation.hide()
	base.hide()
	_campaign = null
	_base_offer.clear()
	base_button.hide()


func blocked() -> bool:
	return preparation.visible or base.visible


func set_busy(busy: bool) -> void:
	_busy = busy
	base_button.disabled = busy


func can_wait() -> bool:
	return DataConvert.to_bool(_base_offer.get("can_wait", false))


func march_advice() -> String:
	if _campaign == null:
		return ""
	var offer := _campaign.retinue_offer()
	if not DataConvert.to_bool(offer.get("enabled", false)):
		return ""
	for row: Dictionary in offer.get("roster", []) as Array:
		if DataConvert.to_int(row["fit"]) > 0:
			return ""
	return tr(
		"No fit squads. Wait for recovery or treasury income, then replenish at a friendly site."
	)


func offer_battle(campaign: StrategicCampaign) -> bool:
	_campaign = campaign
	var offer := _campaign.retinue_offer()
	if not DataConvert.to_bool(offer.get("enabled", false)):
		return false
	if campaign.snapshot.active_request != null or campaign.has_pending_defeat():
		return false
	preparation.offer(offer)
	modal_changed.emit(true)
	return true


func _prepare(
	deployed: PackedInt32Array, reserved: PackedInt32Array, gold: int, powder: int, source: String
) -> void:
	if _busy:
		return
	if _campaign.configure_retinue(deployed, reserved, gold, powder, source):
		_dismiss()
		battle_ready.emit(_campaign)
	else:
		preparation.refused("The retinue plan was refused. Your strategic save was not changed.")


func _rename_preparation(id: int, name_text: String) -> void:
	if _busy:
		return
	var draft := preparation.draft()
	if _campaign.rename_retinue(id, name_text):
		var latest := _campaign.retinue_offer()
		latest["pending_plan"] = draft  # presentation only; confirm still validates the whole plan
		preparation.offer(latest)
		preparation.refused("Squad name saved. Confirm the deployment when ready.")
		updated.emit()
	else:
		preparation.refused("The squad name was refused.")


func _rename_base(id: int, name_text: String) -> void:
	if _busy:
		return
	if _campaign.rename_retinue(id, name_text):
		base.offer(_campaign.base_offer(), _campaign)
		updated.emit()
	else:
		base.refused("The squad name was refused.")


func _open_base() -> void:
	if _busy or base_button.disabled or _campaign == null or not before_open.is_valid():
		return
	if not DataConvert.to_bool(before_open.call()):
		return
	_base_offer = _campaign.base_offer()
	if not DataConvert.to_bool(_base_offer.get("available", false)):
		return
	base.offer(_base_offer, _campaign)
	modal_changed.emit(true)


func _train(squad_id: int) -> void:
	if _busy:
		return
	if _campaign.start_training(squad_id):
		_dismiss()
		updated.emit()
	else:
		base.offer(_campaign.base_offer(), _campaign)
		base.refused(_campaign.problem)


func _recruit() -> void:
	if _busy:
		return
	if _campaign.recruit_retinue():
		_dismiss()
		updated.emit()
	else:
		base.offer(_campaign.base_offer(), _campaign)
		base.refused(_campaign.problem)


func _dismiss() -> void:
	preparation.hide()
	base.hide()
	modal_changed.emit(false)
