extends SceneTree
## Wide sweep of tests/order_monkey.gd: random orders in every scene of Act 1, each battle
## loaded back from its own orders. Exit code 1 when an order stopped the C++ owner, a battle
## did not start or a load differs.
## godot --headless --path . -s res://tools/order_monkey.gd -- [--from=0] [--to=12] [--ticks=1200]

const SCENES: PackedStringArray = [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry",
	# Expeditions: the player storms.
	"ridge_pass",
	"iron_chapel",
	"watch_ford",
	"reed_tower",
	"oak_barrier",
]
const CROWDS: PackedInt32Array = [0, 300, 0, 600]


func _initialize() -> void:
	var values := {"from": 0, "to": 12, "ticks": 1200}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=")
		if pair.size() == 2 and values.has(pair[0]):
			values[pair[0]] = pair[1].to_int()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bad := 0
	for seed_value in range(DataConvert.to_int(values["from"]), DataConvert.to_int(values["to"])):
		var scene := SCENES[seed_value % SCENES.size()]
		var monkey := OrderMonkey.new()
		if not monkey.open(db, scene, seed_value, CROWDS[seed_value % CROWDS.size()]):
			print("seed %3d %s has no battle: %s" % [seed_value, scene, SiegeRefusal.text()])
			bad += 1
			continue
		var problem := monkey.play(DataConvert.to_int(values["ticks"]))
		if problem.is_empty() and monkey.runner.live.winner == SimWorld.NO_WINNER:
			problem = "" if monkey.reloads(db) else "the saved battle does not load back"
		if not problem.is_empty():
			bad += 1
		var row := [seed_value, scene, monkey.world.tick, monkey.taken.size(), monkey.given]
		row.append(monkey.world.checksum())
		print(
			"seed %3d %s tick %d orders %d of %d checksum %d " % row, problem if problem else "ok"
		)
	quit(1 if bad > 0 else 0)
