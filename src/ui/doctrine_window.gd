class_name DoctrineWindow
extends Window
## Doctrines (0.18.0, Doctrine): five branches of ten ranks bought one after another with
## mana crystals. Opened by the campaign panel's "Doctrines" button in the morning or at
## night; the market's crystal packs are bought here too. Purchases go out as campaign
## requests ("doctrine" with the branch, "stock" with "mana").
## Each branch has an emblem and a colour; its ranks form a path of medallions, studied ones
## filled, the next one ringed, with every effect on a line of its own and the price of the
## ranks still ahead.

signal requested(action: String, argument: String)

const DESIGN_SIZE := Vector2i(1040, 720)
const COMPACT_WIDTH: int = 720
const GOLD := UiTheme.GOLD
const INK := UiTheme.INK
const MUTED := UiTheme.MUTED
const CRYSTAL_HELP: String = (
	"Crystals come from battles won, bosses, enemy mages and flyers slain, the guild and"
	+ " the market. Ranks are bought one after another and last the whole campaign."
	+ " Ranks marked HARD work only in hard battles."
)
const CARD_FILL: Array[Color] = [Color("232a2c"), Color("2f281f"), Color("1b1e23")]
const RANK_TINT: Array[Color] = [Color("dfe8df"), GOLD, Color("8c8984")]

var _state: CampaignState
var _db: GameDB
var _heading := Label.new()
var _crystals := Label.new()
var _crystal_chip := PanelContainer.new()
var _market := Button.new()
var _sidebar := VBoxContainer.new()
var _picker := OptionButton.new()
var _scroll := ScrollContainer.new()
var _emblem := DoctrineGlyph.make(DoctrineGlyph.Kind.EMBLEM, Vector2(72, 72))
var _branch_heading := Label.new()
var _blurb := Label.new()
var _progress := Label.new()
## The ranks of the shown branch as pips.
var _track := DoctrineGlyph.make(DoctrineGlyph.Kind.PIPS, Vector2(0, 10))
var _study := Button.new()
var _availability := Label.new()
var _branch_buttons: Array[Button] = []
var _branch_names: Array[Label] = []
var _branch_counts: Array[Label] = []
var _branch_pips: Array[DoctrineGlyph] = []
var _medals: Array[DoctrineGlyph] = []
var _rank_names: Array[Label] = []
var _rank_effects: Array[Label] = []
var _rank_chips: Array[Label] = []
var _rank_costs: Array[Label] = []
var _rank_prices: Array[Control] = []
var _rank_panels: Array[Control] = []
var _rank_cards: Array[PanelContainer] = []
var _selected: int = 0
var _shown: Array = []


func _init() -> void:
	title = "Doctrines"
	size = DESIGN_SIZE
	unresizable = true
	transient = true
	borderless = true
	close_requested.connect(hide)
	size_changed.connect(_adapt)
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var plate := UiTheme.plate(Color("15181d"), Color("8a6c48"), 16.0, 10)
	plate.border_width_top = 2
	frame.add_theme_stylebox_override("panel", plate)
	add_child(frame)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	frame.add_child(body)
	_make_header(body)
	_style_button(_picker)
	_picker.fit_to_longest_item = false
	_picker.item_selected.connect(_select)
	body.add_child(_picker)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(columns)
	_sidebar.custom_minimum_size.x = 258.0
	_sidebar.add_theme_constant_override("separation", 8)
	columns.add_child(_sidebar)
	_make_navigation()
	_make_detail(columns)
	hide()


func _ready() -> void:
	get_parent().get_viewport().size_changed.connect(_fit_if_visible)


## Opens on the campaign panel's "doctrines" request.
func listen(action: String, _argument: String) -> void:
	if action != "doctrines" or not is_inside_tree():
		return
	_shown = []
	_update()
	var fit := _geometry()
	position = fit.position
	size = fit.size
	show()
	_adapt()
	_reveal_next.call_deferred()


## Keeps the window in step with [param state] (cheap when nothing changed or it is hidden).
func refresh(state: CampaignState, db: GameDB) -> void:
	_state = state
	_db = db
	if visible:
		_update()


func _make_header(body: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	body.add_child(header)
	_heading.add_theme_font_size_override("font_size", 28)
	_heading.add_theme_color_override("font_color", GOLD)
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_heading)
	var chip_style := UiTheme.plate(Color("101a24"), Color("4f7fa6"), 0.0, 14)
	chip_style.content_margin_left = 8.0
	chip_style.content_margin_right = 14.0
	chip_style.content_margin_top = 4.0
	chip_style.content_margin_bottom = 4.0
	_crystal_chip.add_theme_stylebox_override("panel", chip_style)
	_crystal_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_crystal_chip.mouse_filter = Control.MOUSE_FILTER_PASS
	header.add_child(_crystal_chip)
	var chip_line := HBoxContainer.new()
	chip_line.add_theme_constant_override("separation", 6)
	chip_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crystal_chip.add_child(chip_line)
	chip_line.add_child(DoctrineGlyph.make(DoctrineGlyph.Kind.CRYSTAL, Vector2(22, 22)))
	_crystals.add_theme_font_size_override("font_size", 18)
	_crystals.add_theme_color_override("font_color", Color("cdeaff"))
	_crystals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_line.add_child(_crystals)
	_style_button(_market)
	_market.custom_minimum_size.y = 40.0
	_market.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_market.pressed.connect(func() -> void: requested.emit("stock", "mana"))
	header.add_child(_market)
	var close := Button.new()
	close.text = "×"
	close.tooltip_text = tr("Close (Esc)")
	close.custom_minimum_size = Vector2(44.0, 40.0)
	close.add_theme_font_size_override("font_size", 22)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_button(close)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	close.shortcut = Shortcut.new()
	close.shortcut.events = [escape]
	close.pressed.connect(hide)
	header.add_child(close)
	var rule := TextureRect.new()
	rule.texture = UiTheme.fade_line()
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	rule.custom_minimum_size.y = 2.0
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(rule)


func _make_navigation() -> void:
	var group := ButtonGroup.new()
	for i in DoctrineCatalog.BRANCHES.size():
		var id := DoctrineCatalog.BRANCHES[i]
		var accent := DoctrineGlyph.tint(id)
		var branch := Button.new()
		branch.toggle_mode = true
		branch.button_group = group
		branch.custom_minimum_size.y = 66.0
		branch.clip_contents = true
		_style_button(branch)
		branch.add_theme_stylebox_override("pressed", _plaque(accent.darkened(0.72), accent, 8))
		branch.add_theme_stylebox_override(
			"hover_pressed", _plaque(accent.darkened(0.65), accent.lightened(0.2), 8)
		)
		branch.pressed.connect(_select.bind(i))
		_sidebar.add_child(branch)
		_branch_buttons.append(branch)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		branch.add_child(line)
		line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		line.offset_left = 9.0
		line.offset_right = -10.0
		var emblem := DoctrineGlyph.make(DoctrineGlyph.Kind.EMBLEM, Vector2(42, 42))
		emblem.branch = id
		emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(emblem)
		var words := VBoxContainer.new()
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.add_theme_constant_override("separation", 5)
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(words)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(top)
		var name_label := Label.new()
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.add_theme_font_size_override("font_size", 15)
		top.add_child(name_label)
		_branch_names.append(name_label)
		var count := Label.new()
		count.add_theme_font_size_override("font_size", 13)
		count.add_theme_color_override("font_color", accent)
		top.add_child(count)
		_branch_counts.append(count)
		var pips := DoctrineGlyph.make(DoctrineGlyph.Kind.PIPS, Vector2(0, 7))
		pips.branch = id
		words.add_child(pips)
		_branch_pips.append(pips)
		_picker.add_item(id)


func _make_detail(columns: HBoxContainer) -> void:
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 10)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(detail)
	var banner := PanelContainer.new()
	var banner_style := UiTheme.plate(Color("1c2026"), Color("3a3630"), 12.0, 8)
	banner.add_theme_stylebox_override("panel", banner_style)
	detail.add_child(banner)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	banner.add_child(top)
	_emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_emblem)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 4)
	top.add_child(words)
	var title_line := HBoxContainer.new()
	words.add_child(title_line)
	_branch_heading.add_theme_font_size_override("font_size", 22)
	_branch_heading.add_theme_color_override("font_color", GOLD)
	_branch_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_branch_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_line.add_child(_branch_heading)
	_progress.add_theme_color_override("font_color", MUTED)
	_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_line.add_child(_progress)
	_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_blurb.add_theme_color_override("font_color", Color("c9c2b6"))
	_blurb.add_theme_font_size_override("font_size", 14)
	words.add_child(_blurb)
	_track.custom_minimum_size.y = 10.0
	words.add_child(_track)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	detail.add_child(_scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 0)
	_scroll.add_child(rows)
	for i in DoctrineCatalog.RANKS:
		_make_rank(rows, i)
	_availability.add_theme_color_override("font_color", Color("d9a07a"))
	_availability.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_availability.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.add_child(_availability)
	_study.custom_minimum_size.y = 50.0
	_study.add_theme_font_size_override("font_size", 18)
	UiTheme.primary(_study)
	_study.pressed.connect(
		func() -> void: requested.emit("doctrine", DoctrineCatalog.BRANCHES[_selected])
	)
	detail.add_child(_study)


func _make_rank(rows: VBoxContainer, index: int) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	rows.add_child(line)
	_rank_panels.append(line)
	var medal := DoctrineGlyph.make(DoctrineGlyph.Kind.MEDAL, Vector2(46, 0))
	medal.size_flags_vertical = Control.SIZE_FILL
	medal.value = index + 1
	medal.link_up = index > 0
	medal.link_down = index < DoctrineCatalog.RANKS - 1
	line.add_child(medal)
	_medals.append(medal)
	var holder := MarginContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_theme_constant_override("margin_top", 4)
	holder.add_theme_constant_override("margin_bottom", 4)
	holder.add_theme_constant_override("margin_right", 6)
	line.add_child(holder)
	var card := PanelContainer.new()
	holder.add_child(card)
	_rank_cards.append(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	box.add_child(top)
	var name_label := Label.new()
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 17)
	top.add_child(name_label)
	_rank_names.append(name_label)
	var chip := Label.new()
	chip.add_theme_font_size_override("font_size", 12)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(chip)
	_rank_chips.append(chip)
	var price := HBoxContainer.new()
	price.add_theme_constant_override("separation", 3)
	price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	price.tooltip_text = "Price in mana crystals"
	top.add_child(price)
	_rank_prices.append(price)
	var cost := Label.new()
	cost.add_theme_font_size_override("font_size", 15)
	cost.add_theme_color_override("font_color", Color("b5dcf7"))
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	price.add_child(cost)
	_rank_costs.append(cost)
	price.add_child(DoctrineGlyph.make(DoctrineGlyph.Kind.CRYSTAL, Vector2(15, 17)))
	var effects := Label.new()
	effects.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	effects.add_theme_color_override("font_color", INK)
	effects.add_theme_font_size_override("font_size", 15)
	box.add_child(effects)
	_rank_effects.append(effects)


func _select(index: int) -> void:
	_selected = index
	_scroll.scroll_vertical = 0
	_update()
	_reveal_next.call_deferred()


func _reveal_next() -> void:
	if visible and is_inside_tree() and not get_tree().process_frame.is_connected(_scroll_to_next):
		get_tree().process_frame.connect(_scroll_to_next, CONNECT_ONE_SHOT)


## Puts the next rank near the top of the list once the rows are laid out.
func _scroll_to_next() -> void:
	if not visible or _state == null:
		return
	var branch := DoctrineCatalog.BRANCHES[_selected]
	var next := mini(Doctrine.rank(_state.doctrine, branch), DoctrineCatalog.RANKS - 1)
	var previous := maxi(0, next - 1)  # the last studied rank stays in sight above it
	_scroll.scroll_vertical = maxi(0, int(_rank_panels[previous].position.y))


func _fit_if_visible() -> void:
	if visible:
		var fit := _geometry()
		size = fit.size
		position = fit.position


## Embedded coordinates are relative to the host viewport; native windows use the screen.
func _geometry() -> Rect2i:
	var host := get_parent().get_viewport()
	var room := host.get_visible_rect().size
	var target := DESIGN_SIZE.min(Vector2i(room * 0.94)).max(Vector2i.ONE)
	var point := Vector2i((room - Vector2(target)) * 0.5)
	if not host.gui_embed_subwindows:
		var host_window := get_parent().get_window()
		if host_window != null:
			point += host_window.position
	return Rect2i(point, target)


func _adapt() -> void:
	var compact := size.x < COMPACT_WIDTH
	_sidebar.visible = not compact
	_picker.visible = compact
	_emblem.visible = not compact
	_blurb.visible = size.y >= 520


func _update() -> void:
	if _state == null or _db == null or _db.doctrine == null:
		return
	var signature: Array = [
		_state.mana,
		_state.gold,
		_state.doctrine.duplicate(),
		_state.crystal_buys,
		_state.phase,
		_state.building_count("market"),
		_state.working("market"),
		CampaignEvents.hard(_state),
		_selected,
		TranslationServer.get_locale(),
	]
	if signature == _shown:
		return
	_shown = signature
	var catalog := _db.doctrine
	var rules := _db.rules.doctrine
	title = tr("Doctrines")
	_heading.text = title
	_crystals.text = tr("Mana crystals: %d") % _state.mana
	_crystal_chip.tooltip_text = tr(CRYSTAL_HELP)
	_market.tooltip_text = tr("Only the market sells mana crystals, a few packs a day.")
	var price := Doctrine.market_price(_state)
	_market.text = (
		tr("Buy %d crystals (%d gold)") % [rules.market_pack, price]
		if price > 0
		else tr("No crystals at the market")
	)
	_market.disabled = (
		price <= 0
		or price > _state.gold
		or not _state.can_manage()
		or _state.mana >= rules.crystal_cap
	)
	if price > _state.gold:
		_market.tooltip_text = tr("Not enough gold.")
	elif _state.mana >= rules.crystal_cap:
		_market.tooltip_text = tr("Storage is full.")
	_update_navigation(catalog)
	_update_ranks(catalog, rules)


func _blurb_of(branch: String) -> String:
	return DoctrineText.blurb(branch)


func _branch_name(catalog: DoctrineCatalog, branch: String) -> String:
	return tr(catalog.names[branch] if catalog.names.has(branch) else branch)


func _update_navigation(catalog: DoctrineCatalog) -> void:
	for i in DoctrineCatalog.BRANCHES.size():
		var branch := DoctrineCatalog.BRANCHES[i]
		var name_text := _branch_name(catalog, branch)
		var owned := Doctrine.rank(_state.doctrine, branch)
		var caption := "%s · %d/%d" % [name_text, owned, DoctrineCatalog.RANKS]
		var button := _branch_buttons[i]
		button.tooltip_text = "%s\n%s" % [caption, _blurb_of(branch)]
		button.set_pressed_no_signal(i == _selected)
		_branch_names[i].text = name_text
		_branch_names[i].add_theme_color_override(
			"font_color", GOLD if i == _selected else UiTheme.INK
		)
		_branch_counts[i].text = "%d/%d" % [owned, DoctrineCatalog.RANKS]
		_branch_pips[i].value = owned
		_picker.set_item_text(i, caption)
	_picker.select(_selected)


func _update_ranks(catalog: DoctrineCatalog, rules: DoctrineRules) -> void:
	var branch := DoctrineCatalog.BRANCHES[_selected]
	var accent := DoctrineGlyph.tint(branch)
	var owned := Doctrine.rank(_state.doctrine, branch)
	var hard := CampaignEvents.hard(_state)
	_emblem.branch = branch
	_branch_heading.text = _branch_name(catalog, branch)
	_blurb.text = _blurb_of(branch)
	_progress.text = tr("Ranks: %d/%d") % [owned, DoctrineCatalog.RANKS]
	_track.branch = branch
	_track.value = owned
	for i in DoctrineCatalog.RANKS:
		var rank := catalog.rank_of(branch, i)
		_rank_panels[i].visible = rank != null
		if rank == null:
			continue
		var status := 0 if i < owned else (1 if i == owned else 2)
		_medals[i].branch = branch
		_medals[i].status = status as DoctrineGlyph.Status
		_rank_names[i].text = tr(rank.name)
		_rank_names[i].add_theme_color_override("font_color", RANK_TINT[status])
		var lines := DoctrineText.effect_lines(catalog, branch, i)
		_rank_effects[i].text = "• " + "\n• ".join(lines)
		_rank_effects[i].add_theme_color_override(
			"font_color", INK if status < 2 else Color("9b968e")
		)
		_rank_cards[i].add_theme_stylebox_override("panel", _card_style(status, accent))
		_chip(_rank_chips[i], status, rank.hard, hard)
		var price := rules.rank_cost[i] if i < rules.rank_cost.size() else 0
		_rank_prices[i].visible = status != 0 and price > 0
		_rank_costs[i].text = str(price)
	var cost := Doctrine.next_cost(rules, _state.doctrine, branch)
	_study.text = (
		tr("Study rank %d · %d crystals") % [owned + 1, cost] if cost > 0 else tr("Branch complete")
	)
	_study.disabled = cost <= 0 or cost > _state.mana or not _state.can_manage()
	_availability.text = ""
	if cost > 0:
		if not _state.can_manage():
			_availability.text = tr("Study doctrines in the morning or at night.")
		elif cost > _state.mana:
			_availability.text = tr("Missing crystals: %d") % (cost - _state.mana)
	_availability.visible = not _availability.text.is_empty()


## The status chip of a rank: studied, next, or a HARD mark when it only works in hard battles.
func _chip(chip: Label, status: int, hard_rank: bool, hard_now: bool) -> void:
	var text := [tr("Studied"), tr("Next rank"), ""][status] as String
	var color := [UiTheme.GOOD, GOLD, MUTED][status] as Color
	if hard_rank:
		var flag := tr("HARD") if hard_now else tr("Active only in hard battles")
		text = flag if text.is_empty() else "%s · %s" % [text, flag]
		if status == 2 or not hard_now:
			color = Color("e08a78")
	chip.text = text
	chip.visible = not text.is_empty()
	chip.add_theme_color_override("font_color", color)
	var style := UiTheme.plate(Color(color, 0.12), Color(color, 0.45), 0.0, 10)
	style.content_margin_left = 9.0
	style.content_margin_right = 9.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	chip.add_theme_stylebox_override("normal", style)


static func _card_style(status: int, accent: Color) -> StyleBoxFlat:
	var trim := [accent.darkened(0.35), accent, Color("2e3036")][status] as Color
	var style := UiTheme.plate(CARD_FILL[status], trim, 0.0, 7, 2 if status == 1 else 1)
	style.content_margin_left = 14.0
	style.content_margin_right = 12.0
	style.content_margin_top = 9.0
	style.content_margin_bottom = 10.0
	if status == 1:
		style.shadow_color = Color(accent, 0.18)
		style.shadow_size = 8
	return style


static func _plaque(fill: Color, trim: Color, inset: int = 9) -> StyleBoxFlat:
	return UiTheme.plate(fill, trim, float(inset), 7)


static func _style_button(button: Button) -> void:
	button.add_theme_stylebox_override(
		"normal", UiTheme.key_plate(Color("23262c"), Color("4e443d"))
	)
	button.add_theme_stylebox_override(
		"pressed", UiTheme.key_plate(Color("463524"), Color("ac8253"))
	)
	button.add_theme_stylebox_override("hover", UiTheme.key_plate(Color("31323a"), Color("7f6347")))
	button.add_theme_stylebox_override(
		"disabled", UiTheme.key_plate(Color("1d1f24"), Color("35363e"))
	)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_pressed_color", GOLD)
