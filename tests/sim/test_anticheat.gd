extends TestCase
## Anti-cheat (docs/ANTICHEAT.md): currencies hidden from memory editors (GuardedInt), battles
## re-played to check their outcome (BattleWitness) and old saves put back (SaveJournal).

const SAVE: String = "user://test-anticheat-save.json"
const JOURNAL: String = "user://test-anticheat-journal.json"
const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var db := GameDB.load_default(SimWorld.TICK_RATE)
var sandbox: Node


func test_a_guarded_number_is_not_in_memory_as_is_and_notices_edits() -> void:
	var guard := GuardedInt.new(500)
	assert_eq(guard.value(), 500)
	var stored: Array[int] = []
	for amount: int in [320, 320, 320]:
		guard.store(amount)
		assert_eq(guard.value(), amount)
		var masked := DataConvert.to_int(guard.get("_masked"))
		assert_true(masked != amount and DataConvert.to_int(guard.get("_check")) != amount)
		stored.append(masked)
	assert_true(stored[0] != stored[1] and stored[1] != stored[2], "the same sum moves")
	assert_false(guard.tampered)
	var masked_now: int = guard.get("_masked")
	guard.set("_masked", masked_now ^ 64)  # a memory editor
	guard.value()
	assert_true(guard.tampered)


func test_campaign_currencies_are_guarded_and_an_edit_unverifies_the_campaign() -> void:
	var state := CampaignState.start(db, 7, 1, 0)
	state.mana += 3
	state.powder -= 1
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_eq(copy.gold, state.gold)
	assert_eq(copy.mana, state.mana)
	assert_eq(copy.powder, state.powder)
	assert_true(state.check_integrity())
	for field: String in ["_gold", "_mana", "_powder"]:
		var fresh := CampaignState.start(db, 7, 1, 0)
		var guard: GuardedInt = fresh.get(field)
		# Read the raw int: DataConvert.to_int goes through a float and rounds a 64-bit
		# check, so the "+1" sometimes landed back on the original and nothing was edited.
		var check: int = guard.get("_check")
		guard.set("_check", check ^ 1)
		assert_false(fresh.check_integrity(), field + ": an edit in memory is noticed")
	var camp := EndlessCamp.new(db.rules.director, db.rules.economy)
	camp.gold += 25
	assert_eq(
		camp.gold, mini(db.rules.director.endless_start_gold, db.rules.economy.gold_limit) + 25
	)


func test_the_witness_confirms_an_honest_battle_with_late_and_refused_orders() -> void:
	var battle := _battle(BattleSetup.commander_replay(23, 1, 0), 900, -1)
	var witness := BattleWitness.new(db, battle[1] as Replay, battle[0] as SimWorld)
	witness.start(false)
	assert_true(witness.done())
	assert_eq(witness.verdict, BattleWitness.Verdict.HONEST)
	assert_eq(witness.world.checksum(), (battle[0] as SimWorld).checksum())


func test_the_witness_catches_a_memory_edit_in_the_middle_of_a_battle() -> void:
	var battle := _battle(BattleSetup.commander_replay(23, 1, 0), 900, 400)
	var witness := BattleWitness.new(db, battle[1] as Replay, battle[0] as SimWorld)
	witness.start(false)
	assert_eq(witness.verdict, BattleWitness.Verdict.FORGED)
	var won := _battle(BattleSetup.commander_replay(23, 1, 0), 300, -1)
	(won[0] as SimWorld).siege.winner = 0  # a victory written into memory
	var claim := BattleWitness.new(db, won[1] as Replay, won[0] as SimWorld)
	claim.start(false)
	assert_eq(claim.verdict, BattleWitness.Verdict.FORGED)


func test_the_witness_runs_in_the_background_and_can_be_stopped() -> void:
	var battle := _battle(BattleSetup.commander_replay(29, 1, 0), 600, -1)
	var witness := BattleWitness.new(db, battle[1] as Replay, battle[0] as SimWorld)
	witness.start()
	# Wait on the clock, not a frame count: a slow CI runner needs more frames (it once ran
	# out of 600 with the check still pending).
	var deadline := Time.get_ticks_msec() + 120000
	while not witness.done() and Time.get_ticks_msec() < deadline:
		await frames(1)
	assert_eq(witness.verdict, BattleWitness.Verdict.HONEST)
	var stopped := BattleWitness.new(db, battle[1] as Replay, battle[0] as SimWorld)
	stopped.start()
	stopped.cancel()
	assert_true(stopped.done())
	assert_true(stopped.verdict != BattleWitness.Verdict.FORGED, "a stopped check blames no one")


## Truce orders of the endless siege pass only during a truce: the witness gives each order
## at the tick the battle took it, not all at the start.
func test_the_witness_replays_truce_hires_of_the_endless_siege() -> void:
	var replay := BattleSetup.endless_replay(12, 1, 0)
	var world := BattleSetup.from_replay(db, replay)
	var camp := world.commander.camp
	var limit := SimWorld.TICK_RATE * 60 * 8
	while not camp.in_truce() and world.get_winner() == SimWorld.NO_WINNER and world.tick < limit:
		world.step()
	assert_true(camp.in_truce(), "a truce came (stage %d, tick %d)" % [camp.stage, world.tick])
	var hire := EndlessCommand.create(world.tick + 1, EndlessCommand.Action.HIRE, &"spearman")
	assert_true(world.queue_command(hire), "the hire is taken during the truce")
	replay.record(hire)
	for i in 40:
		world.step()
	world.drain_diagnostics()
	var witness := BattleWitness.new(db, replay, world)
	witness.start(false)
	assert_eq(witness.verdict, BattleWitness.Verdict.HONEST)


## The battle scene records every order it gives (with its queued tick) and nothing else
## reaches the world: a battle played through the scene, campaign day included, is the one
## its replay reaches. A false alarm here would blame honest players.
func test_battles_played_through_the_scene_are_confirmed_by_their_replay() -> void:
	sandbox = (load(SCENE) as PackedScene).instantiate()
	var hud: BattleHud = sandbox.get("_hud")
	hud.options.native_battles = false  # The witness replays the GDScript scene path.
	hud.menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(3)
	hud.menu.choose(&"commander")
	await _fight(140)
	_confirm("commander's battle")
	var story: StoryFlow = sandbox.get("_story")
	var campaign: CampaignFlow = sandbox.get("_campaign")
	story.request("profile", "witness")
	story.request("deploy", "raven_keep")
	hud.menu.visible = false
	await play(6)
	campaign.receive("advance", "")
	await _fight(140)
	assert_true((sandbox.get("replay") as Replay).setup.has("campaign"), "a campaign battle")
	_confirm("campaign day")
	sandbox.queue_free()
	await frames(3)


func test_a_forged_outcome_earns_no_record_and_unverifies_its_campaign() -> void:
	var review := BattleReview.new(db)
	review.background = false
	var path := "user://test-anticheat-records.json"
	var records := RecordBook.load_local(path)
	var replay := BattleSetup.endless_replay(31, 1, 0)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	runner.start(SimWorld.TICK_RATE * 30)
	runner.collect()
	world.siege.winner = 1
	review.update(runner, replay, GameOptions.new(), true, true, records)
	assert_true(review.logged)
	assert_eq(records.endless_waves, 0, "no record for a battle its orders cannot reach")
	assert_eq(review.forged, 0, "not a campaign battle")
	var state := CampaignState.start(db, 41, 1, 0)
	var day := CampaignBattle.scenario(state, db)
	var battle := BattleSetup.from_replay(db, day)
	var fight := SimRunner.new(battle, false)
	fight.start(SimWorld.TICK_RATE * 20)
	fight.collect()
	battle.siege.winner = 0  # a victory written into memory
	review.reset()
	review.update(fight, day, GameOptions.new(), true, true, records)
	assert_eq(review.forged, 1, "the campaign behind it is told")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_an_old_save_put_back_loads_unverified() -> void:
	_clean()
	assert_eq(SaveJournal.write(SAVE, "day 1", JOURNAL), OK)
	assert_true(SaveJournal.is_latest(SAVE, FileAccess.get_file_as_string(SAVE), JOURNAL))
	assert_eq(SaveJournal.write(SAVE, "day 2", JOURNAL), OK)
	assert_true(SaveJournal.is_latest(SAVE, "day 2", JOURNAL))
	assert_false(SaveJournal.is_latest(SAVE, "day 1", JOURNAL), "the copy kept aside")
	assert_false(SaveJournal.is_latest("user://other.json", "day 2", JOURNAL))
	var journal := FileAccess.get_file_as_string(JOURNAL)
	_write(JOURNAL, journal.replace("version", "versio"))
	assert_false(SaveJournal.is_latest(SAVE, "day 2", JOURNAL), "an edited journal")
	_write(JOURNAL, journal)
	SaveJournal.forget(SAVE, JOURNAL)
	assert_false(SaveJournal.is_latest(SAVE, "day 2", JOURNAL), "a save used up")
	_clean()


func test_a_crash_between_journal_and_save_refuses_no_honest_save() -> void:
	_clean()
	SaveJournal.write(SAVE, "day 1", JOURNAL)
	# The journal announced day 2, then the game died before the save was replaced.
	var root: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(JOURNAL))
	var marks: Dictionary = root["marks"]
	marks[SAVE] = {"now": "day 1".sha256_text(), "next": "day 2".sha256_text()}
	_write(
		JOURNAL,
		JSON.stringify(
			{"version": 1, "marks": marks, "signature": Seal.signature_of(JSON.stringify(marks))}
		)
	)
	assert_true(SaveJournal.is_latest(SAVE, "day 1", JOURNAL))
	assert_true(SaveJournal.is_latest(SAVE, "day 2", JOURNAL))
	_clean()


func test_a_campaign_checkpoint_put_back_loads_unverified() -> void:
	var path := "user://test-anticheat-checkpoint.json"
	var state := CampaignState.start(db, 9, 1, 0)
	assert_eq(CampaignFile.save(state, path), OK)
	var day_one := FileAccess.get_file_as_string(path)
	assert_true(CampaignFile.load_checkpoint(db, path).verified)
	state.mana += 2
	CampaignFile.save(state, path)
	assert_true(CampaignFile.load_checkpoint(db, path).verified)
	_write(path, day_one)
	var restored := CampaignFile.load_checkpoint(db, path)
	assert_true(restored != null, "still playable")
	assert_false(restored.verified, "but no longer verified")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## A battle of [param ticks] with orders now and later, one refused, all recorded like the
## battle scene does; at [param edit_at] a "memory editor" heals a defender.
func _battle(replay: Replay, ticks: int, edit_at: int) -> Array:
	var world := BattleSetup.from_replay(db, replay)
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0:
			ids.append(squad.id)
	var center := world.bounds.get_center()
	while world.tick < ticks:
		if world.tick % 90 == 5:
			var lead := 1 + (world.tick / 90) % 3 * 15
			var point := center + Vector2(world.tick % 170 - 85, world.tick % 110 - 55)
			var order := MoveCommand.create(world.tick + lead, ids.slice(0, 2), point)
			if world.queue_command(order):
				replay.record(order)
			var late := MoveCommand.create(world.tick, ids.slice(1, 3), point)  # moved on
			if world.queue_command(late):
				replay.record(late)
			var refused := AttackCommand.create(world.tick + 2, ids, 999999)
			assert_false(world.queue_command(refused))
			replay.record(refused)  # the scene records what the runner took in
		if world.tick == edit_at:
			for unit in world.units:
				if unit.team == 0:
					unit.hp += 40
					break
		world.step()
	world.drain_diagnostics()
	return [world, replay]


## Plays [param count] frames of the scene's battle, giving its squads orders on the way.
func _fight(count: int) -> void:
	for i in count:
		await play(1)
		if i % 25 != 10:
			continue
		var runner: SimRunner = sandbox.get("runner")
		runner.collect()
		var world: SimWorld = sandbox.get("world")
		var ids := PackedInt32Array()
		for squad in world.squads:
			if squad.team == 0 and squad.is_alive():
				ids.append(squad.id)
		var point := world.bounds.get_center() + Vector2(i % 90 - 45, 30)
		sandbox.call("_submit", MoveCommand.create(world.tick + 1 + i % 7, ids.slice(0, 3), point))


func _confirm(what: String) -> void:
	var runner: SimRunner = sandbox.get("runner")
	runner.collect()
	var world: SimWorld = sandbox.get("world")
	var replay: Replay = sandbox.get("replay")
	assert_true(world.tick > 0 and not replay.commands.is_empty(), what + " ran with orders")
	var witness := BattleWitness.new(db, replay, world)
	witness.start(false)
	assert_eq(witness.verdict, BattleWitness.Verdict.HONEST, what)


func play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(sandbox):
			sandbox.call("_on_frame_pre_draw")


func _clean() -> void:
	for path: String in [SAVE, JOURNAL]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
