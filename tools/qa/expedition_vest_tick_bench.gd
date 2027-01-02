extends SceneTree
## Headless same-input CPU path study, not a renderer/FPS measurement.
## An ABBA sequence is repeated with both worlds rebuilt from the identical paid proposal.
const Play = preload("res://tools/act1_play.gd")
const Bot = preload("res://tools/act1_assault_bot.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const SCENE := "iron_chapel"
const TICKS := 600
const WARMUP := 80
var _generation := 333400


func _initialize() -> void:
	var reference := {}
	for mode: String in [
		"script", "native", "native", "script", "native", "script", "script", "native"
	]:
		var result := _sample(mode)
		print("VEST_BENCH ", JSON.stringify(result))
		if (
			result.get("status") != "ok"
			or result.get("ticks") != TICKS
			or result.get("samples") != TICKS - WARMUP
			or result.get("native_ticks") != (TICKS if mode == "native" else 0)
		):
			quit(1)
			return
		var signature := {
			"input": result["input"],
			"proof80": result["proof80"],
			"proof600": result["proof600"],
			"unit_range": result["unit_range"]
		}
		if reference.is_empty():
			reference = signature
		elif reference != signature:
			push_error("Compared modes did not produce identical input, proofs and unit range")
			quit(1)
			return
	quit()


# gdlint: disable=max-returns
func _sample(mode: String) -> Dictionary:
	var row := {"mode": mode, "status": "setup_failed"}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := Play.new(db)._story_from_predecessor(SCENE).prepare(db, SCENE)
	if state == null or not state.verified:
		return row
	var id := 0
	for troop: Dictionary in state.roster:
		if troop["kind"] == "captain":
			id = DataConvert.to_int(troop["id"])
			break
	if (
		id <= 0
		or not HeroProgress.equip(state, id, HeroProgress.Gear.VEST, db).is_empty()
		or not CampaignBattle.begin(state, false)
	):
		return row
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	if w.siege == null:
		return row
	row["input"] = replay.to_json().sha256_text()
	row["t0_units"] = w.units.size()
	var runner := SimRunner.new(w, false)
	_generation += 1
	if mode == "native" and not runner.begin_assault(state, _generation):
		row["reason"] = SiegeRefusal.text()
		return row
	var bot := Bot.new(replay)
	var time := PackedInt64Array()
	var jobs := PackedInt64Array()
	var live := PackedInt64Array()
	for t in range(1, TICKS + 1):
		var cmd := bot._engine(w)
		if cmd == null and t == 5:
			cmd = bot._attack(w)
		if cmd != null and not runner.queue_command(cmd):
			row["reason"] = runner.refusal
			return row
		runner.start(1)
		runner.collect()
		if runner.last_tick_count != 1 or w.cpp_failed:
			row["reason"] = "owner stopped at tick %d" % w.tick
			return row
		if t == 80:
			row["proof80"] = _proof(w)
		if t > WARMUP:
			time.append_array(runner.last_ticks_usec)
			jobs.append(runner.last_job_usec)
			live.append(w.units.size())
	row["status"] = "ok"
	row["ticks"] = w.tick
	row["native_ticks"] = w.cpp_ticks
	row["proof600"] = _proof(w)
	live.sort()
	row["unit_range"] = [live[0], live[-1]]
	row["tick_us"] = _quantiles(time)
	row["job_us"] = _quantiles(jobs)
	row["samples"] = time.size()
	return row


static func _proof(w: SimWorld) -> String:
	return Proof.claim(w) if w.cpp_owner != null else Proof._digest(Checked.new().capture(w, 1))


static func _quantiles(values: PackedInt64Array) -> Array[int]:
	values.sort()
	return [
		values[values.size() / 2],
		values[int(values.size() * 0.95)],
		values[int(values.size() * 0.99)]
	]
