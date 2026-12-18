extends "res://tests/sim/defense_scene_case.gd"
## Exercise the same planner and submission hooks used by the rendered scene.
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")
const FIELDS := [
	"type",
	"source_id",
	"source_team",
	"target_id",
	"from",
	"to",
	"amount",
	"ranged",
	"critical",
	"source_z",
	"target_z",
	"projectile_kind",
	"line",
	"plain",
	"priority",
	"wink",
]


func _sweep(native: bool, verb: String, expected: Array[Dictionary]) -> Array[Dictionary]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var runner := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var origin := w.get_squad(10).anchor
	var accepted := scene.replay.commands.size()
	if w.tick == 0:
		runner.start(1)
		runner.collect()
		await _frames(1)
	assert_eq(w.tick, 1)
	var hero := w.get_squad(10)
	var enemy := w.get_squad(13)
	if enemy == null or hero == null:
		fail("Raven initial roster missing")
		scene.queue_free()
		await frames(2)
		return []
	assert_eq(w.supplies.armor, 2)
	assert_eq(hero.def.id, &"captain")
	var ids := PackedInt32Array([10])
	scene.selection.select_ids(ids)
	var planner: BattleOrders = scene.get("_orders")
	var point := (origin + Vector2(-96, 24)).round()
	var attack_point := enemy.anchor
	var cmd: SimCommand
	if verb == "attack":
		# Unknown target and own cohort never get into the journal.
		scene.call("_submit", planner.click(w, ids, point, 10000, false))
		scene.call("_submit", planner.click(w, ids, point, 1, false))
		assert_eq(scene.replay.commands.size(), accepted)
		scene._campaign.notice = ""
		cmd = planner.click(w, ids, enemy.anchor, enemy.id, false)
	elif verb == "attack_move":
		planner.action(w, ids, &"attack_move", false)
		cmd = planner.click(w, ids, point, -1, false)
	else:
		planner.action(w, ids, &"set_rally_point", false)
		planner.click(w, ids, point, -1, false)
		cmd = planner.action(w, ids, &"retreat", false)
	assert_eq(cmd.get_kind(), verb)
	scene.call("_submit", cmd)
	assert_eq(scene.replay.commands.size(), accepted + 1, verb)
	assert_eq(scene._campaign.notice, "", "valid order had no refusal")
	assert_false(scene._campaign.notice == "Order unavailable in this simulation.", verb)
	var gen := 17403
	if native and runner.live != null:
		gen = runner.live.owner._generation
	var rec := Recorder.new()
	var actual: Array[Dictionary] = []
	var gate := w.siege.fortress.gate_index
	var finish := 240 if verb == "attack" else 72
	for t in range(2, finish):
		if t == 45 and verb == "attack":
			scene.call("_submit", SiegeCommand.create(t, A.OPEN_GATE, gate))
			assert_eq(scene.replay.commands.size(), accepted + 2)
		runner.start(1)
		var events := runner.collect()
		if native:
			events.append_array(runner.live.take_display(w))
			assert_true(runner.live.take_display(w).is_empty())
		await _frames(1)
		if w.tick != t or w.cpp_failed:
			fail("%s stalled at tick %d" % [verb, t])
			break
		var effects: Array[Array] = []
		for event in events:
			var fields: Array = []
			for field: String in FIELDS:
				fields.append(event.get(field))
			effects.append(fields)
		var row := runner.live.owner.snapshot() if native else rec.capture(w, gen)
		if native:
			assert_eq(w.cpp_ticks, t)
		if t == 2:
			assert_eq(w.get_squad(10).order_point, attack_point if verb == "attack" else point)
		if native and not expected.is_empty():
			var before: PackedInt64Array = expected[t - 2].snapshot
			if effects != expected[t - 2].effects:
				fail(
					"%s publications t%d: A=%s; B=%s" % [verb, t, expected[t - 2].effects, effects]
				)
				break
			row[1] = before[1]
			if row != before:
				for i in mini(row.size(), before.size()):
					if row[i] != before[i]:
						fail(
							(
								"%s first delta at t%d slot%d: %d vs %d"
								% [verb, t, i, row[i], before[i]]
							)
						)
						break
				if row.size() != before.size():
					fail("%s snapshot length mismatch at t%d" % [verb, t])
				break
		actual.append({"snapshot": row, "effects": effects})
	assert_eq(scene.replay.commands.size(), accepted + (2 if verb == "attack" else 1))
	if verb == "attack":
		assert_true(w.siege.fortress.segments[gate].passable())
	assert_eq(actual.size(), finish - 2)
	if native:
		_verify_replay(w, runner)
	assert_true(w.get_squad(10).anchor.distance_to(origin) > 24.0, "order moves the hero")
	scene.queue_free()
	await frames(2)
	return actual


func _verify_replay(w: SimWorld, runner: SimRunner) -> void:
	scene._save_battle()
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	if save == null:
		fail("missing campaign checkpoint")
		return
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	var replayed := BattleSetup.from_replay(scene.db, save.replay)
	assert_true(save.fast_forward(replayed))
	var reopened := BattleSetup.from_replay(scene.db, save.replay)
	var live := SimRunner.new(reopened, false)
	assert_true(live.begin_defense(scene._campaign.state, runner.live.owner._generation))
	var orders := BattleWitness.taken_orders(save.replay)
	assert_true(live.live.restore(reopened, save.tick, orders, save.checksum))
	assert_eq(reopened.cpp_ticks, w.tick)
	assert_true(live.live.enable_display(reopened))
	assert_true(live.live.take_display(reopened).is_empty())
	assert_eq(reopened.get_squad(10).anchor, w.get_squad(10).anchor)
	assert_eq(replayed.get_squad(10).anchor, w.get_squad(10).anchor)
	assert_eq(replayed.get_squad(10).order, w.get_squad(10).order)
	assert_eq(replayed.get_squad(10).order_target_id, w.get_squad(10).order_target_id)
	assert_eq(runner.live.owner.frame().commands, scene.replay.commands.size())


func test_first_enemy_click_and_courtyard_orders() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for verb: String in ["attack", "attack_move", "retreat"]:
		await _sweep(true, verb, await _sweep(false, verb, []))
