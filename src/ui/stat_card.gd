class_name StatCard
extends PanelContainer
## The card beside a page of tiles: what the hovered choice is and what it does in numbers
## (a squad's health, armour, damage, reach, crit..., a tower's damage and reach, a
## building's effect). Shows the last hovered tile until another one is hovered.

const WIDTH: float = 280.0
## The card keeps this height whatever it shows (a longer text scrolls inside): a card that
## grew under the cursor moved the tiles, the cursor fell on the next tile, the card changed
## back, and the page shook (hovering the catapult tower, a player's report, 0.18.0).
const HEIGHT: float = 150.0
const TRAITS: Array[Array] = [
	[&"brace", "Sets pikes against charges"],
	[&"shield", "Shield: front cover, no crits from the front, arrows -10%"],
	[&"healer", "Tends the wounded of nearby squads"],
	[&"banner", "Banner: nearby squads stand firmer"],
	[&"drum", "Drums: nearby squads stand firmer"],
	[&"sapper", "Repairs walls and digs countermines"],
	[&"saboteur", "Sets enemy engines on fire"],
	[&"gunpowder", "Spends gunpowder"],
	[&"mage", "Ultimate: every 37-49 s a triple volley"],
	[&"hero", "Hero: gains levels and gear"],
	[&"fear", "Frightens nearby enemies"],
	[&"elite", "Elite: hard to crit"],
	[&"armored", "Heavily armoured: arrows -10%"],
	[&"fast", "Fast"],
]

## Traits a support role line (UiHints.SUPPORT_ROLES) already explains.
const ROLE_TAGS: Array[StringName] = [&"healer", &"banner", &"drum", &"sapper", &"saboteur"]

## Rules for the numbers of a support role when [method show_unit] gets no database (the
## field guide's card).
var rules_db: GameDB

## A picture of the described choice (UiIcons) beside its name; hidden when there is none.
var _picture := TextureRect.new()
var _title := Label.new()
var _price := Label.new()
var _kind := Label.new()
var _grid := GridContainer.new()
var _note := Label.new()
var _blocker := Label.new()
var _style := StyleBoxFlat.new()
## What show_unit() last drew: every fortification order asks for the same unit again.
var _unit_key: Array = []


## Built in _init: a card on a page that never enters the tree still owns (and frees) its parts.
func _init() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_style.bg_color = UiTheme.PANEL_FILL
	_style.border_width_left = 4
	_style.set_corner_radius_all(5)
	_style.set_content_margin_all(8)
	add_theme_stylebox_override("panel", _style)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 2)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	var head := HBoxContainer.new()
	body.add_child(head)
	_picture.custom_minimum_size = Vector2(52, 52)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_picture.visible = false
	head.add_child(_picture)
	_title.add_theme_font_size_override("font_size", 18)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.clip_text = true
	head.add_child(_title)
	_price.add_theme_font_size_override("font_size", 18)
	_price.add_theme_color_override("font_color", Color("f0c95a"))
	head.add_child(_price)
	_kind.add_theme_font_size_override("font_size", 14)
	_kind.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_kind)
	_blocker.add_theme_color_override("font_color", Color("e0b45f"))
	_blocker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_blocker.hide()
	body.add_child(_blocker)
	body.add_child(_note)  # what the choice is for comes first: the numbers below may scroll
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 0)
	body.add_child(_grid)
	_note.add_theme_font_size_override("font_size", 14)
	_note.add_theme_color_override("font_color", Color("b9c4cc"))
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## Fills the card: [param rows] are [label, value] pairs shown two per line; [param note]
## says in plain words what the choice is for; [param picture] shows it (UiIcons).
func show_entry(
	title: String,
	price: String,
	kind: StringName,
	subtitle: String,
	rows: Array,
	note: String,
	picture: Texture2D = null
) -> void:
	_unit_key = []
	var accent := UiTiles.color(kind)
	_picture.texture = picture
	_picture.visible = picture != null
	_style.border_color = accent
	_title.text = title
	_price.text = price
	_kind.text = subtitle
	_kind.add_theme_color_override("font_color", accent.lightened(0.35))
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.free()  # plain labels: no deferred work (the card may sit outside the tree)
	for row: Array in rows:
		# Names wrap instead of widening the card: Russian names ("Пробитие брони") made the
		# card 57 px wider than its frame and the tiles beside it shifted.
		var label := _cell(str(row[0]), Color("8fa0ad"))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_grid.add_child(label)
		_grid.add_child(_cell(str(row[1]), Color("eef2f4")))
	_note.text = note
	_note.visible = not note.is_empty()
	show_blocker("")


## A tile can be inspected even when its action is disabled.
func show_blocker(reason: String) -> void:
	var message := tr("Unavailable: %s") % tr(reason) if not reason.is_empty() else ""
	if _blocker.text != message:
		_blocker.text = message
	_blocker.visible = not message.is_empty()


## The squad of [param def] for [param price] gold; with [param db] it also names the
## units that beat it.
func show_unit(def: UnitDef, price: int, db: GameDB = null) -> void:
	var key: Array = [def, price, db, rules_db, TranslationServer.get_locale()]
	if key == _unit_key:
		show_blocker("")
		return
	var kind := UiTiles.troop_class(def)
	var reload := float(def.attack_interval_ticks) / SimWorld.TICK_RATE
	var subtitle := (
		tr("%s · tier %d · %d soldiers")
		% [tr(UiTiles.CLASS_TITLES[kind]), def.tier, def.squad_size]
	)
	var crit := tr("none")
	if def.crit_chance > 0:
		crit = "%d%% ×%s" % [def.crit_chance, String.num(def.crit_mult, 1)]
	var rows: Array = [
		[tr("Health"), str(def.max_hp)],
		[tr("Armor"), str(def.armor)],
		[tr("Damage"), "%d %s" % [def.damage, tr(String(def.damage_type))]],
		[tr("Per second"), String.num(float(def.damage) / reload, 1)],
		[tr("Reach"), "%.0f" % def.attack_range],
		[tr("Reload"), tr("%.1fs") % reload],
		[tr("Crit"), crit],
		[tr("Pierce"), "%d%%" % roundi(def.armor_pierce * 100.0)],
		[
			tr("Speed"),
			(
				"%s px/s"
				% String.num(
					def.march_speed if db == null and def.march_speed > 0.0 else def.speed, 1
				)
			)
		],
		[tr("Morale"), str(def.morale)],
	]
	var note := tr(UiHints.ROLES[kind])
	var role := UiHints.support_role(def, db if db != null else rules_db)
	if not role.is_empty():
		note = role  # each support unit's own job, not the class's list of all five
	var traits := _traits(def, db, not role.is_empty())
	if not traits.is_empty():
		note += "\n" + traits
	var title := UiText.unit(def.id)
	var cost := tr("%d g") % price if price > 0 else ""
	show_entry(title, cost, kind, subtitle, rows, note, UiIcons.unit(def))
	_unit_key = key


func _traits(def: UnitDef, db: GameDB, role_shown := false) -> String:
	var lines: PackedStringArray = []
	var bonuses: PackedStringArray = []
	for tag: StringName in def.bonus_vs:
		bonuses.append("%s ×%s" % [tr(String(tag)), String.num(def.bonus_vs[tag], 2)])
	if not bonuses.is_empty():
		lines.append(tr("Strong against: %s") % ", ".join(bonuses))
	if db != null:
		var names: PackedStringArray = []
		for id: StringName in UnitCounters.threats(db, def).slice(0, 3):
			names.append(UiText.unit(id))
		if not names.is_empty():
			lines.append(tr("Weak against: %s") % ", ".join(names))
	if def.charge_bonus > 0.0:
		lines.append(tr("Charge: damage ×%s") % String.num(1.0 + def.charge_bonus, 2))
	for entry: Array in TRAITS:
		if role_shown and ROLE_TAGS.has(entry[0] as StringName):
			continue  # the role line already says it
		if def.has_tag(entry[0] as StringName) and lines.size() < 3:
			lines.append(tr(str(entry[1])))
	return "\n".join(lines)


static func _cell(text: String, tint: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", tint)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	return label


func show_fortification(profile: SiegeProfile, tower: bool, price: String) -> void:
	var rows: Array = [[tr("Damage"), str(profile.damage)], [tr("Reach"), "%.0f" % profile.reach]]
	if tower:
		rows.append([tr("Reload"), tr("%.1fs") % (float(profile.period) / SimWorld.TICK_RATE)])
		rows.append([tr("Health"), str(profile.hp)])
	if profile.splash > 0.0:
		rows.append([tr("Splash"), "%.0f" % profile.splash])
	if tower and profile.damage > 0:
		rows.append([tr("Armour pierce"), "%d%%" % roundi(profile.pierce * 100.0)])
	if tower and profile.arc > 0.0:
		rows.append([tr("Field of fire"), "%d°" % roundi(profile.arc)])
	if tower:
		rows.append([tr("Stands"), tr("ground or wall") if profile.in_wall else tr("ground only")])
	var hints := UiHints.TOWERS if tower else UiHints.TRAPS
	var hint: String = hints.get(profile.mode, "")
	if tower:
		hint = UiHints.TOWER_ROLES.get(profile.id, hint)
	var picture := UiIcons.tower(profile.id) if tower else UiIcons.trap(profile.mode)
	var kind := &"build" if tower else &"traps"
	var subtitle := tr("Tower") if tower else tr("Trap")
	show_entry(tr(profile.title), price, kind, subtitle, rows, tr(hint), picture)
