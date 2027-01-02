class_name StrategicMapRoad
extends VBoxContainer
## Read-only scouts and convoy panel, plus explicit requests to the campaign facade.
## Unknown or stale intel is never replaced by a hidden simulation position.

signal committed
signal refused

const LOOK = preload("res://src/ui/strategic_map_look.gd")

var before_action: Callable
var _campaign: StrategicCampaign
var _scout := Button.new()
var _intel := Label.new()
var _loadout := Label.new()
var _transfer := VBoxContainer.new()
var _resource := OptionButton.new()
var _amount := SpinBox.new()
var _load := Button.new()
var _unload := Button.new()
var _stock: Dictionary = {}
var _carried: Dictionary = {}
var _capacity: Dictionary = {}
var _scouting := false
var _busy := false


func _init() -> void:
	hide()
	add_theme_constant_override("separation", 8)
	LOOK.label("Scouting", self, 21, LOOK.GOLD)
	LOOK.setup_label(_intel, self, 17, LOOK.INK)
	LOOK.setup_button(_scout, self, "Send scouts", false)
	_scout.icon = LOOK.icon("scout")
	_scout.add_theme_constant_override("icon_max_width", 26)
	_scout.pressed.connect(_dispatch)
	LOOK.label("Convoy", self, 21, LOOK.GOLD)
	LOOK.setup_label(_loadout, self, 17, LOOK.INK)
	add_child(_transfer)
	_build_transfer()


func bind(campaign: StrategicCampaign) -> void:
	_campaign = campaign
	visible = _campaign.road_enabled()
	if not visible:
		_scouting = false
		return
	_show_intel()
	_show_convoy()


func set_busy(busy: bool) -> void:
	_busy = busy
	if _campaign != null and visible:
		_show_intel()
		_refresh_transfer_actions()


func scouting() -> bool:
	return _scouting


func _build_transfer() -> void:
	_transfer.add_theme_constant_override("separation", 6)
	_transfer.add_child(_resource)
	_resource.set_meta(&"chart_font", 18)
	_resource.set_meta(&"chart_target", 42)
	_resource.add_item("Powder")
	_resource.set_item_metadata(0, "powder")
	_resource.add_item("Supplies")
	_resource.set_item_metadata(1, "supplies")
	_resource.item_selected.connect(func(_index: int) -> void: _update_amount())
	_transfer.add_child(_amount)
	_amount.min_value = 1.0
	_amount.step = 1.0
	_amount.value = 1.0
	_amount.get_line_edit().set_meta(&"chart_font", 18)
	_amount.get_line_edit().set_meta(&"chart_target", 42)
	_amount.value_changed.connect(func(_value: float) -> void: _refresh_transfer_actions())
	var pair := HFlowContainer.new()
	pair.add_theme_constant_override("h_separation", 8)
	_transfer.add_child(pair)
	LOOK.setup_button(_load, pair, "Load cargo", true)
	LOOK.setup_button(_unload, pair, "Unload cargo", false)
	_load.autowrap_mode = TextServer.AUTOWRAP_OFF
	_unload.autowrap_mode = TextServer.AUTOWRAP_OFF
	_load.pressed.connect(_move.bind(true))
	_unload.pressed.connect(_move.bind(false))


func _show_intel() -> void:
	var scout := _campaign.road_scout()
	var now := _campaign.snapshot.turn.minute()
	var due := DataConvert.to_int(scout.get("due_minute", -1))
	_scouting = due >= now
	var report := _campaign.road_intel()
	var lines := PackedStringArray()
	if _scouting:
		lines.append(tr("Scouts return in %s.") % _duration(due - now))
	if report.is_empty():
		lines.append(
			(
				tr("The scouts found no enemy at the last observation.")
				if DataConvert.to_int(scout.get("observation_minute", -1)) >= 0
				else tr("Enemy positions are unknown.")
			)
		)
	for enemy: String in report:
		lines.append(_sighting(enemy, report[enemy] as Dictionary))
	_intel.text = "\n".join(lines)
	_scout.disabled = _busy or not DataConvert.to_bool(scout.get("can_dispatch", false))
	_scout.tooltip_text = (
		tr("Scouting takes %s.") % _duration(DataConvert.to_int(scout.get("scout_minutes", 0)))
	)


func _sighting(enemy: String, row: Dictionary) -> String:
	var node := str(row.get("node", ""))
	var location := tr(_campaign.chapter.place(node))
	if node.is_empty():
		location = (
			"%s → %s"
			% [
				tr(_campaign.chapter.place(str(row.get("from", "")))),
				tr(_campaign.chapter.place(str(row.get("to", ""))))
			]
		)
	var age := DataConvert.to_int(row.get("age", 0))
	var eta := DataConvert.to_int(row.get("eta_minutes", -1))
	var army := tr(_campaign.chapter.army_name(enemy))
	if army.is_empty():
		army = tr("Enemy")
	var line := tr("Last report: %s · %s · %s ago") % [army, location, _duration(age)]
	if DataConvert.to_bool(row.get("stale", false)):
		return line + "\n" + tr("Report is old; present position unknown.")
	var pursuit_to := str(row.get("pursuit_to", ""))
	if eta >= 0 and not pursuit_to.is_empty():
		line += (
			"\n"
			+ (
				tr("Estimated enemy arrival: %s · %s in %s")
				% [army, tr(_campaign.chapter.place(pursuit_to)), _duration(eta)]
			)
		)
	elif eta >= 0:
		line += "\n" + tr("Estimated time left on that road: %s") % _duration(eta)
	return line


func _show_convoy() -> void:
	var info := _campaign.road_convoy()
	_stock = info.get("stock", {})
	_carried = info.get("carried", {})
	_capacity = info.get("capacity", {})
	_loadout.text = (
		tr("Carried: %d/%d powder · %d/%d supplies")
		% [
			_count(_carried, "powder"),
			_count(_capacity, "powder"),
			_count(_carried, "supplies"),
			_count(_capacity, "supplies")
		]
	)
	_transfer.visible = DataConvert.to_bool(info.get("can_transfer", false))
	if _transfer.visible:
		_loadout.text += (
			"\n"
			+ (
				tr("Local stock: %d powder · %d supplies")
				% [_count(_stock, "powder"), _count(_stock, "supplies")]
			)
		)
	_update_amount()


func _kind() -> String:
	return str(_resource.get_item_metadata(_resource.selected)) if _resource.selected >= 0 else ""


func _limit(loading: bool) -> int:
	var kind := _kind()
	var carried := _count(_carried, kind)
	var stock := _count(_stock, kind)
	if loading:
		return mini(stock, maxi(0, _count(_capacity, kind) - carried))
	return mini(carried, maxi(0, StrategicTreasuryWire.MAX_BALANCE - stock))


func _update_amount() -> void:
	_amount.max_value = float(maxi(1, maxi(_limit(true), _limit(false))))
	_refresh_transfer_actions()


func _refresh_transfer_actions() -> void:
	_load.disabled = _busy or not _transfer.visible or _amount.value > _limit(true)
	_unload.disabled = _busy or not _transfer.visible or _amount.value > _limit(false)


func _ready_action() -> bool:
	return (
		not _busy
		and _campaign != null
		and before_action.is_valid()
		and DataConvert.to_bool(before_action.call())
		and _campaign.snapshot.pending_request() == null
	)


func _dispatch() -> void:
	if _scout.disabled or not _ready_action():
		return
	if _campaign.scout_road():
		committed.emit()
	else:
		refused.emit()


func _move(loading: bool) -> void:
	var button := _load if loading else _unload
	if button.disabled:
		return
	# The refreshed panel may clamp the spinbox; preserve the precise request.
	var kind := _kind()
	var amount := int(_amount.value)
	if not _ready_action():
		return
	if _campaign.transfer_road_convoy(kind, amount, loading):
		committed.emit()
	else:
		refused.emit()


static func _count(shelf: Dictionary, key: String) -> int:
	return DataConvert.to_int(shelf.get(key, 0))


func _duration(minutes: int) -> String:
	return tr("%d h %02d m") % [minutes / 60, minutes % 60]
