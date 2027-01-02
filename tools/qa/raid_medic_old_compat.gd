extends SceneTree
## Same verified current night fixtures before and after optional medic extension.
## Record existing quote/type IDs, actual ordinary hire, exact signed replay proof.
const Proof = preload("res://src/core/siege_proof.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const FIXTURES := "res://tests/sim/fixtures/"
const FILES := [
	"salt_road_d2_night",
	"linden_gate_d2_night",
	"cinder_yard_d2_raid",
	"white_mill_d2_raid_charge",
	"pale_bridge_d2_veteran_raid",
	"pale_bridge_funded_d4_night",
	"bellfoundry_d4_funded_hungry_night"
]
var _generation := 302000


func _initialize() -> void:
	var results: Dictionary = {}
	var failed := 0
	for file: String in FILES:
		for rank: int in [0, 2] if file == "salt_road_d2_night" else [0]:
			for hire: bool in [false, true]:
				var row := _case(file, rank, hire)
				print("OLD_RAID ", JSON.stringify(row))
				var status := str(row.get("status"))
				results[status] = DataConvert.to_int(results.get(status, 0)) + 1
				if (
					status
					not in ["passed", "unverified_fixture", "prep_refused", "admission_refused"]
				):
					failed += 1
	print("OLD_RAID_TOTAL ", JSON.stringify(results))
	quit(0 if failed == 0 else 1)


# gdlint: disable=max-returns
func _case(file: String, rank: int, use_hire: bool) -> Dictionary:
	var row := {"file": file, "rank": rank, "hire": use_hire, "status": "failed"}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(
		FileAccess.get_file_as_string(FIXTURES + file + ".json"), db, false, true
	)
	if state == null or not state.verified or not state.audit().is_empty():
		row["status"] = "unverified_fixture"
		return row
	if rank == 2:
		for i in 2:
			var notice := state.build(db, "castle")
			if not notice.is_empty():
				row["status"] = "prep_refused"
				row["reason"] = notice
				return row
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, true):
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	_generation += 1
	if not runner.begin_defense(state, _generation):
		row["status"] = "admission_refused"
		row["reason"] = SiegeRefusal.text()
		return row
	var owner := runner.live.owner
	var quotes := owner._quotes.duplicate()
	var types := owner._types.duplicate()
	row["new_medic_quote"] = quotes.get(&"medic", -1)
	if quotes.has(&"medic"):
		quotes.erase(&"medic")
		if types[-1] != &"medic":
			return row
		types.resize(types.size() - 1)
	row["old_quotes"] = quotes
	row["old_types"] = types
	row["seed"] = replay.rng_seed
	row["castle_events"] = world.siege.castle_events != null
	row["proof0"] = Proof.claim(world)
	if use_hire:
		var ok := false
		for kind: StringName in [&"sapper", &"pikeman", &"militia"]:
			var quote := world.supplies.raid_price(kind)
			if quote <= 0:
				continue
			var command := RaidHireCommand.create(1, kind, quote)
			if command.validate(world).is_empty() and runner.queue_command(command):
				replay.record(command)
				row["old_hire"] = String(kind)
				row["cost"] = quote
				ok = true
				break
		if not ok:
			row["status"] = "prep_refused"
			row["reason"] = "no ordinary affordable quote"
			return row
	runner.start(720)
	runner.collect()
	row["tick"] = world.tick
	row["native_ticks"] = world.cpp_ticks
	row["dropped"] = runner.live.dropped
	row["spent"] = world.supplies.raid_spent()
	row["proof720"] = Proof.claim(world)
	_generation += 1
	var replay_check := Verify.verify(state, replay, world, _generation)
	row["replay"] = replay_check
	if (
		world.cpp_failed
		or world.cpp_ticks != world.tick
		or runner.live.dropped > 0
		or not replay_check.is_empty()
		or not world.validate().is_empty()
	):
		return row
	if use_hire and world.supplies.raid_spent() != DataConvert.to_int(row["cost"]):
		return row
	row["status"] = "passed"
	return row
