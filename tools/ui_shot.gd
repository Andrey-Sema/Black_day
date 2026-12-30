extends SceneTree
## Dev: screenshots of the command bar pages without playing a battle.
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s tools/ui_shot.gd -- \
##       --out=/tmp/ui --locale=ru --tab=army --class=ranged
## Writes <out>_<tab>.png for the chosen tab (army, keep, towers, walls).
## --window=options|doctrines|bindings|credits|music|commanders|market|forge opens that window over
## the bar and writes
## <out>_<window>.png instead; --subtab=N picks the options page, --branch=N the doctrine.

var _out := "/tmp/ui"
var _tab := &"army"
var _class := &"infantry"
var _guide := ""  ## --guide=troops|rules opens the field guide on that tab
var _window := ""
var _subtab := 0
var _hero := 0
var _frames := 0
var _hud: CanvasLayer  ## a BattleHud, loaded once the autoloads exist


func _setup() -> void:
	var locale := "en"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--locale="):
			locale = arg.trim_prefix("--locale=")
		elif arg.begins_with("--tab="):
			_tab = StringName(arg.trim_prefix("--tab="))
		elif arg.begins_with("--guide="):
			_guide = arg.trim_prefix("--guide=")
		elif arg.begins_with("--subtab=") or arg.begins_with("--branch="):
			_subtab = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--window="):
			_window = arg.trim_prefix("--window=")
		elif arg.begins_with("--class="):
			_class = StringName(arg.trim_prefix("--class="))
	UiTheme.install()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 3, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var backdrop := ColorRect.new()
	backdrop.color = Color("3d4a35")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var script: GDScript = load("res://src/ui/battle_hud.gd")
	_hud = script.new()
	root.add_child(_hud)
	_hud.call("build", InputConfig.new())
	TranslationServer.set_locale(locale)
	var campaign: Node = _hud.get("campaign_panel")
	campaign.call("bind", db, state)
	campaign.call("update_state", state, world, "")
	var siege: Node = _hud.get("siege_panel")
	siege.call("bind_scenario", world.siege)
	siege.call("update_scenario", world, [] as Array[SimSquad], true)
	_hud.call("update_tabs", true, true)
	(_hud.get("bar") as Node).call("show_page", _tab)  # before --guide renames the shot
	campaign.call("show_class", _class)
	if not _guide.is_empty():
		var guide: Node = _hud.get("field_guide")
		guide.call("bind", db)
		guide.call("toggle")
		guide.call("show_class", _class)
		(guide.get("_tabs") as TabContainer).current_tab = 1 if _guide == "rules" else 0
		_tab = StringName("guide_" + _guide)
	if not _window.is_empty():
		if _window == "doctrines":
			state.doctrine = {"ledger": 3, "war": 6, "castle": 10, "house": 1}
			state.mana = 14
			(campaign.get("doctrines") as Node).call("refresh", state, db)
		if _window in ["commanders", "market", "forge"]:
			_staff(state, db)
			campaign.call("update_state", state, world, "")
		_open_window(campaign)
		_tab = StringName(_window if _subtab == 0 else "%s_%d" % [_window, _subtab])


## Three captains, a hero, an offer and a store of equipment, for the commanders' windows.
func _staff(state: CampaignState, db: GameDB) -> void:
	state.buildings = {"market": 2, "smithy": 2, "war_school": 1, "barracks": 1}
	state.earn("assault", 20000)
	for squad_id: int in [1, 2, 3]:
		var officer := PlayerCaptain.new()
		officer.id = squad_id
		officer.kind = db.player_captains.entries[squad_id * 3].id
		officer.origin_rank = 2
		officer.squad_id = squad_id if squad_id < 3 else 0
		state.captains.owned[squad_id] = officer
	var gear := state.captains.equipment
	for index in 24:
		var item := PlayerCaptainEquipment.Item.new()
		item.serial = index + 1
		item.kind = db.captain_equipment.entries[(index * 37) % 155].id
		gear.items[item.serial] = item
	for item: PlayerCaptainEquipment.Item in gear.items.values():
		for slot in PlayerCaptainEquipment.SLOTS:
			var kind := PlayerCaptainEquipment.slot_type(slot)
			if (
				item.officer == 0
				and db.captain_equipment.by_id[item.kind].slot == kind
				and gear.equipped(1, slot) == null
			):
				item.officer = 1
				item.slot = slot
	gear.revision += 1
	for row in state.roster:
		if db.get_unit(StringName(str(row["kind"]))).has_tag(&"hero"):
			_hero = DataConvert.to_int(row["id"])


func _open_window(campaign: Node) -> void:
	match _window:
		"options":
			var popup := _hud.get("options_popup") as Node
			popup.call("open")
			(popup.get("_tabs") as TabContainer).current_tab = _subtab
		"music":
			var music := _hud.get("music") as MusicWindow
			var options := GameOptions.new()
			options._path = "user://ui-shot-options.json"
			options.music.add_playlist(tr("Playlist %d") % 1)
			options.music.set_tracks("list:0", ["walls", "woyens", "vaults", "tension"])
			var player := Jukebox.new()
			player.deck.audible = false
			_hud.add_child(player)
			music.bind(player, options)
			player.step(0.1, 0.0)
			music.open()
			var sources: Array[String] = ["score", "all", "battle", "list:0"]
			music.show_source(sources[_subtab])
		"doctrines":
			var doctrines := campaign.get("doctrines") as Node
			doctrines.call("listen", "doctrines", "")
			doctrines.call("_select", _subtab)
		"commanders":
			var window := campaign.get("_captain_window") as Node
			window.call("open")
			if _subtab > 0:  # 1: the first hero, 2: the school
				window.call("_pick", 1 if _subtab == 1 else 3, _hero)
		"market", "forge":
			var gear := (_hud.get("building_popup") as Node).get("_equipment_window") as Node
			gear.call("observe", campaign.get("_state"), campaign.get("_db"))
			gear.call("open_section", 0 if _window == "market" else 1)
		"bindings":
			(_hud.get("bindings") as Node).call("open")
		"credits":
			(_hud.get("credits") as Node).call("open")


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_setup()
	if _frames == 12:
		root.get_texture().get_image().save_png("%s_%s.png" % [_out, _tab])
		return true
	return false
