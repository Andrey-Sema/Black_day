class_name AssaultEnginePanel
extends PanelContainer
## Controls for the player's expedition engines. Signals carry ids only; the battlefield
## checks the order when its background simulation has been collected.

signal requested(engine_id: int, section: int)
signal purchase_requested(kind: StringName)

var aiming: bool = false
var _ids := PackedInt32Array()
var _picker := OptionButton.new()
var _aim := Button.new()
var _hold := Button.new()
var _status := Label.new()
var _offers := OptionButton.new()
var _purchase := Button.new()


func _init() -> void:
	hide()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("222721ed")
	style.border_color = Color("d8a66b")
	style.border_width_top = 2
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	var title := Label.new()
	title.text = "Siege engines"
	body.add_child(title)
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker.item_selected.connect(func(_index: int) -> void: cancel_aim())
	actions.add_child(_picker)
	_aim.text = "Choose target"
	_aim.pressed.connect(func() -> void: aiming = not aiming)
	actions.add_child(_aim)
	_hold.text = "Hold position"
	_hold.pressed.connect(_send_hold)
	actions.add_child(_hold)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_status)
	var replacements := HBoxContainer.new()
	body.add_child(replacements)
	_offers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offers.accessibility_name = tr("Replacement siege engine")
	replacements.add_child(_offers)
	_purchase.text = "Buy siege engine"
	_purchase.pressed.connect(_purchase_engine)
	replacements.add_child(_purchase)


func reset() -> void:
	cancel_aim()
	_picker.clear()
	_ids.clear()
	_offers.clear()
	hide()


func refresh(world: SimWorld, fighting: bool) -> void:
	visible = (
		fighting and world.assault_player != null and world.get_winner() == SimWorld.NO_WINNER
	)
	if not visible:
		cancel_aim()
		return
	var ids := PackedInt32Array()
	for engine in world.siege.machines:
		if engine.active():
			ids.append(engine.id)
	if ids != _ids:
		var previous := selected_engine()
		_ids = ids
		_picker.clear()
		for id in _ids:
			var device := world.siege.get_machine(id)
			_picker.add_item("%s · %d" % [tr(device.profile.title), id], id)
		if not select_engine(previous):
			cancel_aim()
	var machine := world.siege.get_machine(selected_engine())
	var working := machine != null and machine.state == SiegeMachine.State.ACCESS
	_aim.disabled = machine == null or working
	_hold.disabled = machine == null or working
	if _aim.disabled:
		cancel_aim()
	_status.text = _status_for(machine)
	_refresh_purchase(world)


func _refresh_purchase(world: SimWorld) -> void:
	var force := world.assault_player
	if _offers.item_count == 0:
		var order := force.engine_offers.keys()
		order.sort()
		for kind: StringName in order:
			var title := tr(world.siege.catalog.machines[kind].title)
			var quote: int = force.engine_offers[kind]
			_offers.add_item(tr("%s · %d g") % [title, quote])
			_offers.set_item_metadata(_offers.item_count - 1, kind)
	var kind := _purchase_kind()
	var price: int = force.engine_offers.get(kind, -1)
	var room := force.engine_room(world)
	_purchase.disabled = price <= 0 or price > force.gold_left() or room <= 0
	if room <= 0:
		_purchase.tooltip_text = tr("No room for another engine.")
	elif price > force.gold_left():
		_purchase.tooltip_text = tr("Not enough gold for this engine.")
	else:
		_purchase.tooltip_text = tr("Buy a replacement at the army camp.")


func _purchase_kind() -> StringName:
	return StringName(str(_offers.get_selected_metadata())) if _offers.selected >= 0 else &""


func _purchase_engine() -> void:
	var kind := _purchase_kind()
	if not _purchase.disabled and kind != &"":
		purchase_requested.emit(kind)


func _status_for(machine: SiegeMachine) -> String:
	if machine == null:
		return tr("No siege engines remain.")
	if aiming:
		return tr("Click or tap a front wall section to attack.")
	if machine.state == SiegeMachine.State.ACCESS:
		return tr("Deployed at section %d.") % (machine.target_section + 1)
	if machine.player_ordered:
		return tr("Attacking section %d.") % (machine.target_section + 1)
	return tr("Holding position. Choose a section to attack.")


func selected_engine() -> int:
	return _picker.get_selected_id() if _picker.selected >= 0 else -1


func select_engine(id: int) -> bool:
	var index := _ids.find(id)
	if index < 0:
		return false
	_picker.select(index)
	return true


func cancel_aim() -> void:
	aiming = false


## True when a targeting click was consumed, even if the wall was missed.
func target_at(siege: SiegeBattle, projected: Vector2) -> bool:
	if not visible or not aiming:
		return false
	var section := SiegeView.pick_wall(siege, projected)
	if section >= 0 and selected_engine() >= 0:
		requested.emit(selected_engine(), section)
		cancel_aim()
	return true


func _send_hold() -> void:
	cancel_aim()
	if selected_engine() >= 0:
		requested.emit(selected_engine(), -1)
