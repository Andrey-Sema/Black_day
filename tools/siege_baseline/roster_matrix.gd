extends SceneTree
## Diagnostic, not a timer. Fresh authored starting state per campaign objective.
## --full: compare every ordered event and raw snapshot through the terminal tick.
## --map=<id>: restrict to one mission. Reject unknown maps and missing libraries.
const Story = preload("res://tests/sim/test_story_assault.gd")
const Commands = preload("res://tests/sim/test_session_campaign.gd")
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GEN := 716


func _init() -> void:
	var db := GameDB.load_default(20)
	var fixture := Story.new()
	fixture.db = db
	var selected := ""
	var full := false
	for option in OS.get_cmdline_user_args():
		if option == "--full":
			full = true
		elif option.begins_with("--map="):
			selected = option.trim_prefix("--map=")
		else:
			quit(2)
			return
	var checked := 0
	var failed := 0
	for id: String in db.story.order:
		if not db.story.is_assault(id) or (not selected.is_empty() and id != selected):
			continue
		var state := fixture._state(id)
		var result := _check(db, state, full)
		result.map = id
		result.seed = state.seed_value
		result.full = full
		print(JSON.stringify(result))
		checked += 1
		if not result.ok:
			failed += 1
	quit(0 if checked > 0 and failed == 0 else 1)


func _check(db: GameDB, state: CampaignState, full: bool) -> Dictionary:
	if not CampaignBattle.begin(state, false):
		return {"ok": false, "reason": "setup"}
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var rec := Recorder.new()
	var owner := SiegeSession.start_expedition(w, GEN)
	if w.front != null or owner == null or rec.capture(w, GEN) != owner.snapshot():
		return {"ok": false, "reason": "bootstrap"}
	var commands := Commands.new()
	var opening := commands._orders(w)
	var events := 0
	for tick in range(1, (w.siege.assault_end if full else 1) + 1):
		if (
			not commands.failures.is_empty()
			or not owner.step(opening if tick == 1 else PackedInt64Array())
		):
			return {"ok": false, "reason": "step", "tick": tick}
		w.step()
		events += w.events.size()
		if rec.capture(w, GEN) != owner.snapshot():
			return {"ok": false, "reason": "state", "tick": tick}
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	var passed := not full
	if full and w.get_winner() != SimWorld.NO_WINNER:
		var receipt: Dictionary = owner._native.call(&"receipt", GEN, w.tick)
		passed = receipt.get("winner") == w.get_winner() and receipt.get("events") == events
	return {"ok": passed, "ticks": w.tick, "winner": w.get_winner(), "events": events}
