extends SceneTree
## Dev: screenshots of the command bar pages without playing a battle.
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s tools/ui_shot.gd -- \
##       --out=/tmp/ui --locale=ru --tab=army --class=ranged
## Writes <out>_<tab>.png for the chosen tab (army, keep, towers, walls).

var _out := "/tmp/ui"
var _tab := &"army"
var _class := &"infantry"
var _guide := ""  ## --guide=troops|rules opens the field guide on that tab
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
		elif arg.begins_with("--class="):
			_class = StringName(arg.trim_prefix("--class="))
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


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_setup()
	if _frames == 8:
		root.get_texture().get_image().save_png("%s_%s.png" % [_out, _tab])
		return true
	return false
