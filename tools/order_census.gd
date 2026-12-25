extends SceneTree
## Every plain order to every place, in every castle of Act 1: which ones the C++ owner refuses
## without a reason a player could see (tests/order_census.gd). Exit code 1 when there are any.
## godot --headless --path . -s res://tools/order_census.gd -- [--scene=linden_gate] [--march]
##     [--day=2] [--night]
## --day and --night take a later battle, on a fort with breaches and works on its field.
## --march sends the squads there instead and names those that do not arrive.

const SCENES: PackedStringArray = [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry",
]


func _initialize() -> void:
	var only := ""
	var march := OS.get_cmdline_user_args().has("--march")
	var day := 1
	var night := OS.get_cmdline_user_args().has("--night")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			only = arg.trim_prefix("--scene=")
		elif arg.begins_with("--day="):
			day = arg.trim_prefix("--day=").to_int()
	# Loaded here, not at parse time: the autoloads it needs are registered by now.
	var census: Script = load("res://tests/order_census.gd")
	var bad := 0
	for scene in SCENES:
		if only.is_empty() or only == scene:
			bad += DataConvert.to_int(
				census.call("marches" if march else "survey", scene, day, night)
			)
	quit(1 if bad > 0 else 0)
