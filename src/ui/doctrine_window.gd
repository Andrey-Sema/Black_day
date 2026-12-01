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

var _state: CampaignState
var _db: GameDB
var _crystals := Label.new()
var _market := Button.new()
var _ranks: Dictionary[String, Array] = {}
var _study: Dictionary[String, Button] = {}
var _shown: Array = []


func _init() -> void:
	title = "Doctrines"
	size = Vector2i(1180, 640)
	close_requested.connect(hide)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: StringName in [&"margin_left", &"margin_top", &"margin_right", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	add_child(margin)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	margin.add_child(body)
	var top := HBoxContainer.new()
	body.add_child(top)
	_crystals.add_theme_font_size_override("font_size", 18)
	_crystals.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_crystals)
	_market.pressed.connect(func() -> void: requested.emit("stock", "mana"))
	_market.tooltip_text = "Only the market sells mana crystals, a few packs a day."
	top.add_child(_market)
	var about := Label.new()
	about.text = (
		"Crystals come from battles won, bosses, enemy mages and flyers slain, the guild and"
		+ " the market. Ranks are bought one after another and last the whole campaign."
		+ " Ranks marked HARD work only in hard battles."
	)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(about)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 10)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(columns)
	for branch in DoctrineCatalog.BRANCHES:
		columns.add_child(_column(branch))
	hide()


## Opens on the campaign panel's "doctrines" request.
func listen(action: String, _argument: String) -> void:
	if action == "doctrines":
		popup_centered(size)
		_shown = []
		_update()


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


func _column(branch: String) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)
	var heading := Label.new()
	heading.set_meta("branch", branch)
	heading.add_theme_font_size_override("font_size", 17)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(heading)
	var rows: Array[Label] = [heading]
	for i in DoctrineCatalog.RANKS:
		var row := Label.new()
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.custom_minimum_size.x = 210.0
		row.add_theme_font_size_override("font_size", 12)
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		box.add_child(row)
		rows.append(row)
	var study := Button.new()
	study.pressed.connect(func() -> void: requested.emit("doctrine", branch))
	box.add_child(study)
	_ranks[branch] = rows
	_study[branch] = study
	return panel


func _update() -> void:
	if _state == null or _db == null or _db.doctrine == null:
		return
	var signature: Array = [
		_state.mana,
		_state.gold,
		_state.doctrine.duplicate(),
		_state.crystal_buys,
		_state.phase,
		TranslationServer.get_locale()
	]
	if signature == _shown:
		return
	_shown = signature
	var catalog := _db.doctrine
	var rules := _db.rules.doctrine
	title = tr("Doctrines")
	_crystals.text = tr("Mana crystals: %d") % _state.mana
	var price := Doctrine.market_price(_state)
	_market.text = (
		tr("Buy %d crystals (%d gold)") % [rules.market_pack, price]
		if price > 0
		else tr("No crystals at the market")
	)
	_market.disabled = price <= 0 or not _state.can_manage()
	var hard := CampaignEvents.hard(_state)
	for branch in DoctrineCatalog.BRANCHES:
		var rows: Array = _ranks[branch]
		var owned := Doctrine.rank(_state.doctrine, branch)
		(rows[0] as Label).text = (
			"%s · %d/%d"
			% [
				tr(catalog.names[branch] if catalog.names.has(branch) else branch),
				owned,
				DoctrineCatalog.RANKS
			]
		)
		for i in DoctrineCatalog.RANKS:
			var row: Label = rows[i + 1]
			var rank := catalog.rank_of(branch, i)
			if rank == null:
				continue
			var mark := "✔" if i < owned else ("▶" if i == owned else "·")
			var flag := " [%s]" % tr("HARD") if rank.hard else ""
			row.text = (
				"%s %d. %s%s — %s"
				% [mark, i + 1, tr(rank.name), flag, describe(catalog, branch, i)]
			)
			var tint := Color("8fd694") if i < owned else Color.WHITE
			if i > owned:
				tint = Color(0.62, 0.62, 0.62)
			if rank.hard and i < owned and not hard:
				tint = Color("c8b27a")  # bought, but asleep outside hard battles
			row.add_theme_color_override("font_color", tint)
		var cost := Doctrine.next_cost(rules, _state.doctrine, branch)
		var study: Button = _study[branch]
		study.text = (
			tr("Study rank %d · %d crystals") % [owned + 1, cost] if cost > 0 else tr("Complete")
		)
		study.disabled = cost <= 0 or cost > _state.mana or not _state.can_manage()
