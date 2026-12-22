extends SceneTree
## Dev: the big-garrison army controls at a given window size, without a battle: the bottom
## roster (SquadTray) with --squads squads (folded by kind from SquadTray.STACK_FROM) and the
## morning squad picker (UiTiles.fill_roster) opened over it.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1280x720 \
##       -s tools/army_ui_shot.gd -- --out=/tmp/army_ui.png --squads=48 [--unstacked] [--closed]
##       [--locale=ru] (--closed: the picker stays shut)
## Phone: --resolution 844x390 (a landscape phone) with --mobile.

const KINDS: Array[StringName] = [
	&"militia", &"archer", &"pikeman", &"swordsman", &"crossbowman", &"arquebusier", &"sapper"
]

var _out := "/tmp/army_ui.png"
var _squads := 48
var _stacked := true
var _popup := true
var _frames := 0
var _tray: SquadTray
var _picker: OptionButton


func _initialize() -> void:
	var locale := "en"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--squads="):
			_squads = arg.trim_prefix("--squads=").to_int()
		elif arg == "--unstacked":
			_stacked = false
		elif arg == "--closed":
			_popup = false
		elif arg.begins_with("--locale="):
			locale = arg.trim_prefix("--locale=")
	TranslationServer.set_locale(locale)
	UiTheme.install()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	var state := CampaignState.start(db, 3, 1, 0)
	state.roster.clear()
	for index in _squads:
		var kind := KINDS[index % KINDS.size()]
		world.spawn_squad(kind, 0, Vector2(200.0 + index * 40.0, 300.0), Vector2.RIGHT)
		state.reinforce(db.get_unit(kind))
	var backdrop := ColorRect.new()
	backdrop.color = Color("2d3a2a")
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	root.add_child(layer)
	layer.add_child(backdrop)
	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(overlay)
	_picker = OptionButton.new()
	_picker.position = Vector2(16, 16)
	_picker.custom_minimum_size = Vector2(360, 36)
	overlay.add_child(_picker)
	UiTiles.fill_roster(_picker, db, state.roster)
	_tray = SquadTray.new()
	overlay.add_child(_tray)
	_tray.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_tray.offset_left = 12
	_tray.offset_right = -12
	_tray._stack.button_pressed = _stacked
	var selection := Selection.new(0)
	_tray.refresh(world, selection, 0)
	_tray.offset_top = -12 - _tray.get_combined_minimum_size().y
	_tray.offset_bottom = -12


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 5 and _popup:
		_picker.show_popup()
	if _frames < 20:
		return false
	var image := root.get_texture().get_image()
	image.save_png(_out)
	print("saved %s (%dx%d)" % [_out, image.get_width(), image.get_height()])
	return true
