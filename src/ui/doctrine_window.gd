class_name DoctrineWindow
extends Window
## Doctrines (0.18.0, Doctrine): five branches of ten ranks bought one after another with
## mana crystals. Opened by the campaign panel's "Doctrines" button in the morning or at
## night; the market's crystal packs are bought here too. Purchases go out as campaign
## requests ("doctrine" with the branch, "stock" with "mana").

signal requested(action: String, argument: String)

## What a rank's effect does, by effect key (DoctrineCatalog.EFFECTS).
const EFFECT_TEXT: Dictionary[String, String] = {
	"income": "+%d gold every morning",
	"crystal_percent": "market crystals %d%% cheaper",
	"bounty_percent": "+%d%% kill bounty",
	"upkeep_percent": "upkeep %d%% cheaper",
	"hire_percent": "hiring %d%% cheaper",
	"building_percent": "buildings %d%% cheaper",
	"repair_percent": "repairs %d%% cheaper",
	"fort_percent": "towers and traps %d%% cheaper",
	"reward_percent": "+%d%% battle reward",
	"battle_gold": "+%d gold after every battle won",
	"battle_crystals": "+%d crystals after every battle won",
	"squad_slots": "+%d squad slots",
	"hero_xp": "+%d experience for heroes after a battle",
	"damage": "+%d damage",
	"damage_percent": "+%d%% damage",
	"health": "+%d health",
	"armor": "+%d armour",
	"morale": "+%d morale",
	"crit": "+%d%% critical chance",
	"ranged_aim": "shooters %d%% more accurate",
	"ranged_damage_percent": "shooters +%d%% damage",
	"cavalry_damage_percent": "cavalry +%d%% damage",
	"hero_damage": "heroes +%d%% damage",
	"hero_health": "heroes +%d%% health",
	"hero_armor": "heroes +%d armour",
	"hero_morale": "heroes +%d morale",
	"hero_crit": "heroes +%d%% critical chance",
	"hero_aura": "hero aura +%d morale",
	"hero_cooldown": "hero abilities %d%% faster",
	"hero_cleave": "heroes sweep %d more foes",
	"wall_guard": "walls take %d%% less damage",
	"tower_damage": "towers +%d%% damage",
	"tower_reach": "towers +%d%% range",
	"tower_health": "towers +%d%% health",
	"keep_health": "castle +%d%% health",
	"enemy_budget": "the enemy has %d%% less gold",
	"enemy_damage": "the enemy deals %d%% less damage",
	"enemy_health": "the enemy is %d%% frailer",
	"enemy_aim": "enemy shooters %d%% less accurate",
	"enemy_morale": "enemy morale -%d",
	"camp_tents": "the enemy camp has %d tents fewer",
	"camp_buildings": "the enemy camp has %d buildings fewer",
	"enemy_ladders": "the enemy brings %d ladders fewer",
}

const DESIGN_SIZE := Vector2i(1000, 680)
const COMPACT_WIDTH: int = 720
const GOLD := Color("f3cf8d")
const INK := Color("e4dbcc")
const MUTED := Color("b5b2af")
const CRYSTAL_HELP: String = (
	"Crystals come from battles won, bosses, enemy mages and flyers slain, the guild and"
	+ " the market. Ranks are bought one after another and last the whole campaign."
	+ " Ranks marked HARD work only in hard battles."
)
const ROW_FILL: Array[Color] = [Color("252f32"), Color("332b20"), Color("212328")]
const ROW_TRIM: Array[Color] = [Color("465451"), Color("9c7648"), Color("35363e")]
const RANK_TINT: Array[Color] = [Color("b0d3bb"), GOLD, MUTED]

var _state: CampaignState
var _db: GameDB
var _heading := Label.new()
var _crystals := Label.new()
var _market := Button.new()
var _sidebar := VBoxContainer.new()
var _picker := OptionButton.new()
var _scroll := ScrollContainer.new()
var _branch_heading := Label.new()
var _track := ProgressBar.new()
var _study := Button.new()
var _availability := Label.new()
var _branch_buttons: Array[Button] = []
var _rank_names: Array[Label] = []
var _rank_effects: Array[Label] = []
var _rank_panels: Array[PanelContainer] = []
var _row_styles: Array[StyleBoxFlat] = []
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
	for i in ROW_FILL.size():
		_row_styles.append(_plaque(ROW_FILL[i], ROW_TRIM[i]))
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_stylebox_override("panel", _plaque(Color("181a1f"), Color("765938"), 14))
	add_child(frame)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	frame.add_child(body)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	body.add_child(header)
	_heading.add_theme_font_size_override("font_size", 24)
	_heading.add_theme_color_override("font_color", GOLD)
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_heading)
	var close := Button.new()
	close.text = "×"
	close.tooltip_text = tr("Close (Esc)")
	close.custom_minimum_size = Vector2(46.0, 42.0)
	_style_button(close)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	close.shortcut = Shortcut.new()
	close.shortcut.events = [escape]
	close.pressed.connect(hide)
	header.add_child(close)
	var purse := HFlowContainer.new()
	purse.add_theme_constant_override("h_separation", 14)
	purse.add_theme_constant_override("v_separation", 5)
	body.add_child(purse)
	_crystals.add_theme_font_size_override("font_size", 18)
	_crystals.add_theme_color_override("font_color", GOLD)
	_crystals.mouse_filter = Control.MOUSE_FILTER_PASS
	purse.add_child(_crystals)
	_style_button(_market)
	_market.pressed.connect(func() -> void: requested.emit("stock", "mana"))
	purse.add_child(_market)
	_style_button(_picker)
	_picker.fit_to_longest_item = false
	_picker.item_selected.connect(_select)
	body.add_child(_picker)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(columns)
	_sidebar.custom_minimum_size.x = 205.0
	_sidebar.add_theme_constant_override("separation", 6)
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


## The text of rank [param index] of [param branch]: its name, then its effects.
static func describe(catalog: DoctrineCatalog, branch: String, index: int) -> String:
	var rank := catalog.rank_of(branch, index)
	if rank == null:
		return ""
	var parts: PackedStringArray = []
	for key: String in rank.effects:
		var template: String = EFFECT_TEXT[key] if EFFECT_TEXT.has(key) else key
		parts.append(TranslationServer.translate(template) % rank.effects[key])
	for key: String in rank.texts:
		var name := rank.texts[key]
		if key == "free_squad":
			parts.append(TranslationServer.translate("a free squad: %s") % _unit_name(name))
		else:
			parts.append(TranslationServer.translate("a free building: %s") % _building(name))
	return ", ".join(parts)


static func _unit_name(id: String) -> String:
	return TranslationServer.translate(id.capitalize())


static func _building(id: String) -> String:
	return TranslationServer.translate(id.capitalize())


func _make_navigation() -> void:
	var group := ButtonGroup.new()
	for i in DoctrineCatalog.BRANCHES.size():
		var branch := Button.new()
		branch.alignment = HORIZONTAL_ALIGNMENT_LEFT
		branch.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		branch.toggle_mode = true
		branch.button_group = group
		branch.custom_minimum_size.y = 46.0
		_style_button(branch)
		branch.pressed.connect(_select.bind(i))
		_sidebar.add_child(branch)
		_branch_buttons.append(branch)
		_picker.add_item(DoctrineCatalog.BRANCHES[i])


func _make_detail(columns: HBoxContainer) -> void:
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 7)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(detail)
	_branch_heading.add_theme_font_size_override("font_size", 19)
	_branch_heading.add_theme_color_override("font_color", GOLD)
	_branch_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(_branch_heading)
	_track.custom_minimum_size.y = 8.0
	_track.max_value = DoctrineCatalog.RANKS
	_track.show_percentage = false
	_track.add_theme_stylebox_override("background", _plaque(Color("28262a"), Color("493b30"), 0))
	_track.add_theme_stylebox_override("fill", _plaque(Color("a5753f"), Color("c19057"), 0))
	detail.add_child(_track)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	detail.add_child(_scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	_scroll.add_child(rows)
	for i in DoctrineCatalog.RANKS:
		_make_rank(rows)
	_availability.add_theme_color_override("font_color", MUTED)
	_availability.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(_availability)
	_style_button(_study)
	_study.custom_minimum_size.y = 46.0
	_study.pressed.connect(
		func() -> void: requested.emit("doctrine", DoctrineCatalog.BRANCHES[_selected])
	)
	detail.add_child(_study)


func _make_rank(rows: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	_rank_panels.append(panel)
	rows.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)
	var name_label := Label.new()
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.add_theme_font_size_override("font_size", 16)
	box.add_child(name_label)
	_rank_names.append(name_label)
	var effects := Label.new()
	effects.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	effects.add_theme_color_override("font_color", INK)
	box.add_child(effects)
	_rank_effects.append(effects)


func _select(index: int) -> void:
	_selected = index
	_scroll.scroll_vertical = 0
	_update()
	_reveal_next.call_deferred()


func _reveal_next() -> void:
	if visible and _state != null:
		var branch := DoctrineCatalog.BRANCHES[_selected]
		var next := Doctrine.rank(_state.doctrine, branch)
		_scroll.ensure_control_visible(_rank_panels[mini(next, DoctrineCatalog.RANKS - 1)])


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
	_crystals.tooltip_text = tr(CRYSTAL_HELP)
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


func _update_navigation(catalog: DoctrineCatalog) -> void:
	for i in DoctrineCatalog.BRANCHES.size():
		var branch := DoctrineCatalog.BRANCHES[i]
		var name_text := tr(catalog.names[branch] if catalog.names.has(branch) else branch)
		var owned := Doctrine.rank(_state.doctrine, branch)
		var caption := "%s · %d/%d" % [name_text, owned, DoctrineCatalog.RANKS]
		var button := _branch_buttons[i]
		button.text = caption
		button.tooltip_text = caption
		button.set_pressed_no_signal(i == _selected)
		_picker.set_item_text(i, caption)
	_picker.select(_selected)


func _update_ranks(catalog: DoctrineCatalog, rules: DoctrineRules) -> void:
	var branch := DoctrineCatalog.BRANCHES[_selected]
	var owned := Doctrine.rank(_state.doctrine, branch)
	var hard := CampaignEvents.hard(_state)
	_branch_heading.text = _branch_buttons[_selected].text
	_track.value = owned
	for i in DoctrineCatalog.RANKS:
		var rank := catalog.rank_of(branch, i)
		_rank_panels[i].visible = rank != null
		if rank == null:
			continue
		var status := 0 if i < owned else (1 if i == owned else 2)
		var label := [tr("Studied"), tr("Next rank"), tr("Locked")][status] as String
		var flag := ""
		if rank.hard:
			flag = " · " + (tr("HARD") if hard else tr("Active only in hard battles"))
		_rank_names[i].text = "%s %d · %s%s" % [tr("Rank"), i + 1, tr(rank.name), flag]
		_rank_names[i].add_theme_color_override("font_color", RANK_TINT[status])
		_rank_effects[i].text = "%s — %s" % [label, describe(catalog, branch, i)]
		_rank_panels[i].add_theme_stylebox_override("panel", _row_styles[status])
	var cost := Doctrine.next_cost(rules, _state.doctrine, branch)
	_study.text = (
		tr("Study rank %d · %d crystals") % [owned + 1, cost] if cost > 0 else tr("Complete")
	)
	_study.disabled = cost <= 0 or cost > _state.mana or not _state.can_manage()
	_availability.text = ""
	if cost > 0:
		if not _state.can_manage():
			_availability.text = tr("Study doctrines in the morning or at night.")
		elif cost > _state.mana:
			_availability.text = tr("Missing crystals: %d") % (cost - _state.mana)
	_availability.visible = not _availability.text.is_empty()


static func _plaque(fill: Color, trim: Color, inset: int = 9) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = trim
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = inset
	style.content_margin_right = inset
	style.content_margin_top = inset
	style.content_margin_bottom = inset
	return style


static func _style_button(button: Button) -> void:
	button.add_theme_stylebox_override("normal", _plaque(Color("27282c"), Color("4e443d"), 8))
	button.add_theme_stylebox_override("pressed", _plaque(Color("463524"), Color("ac8253"), 8))
	button.add_theme_stylebox_override("hover", _plaque(Color("373038"), Color("7f6347"), 8))
	button.add_theme_stylebox_override("disabled", _plaque(Color("202126"), Color("35363e"), 8))
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_pressed_color", GOLD)
