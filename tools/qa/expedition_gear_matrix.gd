extends SceneTree
## Actual authored expeditions, all three challenges and four legal gear choices.
## The predecessor profile is a diagnostic route unlock, not a played-through campaign.
## States use the ordinary preparation/equip APIs and are signed/reopened before launch.
## Distinguish owner refusal at admission from a refused command on a healthy owner.
## Admission refusal is recorded, not an exit failure; compare counts/proofs across versions.
const Play = preload("res://tools/act1_play.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const SCENES := ["ridge_pass", "iron_chapel", "watch_ford", "reed_tower", "oak_barrier"]
const GEARS := [
	HeroProgress.Gear.NONE, HeroProgress.Gear.SWORD, HeroProgress.Gear.VEST, HeroProgress.Gear.SEAL
]
var _generation := 298000


func _initialize() -> void:
	var totals := {}
	var owner_missing := 0
	for scene: String in SCENES:
		for challenge: int in [-1, 0, 1]:
			for gear: int in GEARS:
				var row := _case(scene, challenge, gear)
				print("GEAR_MATRIX ", JSON.stringify(row))
				var status := str(row["status"])
				totals[status] = DataConvert.to_int(totals.get(status, 0)) + 1
				if status not in ["healthy", "admission_refused"]:
					owner_missing += 1
	print("GEAR_MATRIX_TOTAL ", JSON.stringify({"cases": 60, "statuses": totals}))
	quit(int(owner_missing > 0))


# gdlint: disable=max-returns
func _case(scene: String, challenge: int, gear: int) -> Dictionary:
	var row := {
		"scene": scene,
		"challenge": challenge,
		"gear": gear,
		"status": "setup_failed",
		"rally": "not_run",
		"medic": "not_run",
		"replay": "not_run",
		"dropped": 0,
		"tick": 0
	}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
	if state == null or not state.verified:
		return row
	ChallengeLevel.choose(state, challenge)
	var roster_id := 0
	for troop: Dictionary in state.roster:
		if troop["kind"] == "captain":
			roster_id = DataConvert.to_int(troop["id"])
			break
	if roster_id <= 0:
		return row
	if gear != HeroProgress.Gear.NONE:
		var notice := HeroProgress.equip(state, roster_id, gear, db)
		row["purchase"] = notice
		if not notice.is_empty():
			return row
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world == null or world.siege == null:
		return row
	row["seed"] = replay.rng_seed
	row["owner_version"] = SimRoute._session_version()
	var id := DataConvert.to_int(world.supplies.deployment.get(roster_id, -1))
	var hero := world.get_squad(id)
	if hero == null or hero.team != 1 or hero.hero_gear != gear:
		return row
	_generation += 1
	var runner := SimRunner.new(world, false)
	if not runner.begin_assault(state, _generation):
		row["status"] = "admission_refused"
		row["reason"] = SiegeRefusal.text()
		return row
	var machine := world.siege.machines[0]
	var gate := world.siege.fortress.gate_index
	var cmd := AssaultPlayerCommand.order_engine(1, machine.id, gate)
	if not _queue(runner, replay, cmd):
		row["status"] = "expected_engine_order_failed"
		row["reason"] = runner.refusal
		return row
	runner.start(1)
	runner.collect()
	var movement := AttackMoveCommand.create(2, PackedInt32Array([hero.id]), world.siege.keep.point)
	if not _queue(runner, replay, movement):
		row["status"] = "expected_move_failed"
		row["reason"] = runner.refusal
		return row
	runner.start(39)
	runner.collect()
	var rally := HeroCommand.create(41, hero.id)
	row["rally"] = _probe_order(runner, replay, rally)
	var medic := AssaultPlayerCommand.hire(41, &"medic")
	row["medic"] = _probe_order(runner, replay, medic)
	runner.start(40)
	runner.collect()
	row["tick"] = world.tick
	row["dropped"] = runner.live.dropped
	if (
		world.cpp_failed
		or runner.live.dropped > 0
		or world.cpp_ticks != 80
		or not runner.live.stopped.is_empty()
		or not world.validate().is_empty()
	):
		row["status"] = "owner_failed"
		row["reason"] = runner.live.stopped
		return row
	var copy := SimRunner.new(BattleSetup.from_replay(db, replay), false)
	_generation += 1
	if (
		not copy.begin_assault(state, _generation)
		or not copy.live.restore(
			copy.world, 80, BattleWitness.taken_orders(replay), Proof.claim(world)
		)
	):
		row["status"] = "replay_failed"
		return row
	row["replay"] = "exact"
	row["proof"] = Proof.claim(world)
	row["status"] = "healthy"
	return row


static func _probe_order(runner: SimRunner, replay: Replay, cmd: SimCommand) -> String:
	var validation := cmd.validate(runner.world)
	if not validation.is_empty():
		return "legal_precondition: " + validation
	if _queue(runner, replay, cmd):
		return "accepted"
	return "native_refused: " + runner.refusal


static func _queue(runner: SimRunner, replay: Replay, cmd: SimCommand) -> bool:
	if not runner.queue_command(cmd):
		return false
	replay.record(cmd)
	return true
