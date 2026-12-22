class_name ClinicMenu
extends VBoxContainer
## The infirmary's list: every squad with wounded, the dawn they return for free and the
## buttons that pay to put them back in the ranks now.

signal treated(choice: String)

const LIST_HEIGHT: float = 300.0
const ROW_HEIGHT: float = 92.0

var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _empty := Label.new()
var _rows: Array[Row] = []


## One squad. Rows are reused, so a refresh never replaces a button under the mouse.
class Row:
	extends PanelContainer
	var id: int = -1
	var wounded: int = 0
	var title := Label.new()
	var due := Label.new()
	var one := Button.new()
	var all := Button.new()

	func _init() -> void:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("221f1a")
		style.border_color = Color("6e562f")
		style.set_border_width_all(1)
		style.set_corner_radius_all(3)
		style.set_content_margin_all(6)
		add_theme_stylebox_override("panel", style)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var body := VBoxContainer.new()
		add_child(body)
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		body.add_child(title)
		due.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		due.add_theme_font_size_override("font_size", 13)
		due.add_theme_color_override("font_color", Color("c5b490"))
		body.add_child(due)
		var buttons := HBoxContainer.new()
		body.add_child(buttons)
		for button: Button in [one, all]:
			button.focus_mode = Control.FOCUS_NONE
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			buttons.add_child(button)


func _init() -> void:
	hide()
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.add_theme_color_override("font_color", Color("e6d6a8"))
	add_child(_empty)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)


func status(state: CampaignState) -> String:
	var lying := 0
	for row in Clinic.patients(state):
		var wounded: Array = row["wounded"]
		lying += wounded.size()
	return tr("Level %d · wounded: %d") % [_rank(state), lying]


func explain(state: CampaignState) -> String:
	var rules := state.progress_rules
	var rank := _rank(state) - 1
	var saved := tr("After a battle %d%% of the fallen are saved (up to %d), but not wiped squads.")
	saved = saved % [rules.infirmary_saved_percent[rank], rules.infirmary_rescue_cap[rank]]
	return saved + " " + tr("Those badly hurt come here too. All return at the next dawn.")


func _rank(state: CampaignState) -> int:
	return clampi(state.building_count("infirmary"), 1, 2)


func refresh(state: CampaignState, db: GameDB) -> void:
	var patients: Array[Dictionary] = []
	if db != null:
		patients = Clinic.patients(state)
	_empty.visible = patients.is_empty()
	_scroll.visible = not patients.is_empty()
	_empty.text = tr("No wounded: every surviving soldier is in the ranks.")
	while _rows.size() < patients.size():
		_add_row()
	for index in _rows.size():
		_rows[index].visible = index < patients.size()
		if index < patients.size():
			_fill(_rows[index], state, db, patients[index])
	_scroll.custom_minimum_size.y = minf(LIST_HEIGHT, patients.size() * ROW_HEIGHT)


func _add_row() -> void:
	var row := Row.new()
	row.one.pressed.connect(func() -> void: treated.emit("%d 1" % row.id))
	row.all.pressed.connect(func() -> void: treated.emit("%d %d" % [row.id, row.wounded]))
	_rows.append(row)
	_list.add_child(row)


func _fill(row: Row, state: CampaignState, db: GameDB, entry: Dictionary) -> void:
	var def := db.get_unit(StringName(str(entry["kind"])))
	var wounded: Array = entry["wounded"]
	var cost := Clinic.price(state, def)
	row.id = DataConvert.to_int(entry["id"])
	row.wounded = wounded.size()
	row.title.text = (
		tr("%s #%d · %d of %d fit, %d wounded")
		% [
			UiText.unit(def.id),
			row.id,
			DataConvert.to_int(entry["fit"]),
			def.squad_size,
			wounded.size()
		]
	)
	var lines: PackedStringArray = []
	var days := Clinic.returns(entry)
	for day in days:
		var line := tr("Back at the next dawn, free: %d") % days[day]
		if day > state.day + 1:
			line = tr("Back at dawn of day %d, free: %d") % [day, days[day]]
		lines.append(line)
	row.due.text = "\n".join(lines)
	_offer(row.one, tr("Return 1 · %d g") % cost, Clinic.refusal(state, db, entry))
	_offer(
		row.all,
		tr("Return all · %d g") % (cost * wounded.size()),
		Clinic.refusal(state, db, entry, wounded.size())
	)
	row.all.visible = wounded.size() > 1


func _offer(button: Button, text: String, refusal: String) -> void:
	button.text = text
	button.disabled = not refusal.is_empty()
	button.tooltip_text = tr(refusal) if button.disabled else tr("Back in the ranks at once.")
