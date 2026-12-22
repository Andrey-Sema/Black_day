class_name CaptainRosterPanel
extends VBoxContainer
## The same officer controls in the School of War and the general campaign panel.

signal requested(action: String, argument: String)

const DOCTRINE_NAMES: Dictionary[StringName, String] = {
	&"command": "Command",
	&"formation": "Formation discipline",
	&"drill": "Combat drill",
}

var _state: CampaignState
var _db: GameDB
var _squads := OptionButton.new()
var _officers := OptionButton.new()
var _doctrines := OptionButton.new()
var _train := Button.new()
var _hire := Button.new()
var _assign := Button.new()
var _unassign := Button.new()
var _study := Button.new()
var _activate := Button.new()
var _remove := Button.new()
var _details := Label.new()
var _portrait := TextureRect.new()
var _training := Label.new()
var _cache := ""
var _equipment := Button.new()
var _honor := Button.new()
var _equipment_window := CaptainEquipmentWindow.new()


func _init() -> void:
	add_theme_constant_override("separation", 7)
	var opening := Label.new()
	opening.text = tr("School of War · Officers")
	opening.add_theme_font_size_override("font_size", 19)
	add_child(opening)
	_add_picker("Training squad", _squads)
	_add_picker("Officer roster", _officers)
	var officer_details := HBoxContainer.new()
	_portrait.custom_minimum_size = Vector2(76.0, 57.0)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.visible = false
	officer_details.add_child(_portrait)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	officer_details.add_child(_details)
	add_child(officer_details)
	_training.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_training)
	var options := HFlowContainer.new()
	add_child(options)
	_add_action(options, _train, "Train squad", "captain_train", _squad_argument)
	_add_action(options, _hire, "Hire offered officer", "captain_hire", _squad_argument)
	_add_action(options, _assign, "Assign to squad", "captain_assign", _assignment)
	_add_action(options, _unassign, "Remove assignment", "captain_assign", _unassignment)
	for key: StringName in PlayerCaptain.DISCIPLINES:
		_doctrines.add_item(tr(DOCTRINE_NAMES[key]))
	_add_picker("Personal doctrine", _doctrines)
	var lessons := HFlowContainer.new()
	add_child(lessons)
	_add_action(lessons, _study, "Train doctrine", "captain_study", _doctrine_argument)
	_add_action(lessons, _activate, "Use learned doctrine", "captain_doctrine", _doctrine_argument)
	_add_action(lessons, _remove, "Unequip doctrine", "captain_doctrine", _unassignment)
	_equipment.text = tr("Officer equipment")
	_equipment.pressed.connect(_open_equipment)
	lessons.add_child(_equipment)
	_add_action(
		lessons, _honor, "Officer's Honor", "captain_equipment_honor", func() -> String: return ""
	)
	add_child(_equipment_window)
	_equipment_window.requested.connect(requested.emit)


func _add_picker(label: String, picker: OptionButton) -> void:
	var row := HBoxContainer.new()
	add_child(row)
	var title := Label.new()
	title.text = tr(label)
	row.add_child(title)
	picker.fit_to_longest_item = false
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.item_selected.connect(func(_index: int) -> void: _render())
	row.add_child(picker)


func _add_action(
	row: Container, tile: Button, label: String, action: String, argument: Callable
) -> void:
	tile.text = tr(label)
	tile.focus_mode = Control.FOCUS_NONE
	tile.pressed.connect(func() -> void: requested.emit(action, str(argument.call())))
	row.add_child(tile)


func _open_equipment() -> void:
	_equipment_window.open_section(CaptainEquipmentWindow.Section.LOADOUT, _selected_id(_officers))


func refresh(state: CampaignState, db: GameDB) -> void:
	_state = state
	_db = db
	_equipment_window.observe(state, db)
	if state == null or db == null:
		_cache = ""
		_render()
		return
	var signature := JSON.stringify(
		[
			state.get_instance_id(),
			state.phase,
			state.day,
			state.gold,
			state.working("war_school"),
			state.roster,
			state.captains.write()
		]
	)
	if signature == _cache:
		return
	_cache = signature
	_list_squads()
	_list_officers()
	_render()


func _list_squads() -> void:
	var chosen := _selected_id(_squads)
	_squads.clear()
	for row: Dictionary in _state.roster:
		if not PlayerCaptainRoster.can_lead(_db, row):
			continue
		var id := PlayerCaptain.whole(row["id"])
		var def := _db.get_unit(StringName(str(row["kind"])))
		var text := "%s #%d" % [UiText.unit(def.id), id]
		if _state.captains.offers.has(id):
			text += " · " + tr("Offer")
		_squads.add_item(text, id)
	_restore(_squads, chosen)


func _list_officers() -> void:
	var chosen := _selected_id(_officers)
	_officers.clear()
	for officer: PlayerCaptain in _state.captains.owned.values():
		var def: PlayerCaptainCatalog.Entry = _db.player_captains.by_id[officer.kind]
		var text := tr("Bishop · %s") % tr(def.title) if officer.episcopal else tr(def.title)
		if officer.resting(_state.day):
			text += " · " + tr("Wounded")
		_officers.add_item(text, officer.id)
	_restore(_officers, chosen)


static func _selected_id(picker: OptionButton) -> int:
	return picker.get_selected_id() if picker.selected >= 0 else -1


static func _restore(picker: OptionButton, id: int) -> void:
	var i := picker.get_item_index(id)
	if i >= 0:
		picker.select(i)
	elif picker.item_count > 0:
		picker.select(0)


func _render() -> void:
	_portrait.hide()
	for button: Button in [
		_train, _hire, _assign, _unassign, _study, _activate, _remove, _equipment, _honor
	]:
		button.disabled = true
	if _state == null or _db == null:
		_details.text = ""
		_training.text = ""
		return
	var id := _selected_id(_squads)
	var officer: PlayerCaptain = _state.captains.owned.get(_selected_id(_officers))
	var rules := _db.rules.player_captains
	var manage := _state.can_manage()
	var school := manage and _state.working("war_school")
	var honor := _state.captains.equipment.honor_rank
	var honor_fee := rules.doctrine_gold + rules.doctrine_gold_step * honor
	_honor.text = (
		tr("Officer's Honor · rank %d/%d · %d g") % [honor, rules.max_doctrine_rank, honor_fee]
	)
	_honor.disabled = not school or honor >= rules.max_doctrine_rank or _state.gold < honor_fee
	var offer: Dictionary = _state.captains.offers.get(id, {})
	var row := PlayerCaptainRoster.squad_row(_state, id)
	_training.text = tr("Build a School of War to train squads and officers.")
	if not row.is_empty():
		var unit := _db.get_unit(StringName(str(row["kind"])))
		_train.text = tr("Train squad · %d g") % rules.training_gold
		_training.text = (
			tr("Chance of an officer: %.2f%%")
			% (
				mini(
					rules.recruit_max_percent * 100,
					(
						PlayerCaptainRoster.chance(rules, unit.tier) * 100
						+ _db.rules.captain_equipment.honor_recruit_bps_per_rank * honor
					)
				)
				/ 100.0
			)
		)
		_train.disabled = (
			not school
			or _state.gold < rules.training_gold
			or not offer.is_empty()
			or _state.captains.trained.get(id, 0) == _state.day
		)
	if not offer.is_empty():
		var def: PlayerCaptainCatalog.Entry = _db.player_captains.by_id[StringName(
			str(offer["kind"])
		)]
		var title := tr("Bishop · %s") % tr(def.title) if offer["episcopal"] else tr(def.title)
		_training.text = tr("Officer offer: %s · tier %d") % [title, def.tier]
		_hire.text = tr("Hire offered officer · %d g") % def.cost
		_hire.disabled = not school or _state.gold < def.cost
	else:
		_hire.text = tr("No officer offer")
	if officer == null:
		_details.text = tr("No officers hired. A paid drill can reveal a candidate.")
		return
	_portrait.texture = ArmySpriteCatalog.officer_portrait(
		officer.kind, officer.episcopal, officer.resting(_state.day)
	)
	_portrait.show()
	var stats := officer.stats(_db)
	var def: PlayerCaptainCatalog.Entry = _db.player_captains.by_id[officer.kind]
	var readiness := tr("Infirmary · off duty") if officer.resting(_state.day) else tr("Available")
	_details.text = tr("Tier %d · %d HP · %d attack · %s") % [def.tier, stats.x, stats.y, readiness]
	_details.text += "\n" + _role_summary(def)
	if officer.squad_id != 0:
		_details.text += "\n" + (tr("Commands squad #%d") % officer.squad_id)
	_equipment.disabled = not manage
	var selected := _discipline()
	var rank: int = officer.learned.get(selected, 0)
	var fee := rules.doctrine_gold + rules.doctrine_gold_step * rank
	var assigned := _state.captains.for_squad(id)
	_assign.disabled = (
		not manage
		or id <= 0
		or not PlayerCaptainRoster.can_lead(_db, row)
		or (assigned != null and assigned.id != officer.id)
	)
	_unassign.disabled = not manage or officer.squad_id == 0
	_study.text = tr("Train doctrine · %d g") % fee
	_study.disabled = not school or rank >= rules.max_doctrine_rank or _state.gold < fee
	_activate.disabled = not manage or rank == 0 or officer.active_doctrine == selected
	_remove.disabled = not manage or officer.active_doctrine == &""


func _role_summary(def: PlayerCaptainCatalog.Entry) -> String:
	var role := tr("Generalist")
	match def.role:
		&"foot":
			role = tr("Infantry specialist")
		&"ranged":
			role = tr("Ranged specialist")
		&"mounted":
			role = tr("Cavalry specialist")
		&"engine":
			role = tr("Engineer specialist")
	var line := (
		tr("%s: Resolve +%d · Steadiness +%d%% · Damage +%d%% · Protection +%d%%")
		% [role, def.morale, def.cohesion, def.damage, def.guard]
	)
	if def.off_role_damage < 0:
		line += "\n" + (tr("Outside specialty: %d%% damage") % def.off_role_damage)
	match def.ability:
		&"shield_hold":
			line += "\n" + tr("Shield Hold: added protection while holding in melee.")
		&"opening_volley":
			line += "\n" + tr("Opening Volley: the first shot has less spread.")
		&"machine_strike":
			line += "\n" + tr("Machine Strike: more damage against siege engines.")
		&"first_charge":
			line += "\n" + tr("First Charge: stronger first mounted charge.")
		&"steady_fallback":
			line += "\n" + tr("Steady Fallback: steadies the squad once under heavy shock.")
	return line


func _discipline() -> StringName:
	var index := maxi(0, _doctrines.selected)
	return PlayerCaptain.DISCIPLINES[index]


func _squad_argument() -> String:
	return str(_selected_id(_squads))


func _assignment() -> String:
	return "%d %d" % [_selected_id(_officers), _selected_id(_squads)]


func _unassignment() -> String:
	return "%d 0" % _selected_id(_officers)


func _doctrine_argument() -> String:
	return "%d %s" % [_selected_id(_officers), _discipline()]
