extends PanelContainer
## Read-only developer inspector of the actual signed v4 QA campaign slot.
## No battle owner, authoring state, resource writes, or automatic cleanup is created here.

const Fixture = preload("res://tools/qa/strategic_campaign/fixture.gd")
const GOLD := Color("ebd49c")
const MUTED := Color("b6bec7")
const PAPER := Color("e9e2d2")
const SUCCESS := Color("9ec29b")
const WARNING := Color("dda991")
const BREAKPOINT := 920.0

@export var run_id: String = Fixture.RUN
@export var slot_id: String = Fixture.SLOT
var _scroll: ScrollContainer
var _cards: GridContainer
var _refresh_button: Button
var _status: Label
var _labels: Dictionary[String, Label] = {}


func _ready() -> void:
	add_theme_stylebox_override("panel", _box(Color("242927"), Color("444c43"), 0))
	var margin := MarginContainer.new()
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	add_child(margin)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	margin.add_child(body)
	_build_header(body)
	_scroll = ScrollContainer.new()
	_scroll.name = "SnapshotScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_scroll)
	_cards = GridContainer.new()
	_cards.name = "SnapshotCards"
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("h_separation", 10)
	_cards.add_theme_constant_override("v_separation", 10)
	_scroll.add_child(_cards)
	_card("Clock", "Календарь и операция")
	_card("Treasury", "Центральная казна и резерв")
	_card("Holdings", "Владения и местные склады")
	_card("Armies", "Армии и состояние людей")
	_card("Outcome", "Последняя подтверждённая квитанция")
	resized.connect(_responsive)
	_responsive()
	_refresh()


func _build_header(body: VBoxContainer) -> void:
	var title := _text("Black Day · стратегическая кампания", GOLD, 24)
	body.add_child(title)
	body.add_child(_text("Только разработка · подписанный QA-снимок, не канон", MUTED, 15))
	_refresh_button = Button.new()
	_refresh_button.name = "RefreshSnapshot"
	_refresh_button.text = "Обновить снимок"
	_refresh_button.custom_minimum_size.y = 48
	_refresh_button.pressed.connect(_refresh)
	body.add_child(_refresh_button)
	_status = _text("", MUTED, 15)
	_status.name = "SnapshotStatus"
	body.add_child(_status)


func _responsive() -> void:
	_cards.columns = 2 if size.x >= BREAKPOINT else 1


func _card(id: String, caption: String) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _box(Color("333a35"), Color("51594e"), 7))
	_cards.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	card.add_child(content)
	content.add_child(_text(caption, GOLD, 17))
	var label := _text("", PAPER, 16)
	label.name = id
	content.add_child(label)
	_labels[id] = label


static func _box(background: Color, outline: Color, rounded: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = outline
	style.set_border_width_all(1)
	style.set_corner_radius_all(rounded)
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 12)
	return style


static func _text(value: String, color: Color, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _refresh() -> void:
	var snapshot := StoryCampaignCheckpoint.load_strategic_slot(run_id, slot_id, Fixture.map())
	if snapshot == null or snapshot.estate == null:
		_status.text = "Нет проверенного v4-снимка: сначала запусти QA-сцену."
		_status.add_theme_color_override("font_color", WARNING)
		for label: Label in _labels.values():
			label.text = "Нет данных."
		return
	_status.text = "Проверенный снимок %s / %s" % [snapshot.run_id, snapshot.slot_id]
	_status.add_theme_color_override("font_color", SUCCESS)
	_labels["Clock"].text = _clock(snapshot)
	_labels["Treasury"].text = _treasury(snapshot)
	_labels["Holdings"].text = _holdings(snapshot)
	_labels["Armies"].text = _armies(snapshot)
	_labels["Outcome"].text = _outcome(snapshot)


static func _clock(snapshot: StoryStrategicSnapshot) -> String:
	var turn := snapshot.turn
	var lines := PackedStringArray(
		[
			"День %d · неделя %d" % [turn.day(), turn.week()],
			"Общая минута: %d" % turn.minute(),
			"Последний учтённый рассвет: день %d" % snapshot.estate.treasury.last_dawn(),
		]
	)
	var pending := snapshot.pending_request()
	if pending != null:
		lines.append("Операция %s · %s" % [pending.operation_id, pending.mission_id])
		lines.append("Армия %s · исходный день %d" % [pending.army_id, pending.day])
		var window := turn.operation_window()
		if not window.is_empty():
			lines.append("Фаза %d · конец: минута %d" % [window["phase"], window["end_minute"]])
		if snapshot.active_request != null:
			lines.append("Подписанное боевое поколение: такт %d" % snapshot.active_tick)
	else:
		lines.append("Нет ожидающей операции.")
	return "\n".join(lines)


static func _treasury(snapshot: StoryStrategicSnapshot) -> String:
	var estate := snapshot.estate
	var lines := PackedStringArray()
	var actors: Dictionary = estate.catalog.write()["actors"]
	var ids := actors.keys()
	ids.sort()
	for actor: String in ids:
		var account := estate.catalog.account_for(actor)
		lines.append("%s: %d золота" % [actor, estate.treasury.balance(account)])
	lines.append("Свободное золото указано без выделенных резервов.")
	var pending := snapshot.pending_request()
	var reserved := {} if pending == null else estate.treasury.reservation(pending.operation_id)
	if reserved.is_empty():
		lines.append("Текущий резерв: нет.")
	else:
		var amounts: Dictionary = reserved["amounts"]
		var accounts: Dictionary = reserved["accounts"]
		lines.append("Текущий резерв %s:" % pending.operation_id)
		lines.append("Золото: %d (%s)" % [amounts.get("gold", 0), accounts.get("gold", "—")])
		lines.append("Порох: %d (%s)" % [amounts.get("powder", 0), accounts.get("powder", "—")])
	return "\n".join(lines)


static func _holdings(snapshot: StoryStrategicSnapshot) -> String:
	var estate := snapshot.estate
	var lines := PackedStringArray()
	for site: String in estate.catalog.sites():
		var definition := estate.catalog.site(site)
		var stock := str(definition["stock"])
		lines.append("%s · %s" % [site, definition["node"]])
		lines.append("  Титул: %s" % estate.holdings.title_of(site))
		lines.append("  Контроль: %s" % estate.holdings.controller_of(site))
		lines.append("  Склад %s: %d пороха" % [stock, estate.treasury.balance(stock, "powder")])
	return "\n".join(lines)


static func _armies(snapshot: StoryStrategicSnapshot) -> String:
	var lines := PackedStringArray()
	var armies: Dictionary = snapshot.turn.write()["armies"]
	var ids := armies.keys()
	ids.sort()
	for army: String in ids:
		var position := snapshot.turn.position(army)
		if position.has("node"):
			lines.append("%s: %s" % [army, position["node"]])
		else:
			lines.append(
				(
					"%s: %s → %s (%d/%d мин)"
					% [
						army,
						position["from"],
						position["to"],
						position["elapsed"],
						position["duration"]
					]
				)
			)
		var roster: StrategicArmyRoster = snapshot.estate.rosters.get(army)
		if roster == null:
			lines.append("  Постоянный состав в фикстуре не задан.")
			continue
		var fit := 0
		var wounded := 0
		var squads := roster.squads()
		for row: Dictionary in squads:
			fit += DataConvert.to_int(row["fit"])
			wounded += (row["wounded"] as Array).size()
		lines.append("  Отрядов: %d · годных: %d · раненых: %d" % [squads.size(), fit, wounded])
		lines.append("  Состояние состава на день %d" % roster.day())
	return "\n".join(lines)


static func _outcome(snapshot: StoryStrategicSnapshot) -> String:
	var receipt := snapshot.receipt
	if receipt == null:
		if snapshot.cancellation != null:
			return (
				"Отменена %s, подтверждённый такт 0." % snapshot.cancellation.request.operation_id
			)
		return "Пока нет подтверждённых исходов."
	var lines := PackedStringArray(
		[
			"%s · %s" % [receipt.request.operation_id, receipt.request.mission_id],
			(
				"Исход: %s · победитель: сторона %d · тактов: %d"
				% [receipt.ending, receipt.winner, receipt.ticks]
			),
		]
	)
	var evidence := receipt.funding_evidence()
	if not evidence.is_empty():
		lines.append(
			(
				"Золото: выделено %d / списано %d / возвращено %d"
				% [evidence["gold_open"], evidence["gold_spent"], evidence["gold_return"]]
			)
		)
		lines.append(
			"Местные боевые начисления (не глобальный доход): %d" % evidence["gold_local_credits"]
		)
		lines.append(
			(
				"Порох: выделено %d / расход %d / уничтожено %d / возвращено %d"
				% [
					evidence["powder_open"],
					evidence["powder_spent"],
					evidence["powder_lost"],
					evidence["powder_return"]
				]
			)
		)
	var exhaustion := _exhaustion(snapshot, receipt)
	if not exhaustion.is_empty():
		lines.append(exhaustion)
	return "\n".join(lines)


## Show the historical, signed exhaustion decision; do not infer it again from today's
## roster, because previously wounded men can recover after the chain already stopped.
static func _exhaustion(snapshot: StoryStrategicSnapshot, receipt: StoryOperationResult) -> String:
	var stop := snapshot.estate.chain_stop
	if stop.get("reason") != "army_exhausted" or stop.get("source") != receipt.request.operation_id:
		return ""
	return (
		"День %d — армия исчерпана: фаза %s не назначена, не было годных бойцов."
		% [stop["day"], stop["mission"]]
	)
