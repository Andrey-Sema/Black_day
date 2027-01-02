extends SceneTree
## Two fresh processes, write on old owner then read on the new owner. Actual
## signed rank-II Salt d2 raid, paid ordinary sapper, exact saved t400 checkpoint.
const Proof = preload("res://src/core/siege_proof.gd")
const SOURCE := "res://tests/sim/fixtures/salt_road_d2_night.json"
const SAVE := "user://raid-old-owner-checkpoint.json"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["--write", "--read"]:
		quit(2)
		return
	var result := _write() if args[0] == "--write" else _read()
	print("RAID_OLD_OWNER ", JSON.stringify(result))
	quit(0 if result.get("status") == "passed" else 1)


# gdlint: disable=max-returns
func _write() -> Dictionary:
	var row := {"mode": "write", "abi": SimRoute._session_version(), "status": "failed"}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(SOURCE), db, false, true)
	if state == null or not state.verified:
		return row
	for i in 2:
		if not state.build(db, "castle").is_empty():
			return row
	var retry := CampaignCodec.encode(state)
	state = CampaignCodec.decode(retry, db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, true):
		return row
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 305130):
		row["reason"] = SiegeRefusal.text()
		return row
	var price := w.supplies.raid_price(&"sapper")
	var hire := RaidHireCommand.create(1, &"sapper", price)
	if price <= 0 or not runner.queue_command(hire):
		return row
	replay.record(hire)
	runner.start(400)
	runner.collect()
	if w.cpp_ticks != 400 or w.supplies.raid_spent() != price or w.cpp_failed:
		return row
	# Developer checkpoint of an actual signed campaign/replay. BattleSave itself
	# is intentionally build-gated; do not bypass that production format.
	var file := FileAccess.open(SAVE, FileAccess.WRITE)
	if file == null:
		return row
	file.store_string(
		JSON.stringify(
			{
				"campaign": CampaignCodec.encode(state),
				"replay": replay.to_json(),
				"proof": Proof.claim(w),
				"tick": w.tick
			}
		)
	)
	file.close()
	row["proof"] = Proof.claim(w)
	row["sha256"] = FileAccess.get_sha256(SAVE)
	row["native_ticks"] = w.cpp_ticks
	row["spent"] = w.supplies.raid_spent()
	row["types"] = runner.live.owner._types
	row["quotes"] = runner.live.owner._quotes
	row["status"] = "passed"
	return row


# gdlint: disable=max-returns
func _read() -> Dictionary:
	var row := {"mode": "read", "abi": SimRoute._session_version(), "status": "failed"}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var saved := DataConvert.parse_json(FileAccess.get_file_as_string(SAVE)) as Dictionary
	if saved.is_empty():
		return row
	var state := CampaignCodec.decode(str(saved["campaign"]), db, true, true)
	if state == null or not state.verified:
		return row
	var replay := Replay.from_json(str(saved["replay"]))
	if replay == null:
		return row
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 305131):
		row["reason"] = SiegeRefusal.text()
		return row
	if not runner.live.restore(
		w,
		DataConvert.to_int(saved["tick"]),
		BattleWitness.taken_orders(replay),
		str(saved["proof"])
	):
		row["reason"] = runner.live.stopped
		return row
	if (
		w.cpp_ticks != 400
		or w.cpp_failed
		or Proof.claim(w) != str(saved["proof"])
		or runner.live.dropped > 0
		or not w.validate().is_empty()
	):
		return row
	row["proof"] = Proof.claim(w)
	row["sha256"] = FileAccess.get_sha256(SAVE)
	row["native_ticks"] = w.cpp_ticks
	row["spent"] = w.supplies.raid_spent()
	row["types"] = runner.live.owner._types
	row["quotes"] = runner.live.owner._quotes
	row["status"] = "passed"
	return row
