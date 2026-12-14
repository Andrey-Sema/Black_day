class_name CampaignChoices
extends RefCounted
## Reconcile one bind of the campaign's hire and building tiles. Only stable identities
## survive; price, order and availability come from the live state, never the old quote.

var _create: Callable
var _reuse: bool


func _init(create: Callable, reuse: bool) -> void:
	_create = create
	_reuse = reuse


func hires(
	db: GameDB,
	state: CampaignState,
	pages: Dictionary[StringName, Container],
	buttons: Array[Button],
	describe: Callable
) -> void:
	var spare := _previous(buttons, "unit")
	var prices: Dictionary[StringName, int] = {}
	var ordered: Array[StringName] = []
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if def.is_player_offer() and (not state.story_assault or StoryAssault.eligible(def)):
			ordered.append(id)
			prices[id] = state.hire_price(def)
	ordered.sort_custom(
		func(a: StringName, b: StringName) -> bool:
			return prices[a] < prices[b] or (prices[a] == prices[b] and String(a) < String(b))
	)
	var offsets: Dictionary[StringName, int] = {}
	for id in ordered:
		var def := db.get_unit(id)
		var kind := UiTiles.troop_class(def)
		var page := pages[kind]
		var button := _take(spare, page, kind, "hire", String(id), describe)
		button.set_meta("unit", String(id))
		button.set_meta("hint", UiText.unit_summary(def))
		_refresh(button, kind, UiText.unit(id), prices[id], UiIcons.unit(def))
		var index: int = offsets.get(kind, 0)
		if button.get_index() != index:
			page.move_child(button, index)
		offsets[kind] = index + 1
		buttons.append(button)
	_retire(spare)


func buildings(
	state: CampaignState, row: Container, buttons: Array[Button], describe: Callable
) -> void:
	var spare := _previous(buttons, "building")
	if not state.story_assault:
		for id: String in CampaignState.BUILDINGS:
			var title := String(TranslationServer.translate(id.capitalize()))
			var limit := state.building_limit(id)
			if limit > 1:
				title += " %d/%d" % [state.building_count(id), limit]
			var button := _take(spare, row, &"buildings", "build", id, describe)
			button.set_meta("building", id)
			button.set_meta("hint", UiHints.BUILDINGS.get(id, ""))
			_refresh(button, &"buildings", title, state.building_price(id), UiIcons.building(id))
			if button.get_index() != buttons.size():
				row.move_child(button, buttons.size())
			buttons.append(button)
	_retire(spare)


func _previous(buttons: Array[Button], field: String) -> Dictionary[String, Button]:
	var spare: Dictionary[String, Button] = {}
	for button in buttons:
		spare[str(button.get_meta(field))] = button
	buttons.clear()
	if not _reuse:
		_retire(spare)
		spare.clear()
	return spare


func _take(
	spare: Dictionary[String, Button],
	page: Container,
	kind: StringName,
	action: String,
	id: String,
	describe: Callable
) -> Button:
	if spare.has(id) and spare[id].get_parent() == page:
		var kept := spare[id]
		spare.erase(id)
		return kept
	var button: Button = _create.call(page, "", kind, action, null, id)
	UiTiles.inspect_tile(button, describe.bind(button))
	return button


static func _retire(spare: Dictionary[String, Button]) -> void:
	for id in spare:
		var button := spare[id]
		button.get_parent().remove_child(button)
		button.queue_free()


static func _refresh(
	button: Button, kind: StringName, title: String, price: int, icon: Texture2D
) -> void:
	var label := title + "\n" + String(TranslationServer.translate("%d g")) % price
	button.set_meta("price", price)
	if button.text == label and button.icon == icon:
		return
	if not button.text.is_empty():
		# Reset the starting font size; an old, longer quote may have shrunk the tile.
		UiTiles.paint(button, kind)
	button.text = label
	if button.icon != icon:
		button.custom_minimum_size = UiTiles.TILE_SIZE
		button.icon = null
		UiTiles.set_icon(button, icon)
	UiTiles.fit(button)
