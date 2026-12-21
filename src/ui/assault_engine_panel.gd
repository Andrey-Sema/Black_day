class_name AssaultEnginePanel
extends PanelContainer
## Controls for the player's expedition engines. Signals carry ids only; the battlefield
## checks the order when its background simulation has been collected.

signal requested(engine_id: int, section: int)
signal purchase_requested(kind: StringName)
signal camp_build_requested(kind: StringName, point: Vector2)
signal camp_refund_requested(kind: StringName)

const CAMP_HINTS: Dictionary[StringName, String] = {
	&"barracks": "New squads muster at the camp barracks.",
	&"infirmary": "Heals nearby soldiers who are not fighting.",
	&"workshop": "Repairs nearby siege engines that are holding position.",
	&"warehouse": "Replenishes your army's powder from a limited reserve.",
}

var aiming: bool = false
var field_selected: bool = false
var _ids := PackedInt32Array()
var _combat := VBoxContainer.new()
var _title := Label.new()
var _picker := OptionButton.new()
var _aim := Button.new()
var _hold := Button.new()
var _status := Label.new()
var _offers := OptionButton.new()
var _purchase := Button.new()
var _camp_row := HBoxContainer.new()
var _camp_offers := OptionButton.new()
var _camp_place := Button.new()
var _camp_refund := Button.new()
var _camp_notice := Label.new()
var _camp_summary := Label.new()
var _camp_help := Label.new()
var _preparing: bool = false
var _camp_kind: StringName = &""
var _camp_choice: StringName = &""
var _camp_problem: String = ""
var _camp_cursor: Vector2 = Vector2.INF
var _camp_valid: bool = false
var _camp_focus: bool = false
var _camp_preview_world: SimWorld
var _camp_preview_tick: int = -1
var _camp_outline := PackedVector2Array()
var _camp_footprint := PackedVector2Array()
var _camp_coverage := PackedVector2Array()
var _engine_highlight := PackedVector2Array()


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
	_title.text = "Siege engines"
	_title.add_theme_font_size_override("font_size", 19)
	_title.add_theme_color_override("font_color", Color("eed2a7"))
	body.add_child(_title)
	body.add_child(_combat)
	var actions := HBoxContainer.new()
	_combat.add_child(actions)
	_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker.item_selected.connect(func(_index: int) -> void: clear_field_selection())
	actions.add_child(_picker)
	_aim.text = "Choose target"
	_aim.pressed.connect(_toggle_aim)
	actions.add_child(_aim)
	_hold.text = "Hold position"
	_hold.pressed.connect(_send_hold)
	actions.add_child(_hold)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_combat.add_child(_status)
	var replacements := HBoxContainer.new()
	_combat.add_child(replacements)
	_offers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offers.accessibility_name = tr("Replacement siege engine")
	replacements.add_child(_offers)
	_purchase.text = "Buy siege engine"
	_purchase.pressed.connect(_purchase_engine)
	replacements.add_child(_purchase)
	body.add_child(_camp_summary)
	_camp_summary.add_theme_color_override("font_color", Color("c5dbc2"))
	body.add_child(_camp_row)
	_camp_offers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_camp_offers.add_theme_constant_override("icon_max_width", 26)
	_camp_offers.get_popup().add_theme_constant_override("icon_max_width", 30)
	_camp_offers.accessibility_name = tr("Expedition camp buildings")
	_camp_offers.item_selected.connect(func(_index: int) -> void: cancel_camp())
	_camp_row.add_child(_camp_offers)
	_camp_place.text = "Place camp building"
	_camp_place.pressed.connect(_arm_camp)
	_camp_row.add_child(_camp_place)
	_camp_refund.text = "Refund"
	_camp_refund.tooltip_text = "Undo this building before the assault and recover its gold."
	_camp_refund.hide()
	_camp_refund.pressed.connect(_refund_camp)
	_camp_row.add_child(_camp_refund)
	_camp_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_camp_help)
	_camp_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_camp_notice.hide()
	body.add_child(_camp_notice)


func reset(preserve_choice: bool = false) -> void:
	_camp_choice = _selected_camp_kind() if preserve_choice else &""
	clear_field_selection()
	_picker.clear()
	_ids.clear()
	_offers.clear()
	_camp_offers.clear()
	cancel_camp()
	hide()


func refresh(world: SimWorld, fighting: bool, preparing: bool = false) -> void:
	visible = (
		(fighting or preparing)
		and world.assault_player != null
		and world.get_winner() == SimWorld.NO_WINNER
	)
	_preparing = preparing
	_combat.visible = visible and fighting
	_engine_highlight.clear()
	if not visible:
		clear_field_selection()
		cancel_camp()
		return
	_title.text = "Expedition camp" if preparing else "Siege support"
	_refresh_camp(world)
	if fighting:
		_refresh_combat(world)
	else:
		cancel_aim()


func _refresh_combat(world: SimWorld) -> void:
	var ids := PackedInt32Array()
	for engine in world.siege.machines:
		if engine.active() and engine.profile.mode != &"camp":
			ids.append(engine.id)
	if ids != _ids:
		var previous := selected_engine()
		_ids = ids
		_picker.clear()
		for id in _ids:
			var device := world.siege.get_machine(id)
			_picker.add_item("%s · %d" % [tr(device.profile.title), id], id)
		if not select_engine(previous):
			clear_field_selection()
	var machine := world.siege.get_machine(selected_engine())
	if machine != null:
		_engine_highlight = _projected_ring(machine.pos, 37.0)
	var working := machine != null and machine.state == SiegeMachine.State.ACCESS
	_aim.disabled = machine == null or working
	_hold.disabled = machine == null or working
	if _aim.disabled:
		cancel_aim()
	_status.text = _status_for(machine)
	_refresh_purchase(world)


func _refresh_camp(world: SimWorld) -> void:
	var force := world.assault_player
	var camp := force.field_camp
	var available := camp != null and not camp.offers.is_empty()
	_camp_row.visible = available
	_camp_summary.visible = available
	_camp_notice.visible = available and camp_armed()
	_camp_help.visible = available and _preparing and not camp_armed()
	if not available:
		cancel_camp()
		return
	if _camp_offers.item_count == 0:
		for kind: StringName in StoryFieldCamp.BUILDINGS:
			var quote: int = camp.offers.get(kind, -1)
			if quote > 0:
				var title := tr(StoryFieldCamp.title(kind))
				var icon := ExpeditionCampArt.texture(kind)
				_camp_offers.add_icon_item(icon, tr("%s · %d g") % [title, quote])
				var index := _camp_offers.item_count - 1
				_camp_offers.set_item_metadata(index, kind)
				_camp_offers.set_item_tooltip(index, tr(CAMP_HINTS[kind]))
				if kind == _camp_choice:
					_camp_offers.select(index)
	var kind := _selected_camp_kind()
	var price: int = camp.offers.get(kind, -1)
	var bought := camp.entries.has(kind)
	var can_refund := _preparing and bought and kind not in camp.inherited and not camp_armed()
	_camp_refund.visible = can_refund
	_camp_place.visible = not can_refund
	_camp_summary.text = (
		tr("Camp buildings: %d/%d · Gold left: %d")
		% [camp.entries.size(), camp.offers.size(), force.gold_left()]
	)
	var gold_left := force.gold_left()
	var reason := ""
	if bought:
		reason = tr("This building is already in the camp.")
	elif price > gold_left:
		reason = tr("You need %d more gold.") % (price - gold_left)
	var hint := str(CAMP_HINTS.get(kind, "Build in the expedition camp once the assault begins."))
	_camp_help.text = UiHints.compose(hint, reason)
	_camp_help.visible = not camp_armed() and (_preparing or not reason.is_empty())
	_camp_place.disabled = not camp_armed() and (bought or price <= 0 or price > force.gold_left())
	if camp_armed():
		_camp_place.text = "Cancel placement"
	elif bought:
		_camp_place.text = "Ready for battle" if _preparing else "Bought today"
	else:
		_camp_place.text = "Place camp building"
	_camp_place.tooltip_text = UiHints.compose(hint, reason)


func _selected_camp_kind() -> StringName:
	if _camp_offers.selected < 0:
		return &""
	return StringName(str(_camp_offers.get_selected_metadata()))


func _refund_camp() -> void:
	if _preparing and _camp_refund.visible:
		camp_refund_requested.emit(_selected_camp_kind())


func _arm_camp() -> void:
	if camp_armed():
		cancel_camp()
	elif not _camp_place.disabled:
		cancel_aim()
		_camp_kind = _selected_camp_kind()
		_camp_focus = camp_armed()


## A placement mode requests the camera once, then leaves it free to pan.
func take_camp_focus() -> bool:
	var focus := _camp_focus
	_camp_focus = false
	return focus


func camp_armed() -> bool:
	return _camp_kind != &""


func cancel_camp() -> void:
	_camp_kind = &""
	_camp_focus = false
	_camp_problem = ""
	_camp_cursor = Vector2.INF
	_camp_preview_world = null
	_camp_preview_tick = -1
	_camp_outline.clear()
	_camp_footprint.clear()
	_camp_coverage.clear()
	_camp_notice.hide()


## Called only while the frame owns the world. The draw step consumes the cached preview.
func preview_camp(world: SimWorld, projected: Vector2) -> void:
	if not camp_armed() or not visible or world.assault_player == null:
		_camp_cursor = Vector2.INF
		return
	var camp := world.assault_player.field_camp
	if camp == null:
		return
	if _camp_preview_world != world:
		_camp_outline = _projected_outline(StoryFieldCamp.zone(world))
		_camp_preview_world = world
	elif _camp_preview_tick == world.tick and _camp_cursor == projected:
		return
	_camp_preview_tick = world.tick
	_camp_cursor = projected
	_camp_coverage.clear()
	var hint := tr("Click or tap a clear spot in your camp.")
	if projected.is_finite():
		var at := _camp_point(world, projected)
		var hover_problem := camp.blocker(world, _camp_kind, at)
		_camp_valid = hover_problem.is_empty()
		_camp_footprint = _projected_outline(StoryFieldCamp.footprint(at))
		if _camp_valid and _camp_kind in [&"infirmary", &"workshop"]:
			var reach := float(world.db.rules.camp.field_support_radius)
			_camp_coverage = _projected_ring(at, reach)
		if not _camp_valid:
			hint = tr(hover_problem)
	_camp_notice.text = (
		hint if _camp_problem.is_empty() else tr("Last placement rejected: %s") % tr(_camp_problem)
	)


static func _projected_ring(point: Vector2, radius: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for step in range(37):
		var offset := Vector2.from_angle(TAU * float(step) / 36.0) * radius
		result.append(BattleSpace.project(point + offset))
	return result


static func _projected_outline(rect: Rect2) -> PackedVector2Array:
	var top_right := Vector2(rect.end.x, rect.position.y)
	var bottom_left := Vector2(rect.position.x, rect.end.y)
	return PackedVector2Array(
		[
			BattleSpace.project(rect.position),
			BattleSpace.project(top_right),
			BattleSpace.project(rect.end),
			BattleSpace.project(bottom_left),
			BattleSpace.project(rect.position),
		]
	)


func draw_camp_ghost(canvas: Node2D) -> void:
	if _combat.visible and not _engine_highlight.is_empty():
		canvas.draw_polyline(_engine_highlight, Color("e5bb7299"), 2.0, true)
	if not camp_armed():
		return
	if not _camp_outline.is_empty():
		canvas.draw_polyline(_camp_outline, Color("9bcf9a99"), 2.0, true)
	if _camp_cursor.is_finite() and not _camp_footprint.is_empty():
		if not _camp_coverage.is_empty():
			canvas.draw_polyline(_camp_coverage, Color("e5bb7280"), 2.0, true)
		var color := BuildPlacement.FITS if _camp_valid else BuildPlacement.BLOCKED
		canvas.draw_polyline(_camp_footprint, color, 2.0, true)


## The native expedition ABI uses integral camp coordinates. Preview and validate the same
## point that is sent to the owner; script battles and tabletop preparations keep precision.
static func _camp_point(world: SimWorld, projected: Vector2) -> Vector2:
	var at := BuildPlacement.field_point(projected)
	return at.round() if world.cpp_owner != null else at


## Invalid clicks keep the placement tool active and show the simulation's refusal.
func place_camp(world: SimWorld, projected: Vector2) -> bool:
	if not visible or not camp_armed() or world.assault_player == null:
		return false
	var camp := world.assault_player.field_camp
	if camp == null:
		return false
	var at := _camp_point(world, projected)
	_camp_problem = camp.blocker(world, _camp_kind, at)
	_camp_preview_tick = -1  # refresh the clicked site and its validation notice
	if _camp_problem.is_empty():
		camp_build_requested.emit(_camp_kind, at)
		cancel_camp()
	return true


func _toggle_aim() -> void:
	cancel_camp()
	aiming = not aiming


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
	if visible and _combat.visible and not _purchase.disabled and kind != &"":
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
	return (
		tr("Holding position. Right-click a front wall section to attack.")
		if field_selected
		else tr("Holding position. Choose a section to attack.")
	)


func selected_engine() -> int:
	return _picker.get_selected_id() if _picker.selected >= 0 else -1


func select_engine(id: int) -> bool:
	var index := _ids.find(id)
	if index < 0:
		return false
	_picker.select(index)
	return true


func choose_on_field(id: int) -> bool:
	if not select_engine(id):
		return false
	field_selected = true
	return true


func clear_field_selection() -> void:
	field_selected = false
	cancel_aim()


func cancel_aim() -> void:
	aiming = false


## True when a targeting click was consumed, even if the wall was missed.
func target_at(siege: SiegeBattle, projected: Vector2, right_click: bool = false) -> bool:
	if not visible or not _combat.visible or not (aiming or (right_click and field_selected)):
		return false
	var machine := siege.get_machine(selected_engine())
	if machine == null or not machine.active() or machine.state == SiegeMachine.State.ACCESS:
		return aiming
	var section := SiegePicking.pick_assault_target(siege, projected)
	if section >= 0:
		var piece := siege.fortress.segment(section)
		if machine.profile.mode != &"access" or piece.tower_profile == &"":
			requested.emit(machine.id, section)
			cancel_aim()
		return true
	return aiming


func _send_hold() -> void:
	cancel_aim()
	if visible and _combat.visible and selected_engine() >= 0:
		requested.emit(selected_engine(), -1)
