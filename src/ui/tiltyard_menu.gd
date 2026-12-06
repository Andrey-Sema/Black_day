class_name TiltyardMenu
extends VBoxContainer
## The popup lists next-rank choices even when locked, so the player sees what to build.

signal promoted(choice: String)

var _options := OptionButton.new()
var _reason := Label.new()
var _submit := Button.new()
var _choices: PackedStringArray = []
var _refusals: PackedStringArray = []
var _sizes: PackedStringArray = []
var _catalog: GameDB
var _ranks: Dictionary[StringName, Array] = {}


func _init() -> void:
	hide()
	_options.custom_minimum_size.y = 42.0
	_options.fit_to_longest_item = false
	_options.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_options.get_popup().max_size.y = 432
	_options.item_selected.connect(func(_index: int) -> void: _update())
	add_child(_options)
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.add_theme_color_override("font_color", Color("e6d6a8"))
	add_child(_reason)
	UiTiles.paint(_submit, &"cavalry", Vector2(0, 42))
	_submit.pressed.connect(
		func() -> void:
			if not _submit.disabled:
				promoted.emit(UiTiles.picker_value(_options))
	)
	add_child(_submit)


func refresh(state: CampaignState, db: GameDB) -> void:
	var labels: PackedStringArray = []
	var choices: PackedStringArray = []
	_refusals.clear()
	_sizes.clear()
	_submit.text = tr("Promote for %d gold") % state.settlement_rules.tiltyard_price
	if db != _catalog:
		_catalog = db
		_ranks.clear()
	if db != null:
		var used := Tiltyard.used(state)
		for row in state.roster:
			if DataConvert.to_int(row["fit"]) <= 0:
				continue
			var id := DataConvert.to_int(row["id"])
			var def := db.get_unit(StringName(str(row["kind"])))
			if not _ranks.has(def.id):
				_ranks[def.id] = Tiltyard.options(db, def)
			for target: StringName in _ranks[def.id]:
				var upgraded := db.get_unit(target)
				var label := (
					"%s #%d → %s (%d)"
					% [UiText.unit(def.id), id, UiText.unit(target), upgraded.tier]
				)
				var refusal := Tiltyard.refusal(state, db, row, target, used)
				labels.append(("🔒 " if not refusal.is_empty() else "") + label)
				choices.append("%d %s" % [id, target])
				_refusals.append(tr(refusal) if not refusal.is_empty() else "")
				var wounded: Array = row["wounded"]
				var living := DataConvert.to_int(row["fit"]) + wounded.size()
				_sizes.append(
					(
						(
							tr("This formation can keep only %d of %d soldiers.")
							% [upgraded.squad_size, living]
						)
						if upgraded.squad_size < living
						else ""
					)
				)
	if choices != _choices or _labels_changed(labels):
		var last := UiTiles.picker_value(_options)
		_options.clear()
		_choices = choices
		for index in choices.size():
			UiTiles.picker_item(_options, labels[index], choices[index])
		if last in choices:
			UiTiles.picker_select(_options, last)
		elif not choices.is_empty():
			var first_valid := _refusals.find("")
			_options.select(maxi(0, first_valid))
	_update()


func _labels_changed(labels: PackedStringArray) -> bool:
	for index in labels.size():
		if _options.get_item_text(index) != labels[index]:
			return true
	return false


func _update() -> void:
	var index := _options.selected
	_submit.disabled = index < 0 or not _refusals[index].is_empty()
	_options.visible = index >= 0
	if index < 0:
		_reason.show()
		_reason.text = tr("No squads with a next rank.")
		return
	_reason.text = _refusals[index] if _submit.disabled else _sizes[index]
	_reason.visible = not _reason.text.is_empty()
