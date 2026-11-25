extends SceneTree
## Runs similarly priced sets of squads against representative faction approaches.

const COMPILATIONS: Dictionary[String, Array] = {
	"pikes": [&"pikeman", &"pikeman", &"pikeman", &"archer", &"rondashier", &"sapper"],
	"shots": [&"musketeer", &"arquebusier", &"archer", &"archer", &"archer", &"sapper"],
	"wards": [&"witch_hunter", &"witch_hunter", &"frost_mage", &"pikeman", &"sapper"],
}
const SEEDS: int = 2


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	print("Wins per %d seeds · attackers 3500 gold · common fort" % SEEDS)
	for faction in FactionCatalog.IDS:
		var row: Array[String] = [faction]
		for style: String in COMPILATIONS:
			var total := Vector2i.ZERO
			for seed_id in SEEDS:
				total += _assault(db, faction, style, seed_id)
			row.append("%s %d victories / %d survivors" % [style, total.x, total.y])
		print(" | ".join(PackedStringArray(row)))
	quit()


func _assault(db: GameDB, faction: String, style: String, seed_id: int) -> Vector2i:
	var state := CampaignState.start(db, 30011 + seed_id * 151, 1, 0)
	state.roster.clear()
	for kind: StringName in COMPILATIONS[style]:
		state.reinforce(db.get_unit(kind))
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	(
		settings
		. merge(
			{
				"faction": faction,
				"weather": "clear",
				"terrain": "plain",
				"objective": "hold",
				"boss": false,
				"pressure": 3500,
				"deadline": 142,
			}
		)
	)
	var world := BattleSetup.from_replay(db, replay)
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < world.siege.assault_end:
		world.step()
	return Vector2i(int(world.get_winner() == 0), world.alive_count(0))
