class_name CaptainEquipmentWindow
extends CampWindow
## The market of officers' equipment and the smithy's workbench: what is offered or was made,
## with its picture, bonuses and price, and everything the player owns and who wears it. Pieces
## are put on in the commanders' window (CommandersWindow).

signal requested(action: String, argument: String)

enum Section { MARKET, FORGE }
const CARD_WIDTH: float = 226.0

var _state: CampaignState
var _db: GameDB
var _section: Section = Section.MARKET
var _cache := ""
var _awaiting_purchase: int = -1
var _painted_revision: int = 0
var _status := Label.new()
var _scroll := ScrollContainer.new()
var _page := VBoxContainer.new()
## The offers' or the workbench's own buttons, in order.
var _orders: Array[Button] = []


func _init() -> void:
	_design = Vector2i(1000, 680)
	super()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", UiTheme.GOOD)
	body.add_child(_status)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_scroll)
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 10)
	_scroll.add_child(_page)


func observe(state: CampaignState, db: GameDB) -> void:
	if state != _state:
		_awaiting_purchase = -1
		hide()
	_state = state
	_db = db
	if visible:
		_purchase_result()
		_refresh()


func open_section(section: Section) -> void:
	if _state == null or _db == null:
		return
	_section = section
	_status.text = ""
	_awaiting_purchase = -1
	_cache = ""
	_heading.text = (
		tr("Officer equipment market")
		if section == Section.MARKET
		else tr("Officer equipment forge")
	)
	_refresh()
	_scroll.scroll_vertical = 0
	present()


func _refresh() -> void:
	if _state == null or _db == null:
		hide()
		return
	var gear := _state.captains.equipment
	var key := str(
		[
			_state.get_instance_id(),
			_state.phase,
			_state.day,
			_state.gold,
			_state.metal,
			_state.building_count("market"),
			_state.building_count("smithy"),
			_state.working("market"),
			_state.working("smithy"),
			gear.revision,
			_section,
		]
	)
	if key == _cache:
		return
	_cache = key
	_painted_revision += 1
	_status.visible = not _status.text.is_empty()
	_purse.text = tr("%d g") % _state.gold
	_orders.clear()
	empty(_page)
	if _section == Section.MARKET:
		_market(gear)
	else:
		_forge(gear)
	_inventory(gear)


func _market(gear: PlayerCaptainEquipment) -> void:
	words(
		_page,
		tr("New equipment at every dawn. Sold slots stay empty until tomorrow."),
		UiTheme.MUTED,
		14
	)
	var stall := _flow()
	for offer in gear.offers(_state, _db):
		var entry: PlayerCaptainEquipmentCatalog.Entry = _db.captain_equipment.by_id[offer["kind"]]
		var column := item_card(stall, entry, CARD_WIDTH)
		var sold := DataConvert.to_bool(offer["sold"])
		var text := tr("Sold for today") if sold else tr("Buy equipment · %d g") % entry.price
		var order := press(
			column,
			text,
			_action.bind(
				"captain_equipment_buy", "%d %s" % [offer["slot"], entry.id], _painted_revision
			),
			sold or not _state.can_manage() or _state.gold < entry.price,
			true
		)
		order.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
		_orders.append(order)


func _forge(gear: PlayerCaptainEquipment) -> void:
	var rules := _db.rules.captain_equipment
	var odds := rules.forge_odds(gear.honor_rank)
	var bench := card(_page)
	words(
		bench, tr("Forge work today: %d/%d") % [gear.attempts_used(_state), rules.forge_daily_limit]
	)
	words(
		bench,
		(
			tr("Tier I %.2f%% · tier II %.2f%% · tier III %.2f%%")
			% [odds.x / 100.0, odds.y / 100.0, odds.z / 100.0]
		)
	)
	words(
		bench,
		tr("Forge: weapon, chest, greaves or boots. Rings, pendants and cloaks are market-only."),
		UiTheme.MUTED,
		14
	)
	var working := _state.working("smithy") and _state.building_count("smithy") >= 2
	var exhausted := gear.attempts_used(_state) >= rules.forge_daily_limit
	var fee_missing := _state.gold < rules.forge_gold or _state.metal < rules.forge_metal
	_orders.append(
		press(
			bench,
			tr("Craft equipment · %d g + %d metal") % [rules.forge_gold, rules.forge_metal],
			_action.bind("captain_equipment_craft", "", _painted_revision),
			not _state.can_manage() or not working or (fee_missing and not exhausted),
			true
		)
	)
	if not working:
		words(bench, tr("A working level II smithy is required to craft officer equipment."))


## Everything bought and made, the newest first, and who wears it.
func _inventory(gear: PlayerCaptainEquipment) -> void:
	_page.add_child(UiTheme.heading(tr("Your equipment · %d") % gear.items.size()))
	if gear.items.is_empty():
		words(_page, tr("Nothing bought yet."), UiTheme.MUTED)
		return
	words(
		_page,
		tr(
			"Gold lines work for the whole army while the officer who wears the piece leads a squad. Put pieces on in Heroes and captains."
		),
		UiTheme.MUTED,
		14
	)
	var shelf := _flow()
	var serials: Array[int] = []
	serials.assign(gear.items.keys())
	serials.sort()
	serials.reverse()
	for serial in serials:
		var item := gear.items[serial]
		var column := item_card(shelf, _db.captain_equipment.by_id[item.kind], CARD_WIDTH)
		words(column, _wearer(item), UiTheme.GOOD if item.officer > 0 else UiTheme.FAINT, 14)


func _wearer(item: PlayerCaptainEquipment.Item) -> String:
	if not _state.captains.owned.has(item.officer):
		return tr("In store")
	var officer := _state.captains.owned[item.officer]
	return tr("Worn by: %s") % tr(_db.player_captains.by_id[officer.kind].title)


func _flow() -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	_page.add_child(flow)
	return flow


## A card of [param entry]: picture, name, tier and what it gives.
static func item_card(
	host: Container, entry: PlayerCaptainEquipmentCatalog.Entry, width: float
) -> VBoxContainer:
	var column := card(host, EquipmentArt.tint(entry.tier).darkened(0.45))
	var frame := column.get_parent() as Control
	frame.custom_minimum_size.x = width
	frame.size_flags_horizontal = Control.SIZE_FILL
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	column.add_child(top)
	picture(top, EquipmentArt.icon(entry), Vector2(64.0, 64.0))
	var title := VBoxContainer.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	words(title, _word(entry.title), EquipmentArt.tint(entry.tier), 16)
	words(title, _word("Tier %d") % entry.tier, UiTheme.FAINT, 13)
	EquipmentArt.describe(column, entry.bonuses)
	return column


static func _word(text: String) -> String:
	return String(TranslationServer.translate(text))


func _accept_click(revision: int) -> bool:
	return (
		visible
		and revision == _painted_revision
		and _state != null
		and _db != null
		and _state.can_manage()
	)


func _action(action: String, argument: String, revision: int) -> void:
	if not _accept_click(revision):
		return
	var gear := _state.captains.equipment
	var exhausted := (
		action == "captain_equipment_craft"
		and gear.attempts_used(_state) >= _db.rules.captain_equipment.forge_daily_limit
	)
	_status.text = tr(PlayerCaptainEquipment.FORGE_TIRED) if exhausted else ""
	_status.visible = exhausted
	if not exhausted:
		_awaiting_purchase = gear.items.size()
	requested.emit(action, argument)
	if _accept_click(revision):
		_purchase_result()
		_refresh()


func _purchase_result() -> void:
	if _state == null or _db == null or _awaiting_purchase < 0:
		return
	var gear := _state.captains.equipment
	if gear.items.size() <= _awaiting_purchase:
		return
	var item := gear.items[gear.items.size()]
	_status.text = tr("Added to inventory: %s") % tr(_db.captain_equipment.by_id[item.kind].title)
	_status.visible = true
	_awaiting_purchase = -1
