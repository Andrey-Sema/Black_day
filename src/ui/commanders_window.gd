class_name CommandersWindow
extends CommandersPage
## The heroes and the captains in one place (0.41.0): everyone as a card with a portrait on the
## left, the chosen one's equipment, squad and training on the right, and the School of War's
## drills under their own card. Opened from the campaign panel and from the School of War.
## Everything asked for goes out as a campaign request (CampaignFlow); nothing is decided here.

enum Kind { NONE, HERO, CAPTAIN, SCHOOL }
const PATHS: Array[Array] = [
	["steady", "Steady", "The hero's own squad never wavers."],
	["inspiring", "Inspiring", "Squads near the hero stand firmer, a legend twice as much."],
]
const LIST_WIDTH: float = 292.0

## The list's cards by "kind id": tests and the guide find them here.
var cards: Dictionary[String, Button] = {}
var _kind: Kind = Kind.NONE
var _columns := BoxContainer.new()
var _list_scroll := ScrollContainer.new()
var _list := BoxContainer.new()
var _page_scroll := ScrollContainer.new()


## Adds the window to [param host] and its button to [param actions].
static func install(host: Control, actions: Control, deliver: Callable) -> CommandersWindow:
	var window := CommandersWindow.new()
	host.add_child(window)
	window.requested.connect(deliver)
	shortcut(actions, window)
	return window


## A button on [param actions] that opens [param window].
static func shortcut(actions: Control, window: CommandersWindow) -> void:
	var button := Button.new()
	button.text = "Heroes and captains"
	button.tooltip_text = "Everyone who leads your squads: equipment, assignment and training."
	button.icon = UiIcons.section(&"heroes")
	button.expand_icon = true
	button.custom_minimum_size = Vector2(190.0, 34.0)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(window.open)
	actions.add_child(button)


func _init() -> void:
	_design = Vector2i(1200, 860)
	super()
	_columns.add_theme_constant_override("separation", 12)
	_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_columns)
	_list_scroll.custom_minimum_size.x = LIST_WIDTH
	_list_scroll.add_child(_list)
	_list.vertical = true
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	_columns.add_child(_list_scroll)
	_page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 10)
	_page_scroll.add_child(_page)
	_columns.add_child(_page_scroll)
	size_changed.connect(_adapt)


func observe(state: CampaignState, db: GameDB) -> void:
	if state != _state:
		hide()
		_kind = Kind.NONE
	_state = state
	_db = db
	if visible:
		_refresh()


func open() -> void:
	if _state == null or _db == null:
		return
	_cache = ""
	_refresh()
	present()
	_adapt()


## Opens on the School of War's drills.
func open_school() -> void:
	_kind = Kind.SCHOOL
	open()


## A narrow screen gets the cards as a strip above the page.
func _adapt() -> void:
	var narrow := compact()
	_columns.vertical = narrow
	_list.vertical = not narrow
	_list_scroll.custom_minimum_size = Vector2(0.0, 92.0) if narrow else Vector2(LIST_WIDTH, 0.0)
	_list_scroll.vertical_scroll_mode = (
		ScrollContainer.SCROLL_MODE_DISABLED if narrow else ScrollContainer.SCROLL_MODE_AUTO
	)
	_list_scroll.horizontal_scroll_mode = (
		ScrollContainer.SCROLL_MODE_AUTO if narrow else ScrollContainer.SCROLL_MODE_DISABLED
	)


func _refresh() -> void:
	if _state == null or _db == null:
		hide()
		return
	_choose_someone()
	var signature := (
		JSON
		. stringify(
			[
				_state.get_instance_id(),
				_state.phase,
				_state.day,
				_state.gold,
				_state.working("war_school"),
				_state.roster,
				_state.captains.write(),
				_state.captains.equipment.revision,
				_kind,
				_chosen,
				_slot,
			]
		)
	)
	if signature == _cache:
		return
	_cache = signature
	_heading.text = tr("Heroes and captains")
	_purse.text = tr("%d g") % _state.gold
	orders.clear()
	cards.clear()
	var at := _page_scroll.scroll_vertical
	empty(_list)
	empty(_page)
	_fill_list()
	match _kind:
		Kind.HERO:
			_hero_page()
		Kind.CAPTAIN:
			_captain_page()
		_:
			_school_page()
	_page_scroll.set_deferred("scroll_vertical", at)


## Keeps the choice while it lives; else the first hero, the first captain, the school.
func _choose_someone() -> void:
	var heroes := _heroes()
	if _kind == Kind.HERO and _hero_row(_chosen).is_empty():
		_kind = Kind.NONE
	if _kind == Kind.CAPTAIN and not _state.captains.owned.has(_chosen):
		_kind = Kind.NONE
	if _kind != Kind.NONE:
		return
	if not _state.captains.owned.is_empty():
		_kind = Kind.CAPTAIN
		_chosen = _state.captains.owned.keys()[0]
	elif not heroes.is_empty():
		_kind = Kind.HERO
		_chosen = DataConvert.to_int(heroes[0]["id"])
	else:
		_kind = Kind.SCHOOL


func _heroes() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for row in _state.roster:
		var id := StringName(str(row["kind"]))
		if _db.has_unit(id) and _db.get_unit(id).has_tag(&"hero"):
			rows.append(row)
	return rows


func _hero_row(id: int) -> Dictionary:
	for row in _heroes():
		if DataConvert.to_int(row["id"]) == id:
			return row
	return {}


# --- the list -------------------------------------------------------------------------------


func _fill_list() -> void:
	for row in _heroes():
		var def := _db.get_unit(StringName(str(row["kind"])))
		var level := HeroProgress.level(DataConvert.to_int(row.get("xp")), _db.rules.progress)
		_list_card(
			Kind.HERO,
			DataConvert.to_int(row["id"]),
			UiIcons.unit(def),
			UiText.unit(def.id),
			tr("Hero · level %d") % level,
			UiTheme.GOLD
		)
	for officer: PlayerCaptain in _state.captains.owned.values():
		var wounded := officer.resting(_state.day)
		var note := tr("Without a squad")
		if wounded:
			note = tr("Wounded")
		elif officer.squad_id != 0:
			note = _squad_name(officer.squad_id)
		_list_card(
			Kind.CAPTAIN,
			officer.id,
			UiIcons.officer(officer.kind, officer.episcopal, wounded),
			_officer_name(officer),
			note,
			UiTheme.DANGER if wounded else UiTheme.INK
		)
	var offers := _state.captains.offers.size()
	_list_card(
		Kind.SCHOOL,
		0,
		UiIcons.building("war_school"),
		tr("School of War"),
		tr("Officers for hire: %d") % offers if offers > 0 else tr("Train squads, find captains"),
		UiTheme.GOOD if offers > 0 else UiTheme.INK
	)


func _list_card(
	kind: Kind, id: int, face: Texture2D, title: String, note: String, tint: Color
) -> void:
	var button := Button.new()
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.button_pressed = kind == _kind and (id == _chosen or kind == Kind.SCHOOL)
	button.custom_minimum_size = Vector2(250.0, 70.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_pick.bind(kind, id))
	_list.add_child(button)
	cards["%d %d" % [kind, id]] = button
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	button.add_child(row)
	picture(row, face, PORTRAIT)
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 1)
	row.add_child(text)
	for line: Label in [words(text, title, tint, 16), words(text, note, UiTheme.MUTED, 13)]:
		line.autowrap_mode = TextServer.AUTOWRAP_OFF
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


func _pick(kind: Kind, id: int) -> void:
	_kind = kind
	_chosen = id
	_page_scroll.scroll_vertical = 0
	_cache = ""
	_refresh()


# --- a hero ---------------------------------------------------------------------------------


func _hero_page() -> void:
	var row := _hero_row(_chosen)
	var def := _db.get_unit(StringName(str(row["kind"])))
	var rules := _db.rules
	var xp := DataConvert.to_int(row.get("xp"))
	var level := HeroProgress.level(xp, rules.progress)
	var side := SideStats.player_type(def, rules.combat.player_speed_percent, true, rules.combat)
	var lines := PackedStringArray(
		[
			(
				tr("Level %d · %d HP · %d attack · %d armor")
				% [level, side.max_hp, side.damage, side.armor]
			),
		]
	)
	var missing := HeroProgress.to_next(xp, rules.progress)
	if missing > 0:
		lines.append(tr("%d experience to the next level") % missing)
	lines.append(tr("Leads their own squad: %d fit") % DataConvert.to_int(row.get("fit")))
	_header(UiIcons.unit(def), UiText.unit(def.id), lines)
	_page.add_child(UiTheme.heading(tr("Equipment")))
	var worn := DataConvert.to_int(row.get("gear"))
	var shelf := _flow()
	var faces: Array[Texture2D] = [
		null,
		EquipmentArt.form("plate", 2),
		EquipmentArt.form("sword", 3),
		EquipmentArt.form("pendant", 3)
	]
	var effects: Array[String] = [
		"",
		tr("Armor +%d") % rules.heroes.vest_armor,
		tr("Attack +%d") % rules.heroes.sword_damage,
		tr("The hero's squads hold firmer."),
	]
	for choice in range(1, HeroProgress.GEAR_NAMES.size()):
		var price := HeroProgress.gear_cost(_db, choice)
		var column := card(shelf, UiTheme.GOLD_DEEP if choice == worn else UiTheme.TRIM)
		(column.get_parent() as Control).custom_minimum_size.x = 196.0
		(column.get_parent() as Control).size_flags_horizontal = Control.SIZE_FILL
		picture(column, faces[choice], Vector2(64.0, 64.0))
		words(column, tr(HeroProgress.GEAR_NAMES[choice]), UiTheme.GOLD, 16)
		words(column, effects[choice], UiTheme.MUTED, 14)
		_order(
			column,
			tr("Equipped") if choice == worn else tr("Buy · %d g") % price,
			"gear",
			"%d %d" % [_chosen, choice],
			choice == worn or not _state.can_manage() or _state.gold < price
		)
	words(_page, tr("A hero wears one piece at a time; a new one replaces it."), UiTheme.MUTED, 14)
	_page.add_child(UiTheme.heading(tr("Veteran hero's path")))
	var taken := HeroProgress.mastery(row)
	if level < rules.heroes.veteran_level:
		words(
			_page,
			tr("The hero chooses a path at level %d.") % rules.heroes.veteran_level,
			UiTheme.MUTED
		)
	var paths := _flow()
	for index in PATHS.size():
		var path := PATHS[index]
		var mine := int(taken) == index + 1
		var column := card(paths, UiTheme.GOLD_DEEP if mine else UiTheme.TRIM)
		(column.get_parent() as Control).custom_minimum_size.x = 260.0
		words(column, tr(str(path[2])), UiTheme.INK, 14)
		_order(
			column,
			tr(str(path[1])) + (" ✓" if mine else ""),
			"mastery",
			"%d %s" % [_chosen, path[0]],
			(
				taken != HeroProgress.Mastery.UNDECIDED
				or level < rules.heroes.veteran_level
				or not _state.can_manage()
			)
		)


# --- the School of War ----------------------------------------------------------------------


func _school_page() -> void:
	var rules := _db.rules.player_captains
	var honor := _state.captains.equipment.honor_rank
	var school := _state.can_manage() and _state.working("war_school")
	var fee := rules.doctrine_gold + rules.doctrine_gold_step * honor
	_header(
		UiIcons.building("war_school"),
		tr("School of War"),
		PackedStringArray(
			[
				(
					tr("A paid drill of a squad can reveal a captain for hire.")
					if _state.working("war_school")
					else tr("Build a School of War to train squads and officers.")
				)
			]
		)
	)
	_order(
		_page,
		tr("Officer's Honor · rank %d/%d · %d g") % [honor, rules.max_doctrine_rank, fee],
		"captain_equipment_honor",
		"",
		not school or honor >= rules.max_doctrine_rank or _state.gold < fee
	)
	_page.add_child(UiTheme.heading(tr("Training squad")))
	var flow := _flow()
	for row: Dictionary in _state.roster:
		if PlayerCaptainRoster.can_lead(_db, row):
			_drill(flow, row, school)


func _drill(flow: Container, row: Dictionary, school: bool) -> void:
	var rules := _db.rules.player_captains
	var id := PlayerCaptain.whole(row["id"])
	var unit := _db.get_unit(StringName(str(row["kind"])))
	var drilled: int = _state.captains.trained.get(id, 0)
	var offer: Dictionary = _state.captains.offers.get(id, {})
	var column := card(flow, UiTheme.GOOD.darkened(0.4) if not offer.is_empty() else UiTheme.TRIM)
	(column.get_parent() as Control).custom_minimum_size.x = 244.0
	(column.get_parent() as Control).size_flags_horizontal = Control.SIZE_FILL
	var top := HBoxContainer.new()
	column.add_child(top)
	if offer.is_empty():
		picture(top, UiIcons.unit(unit), Vector2(44.0, 44.0))
		words(top, "%s #%d" % [UiText.unit(unit.id), id])
		var bps := (
			PlayerCaptainRoster.chance(rules, unit.tier) * 100
			+ (
				_db.rules.captain_equipment.honor_recruit_bps_per_rank
				* _state.captains.equipment.honor_rank
			)
		)
		words(
			column,
			(
				tr("Chance of an officer: %.2f%%")
				% (mini(rules.recruit_max_percent * 100, bps) / 100.0)
			),
			UiTheme.MUTED,
			14
		)
		_order(
			column,
			tr("Train squad · %d g") % rules.training_gold,
			"captain_train",
			str(id),
			not school or _state.gold < rules.training_gold or drilled == _state.day
		)
		return
	var kind := StringName(str(offer["kind"]))
	var episcopal := DataConvert.to_bool(offer["episcopal"])
	var def: PlayerCaptainCatalog.Entry = _db.player_captains.by_id[kind]
	picture(top, UiIcons.officer(kind, episcopal, false), PORTRAIT)
	var title := tr("Bishop · %s") % tr(def.title) if episcopal else tr(def.title)
	words(top, tr("Officer offer: %s · tier %d") % [title, def.tier], UiTheme.GOLD)
	words(column, role_lines(def)[0], UiTheme.MUTED, 14)
	_order(
		column,
		tr("Hire offered officer · %d g") % def.cost,
		"captain_hire",
		str(id),
		not school or _state.gold < def.cost
	)
