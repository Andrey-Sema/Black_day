# gdlint: disable=max-returns
extends TestCase
## The written prologue's evacuation may succeed even after the keep falls.
## Survivors in the immutable result are not necessarily all live arena actors.
const SIEGE := "union_siege"
const ARCHER := 6
const GEN := 20391
const PATH := "user://evacuation-receipt-save.json"
const Lean = preload("res://tests/sim/lean_enemy.gd")
const DefenseDay = preload("res://src/sim/siege/siege_session_defense_day.gd")


func test_partial_evacuation_with_wall_garrison_settles_after_signed_restore() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db)
	if state == null:
		return
	var retry := CampaignCodec.encode(state)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var runner := _begin(db, state, replay, GEN)
	if runner == null:
		return
	var w := runner.world
	var garrison := int(w.supplies.deployment[ARCHER])
	var guard := w.get_squad(garrison)
	assert_true(guard != null and guard.shares_wall_slots, "archers have shared wall seats")
	if guard == null or not guard.shares_wall_slots:
		return
	var member := guard.members[0].id
	var seat := CampaignDeployment.seats_of(_row(state, ARCHER))[0]
	_run(runner, 60)
	# Evacuate by the west road. The remaining archer company is deliberately
	# posted at the wall while everyone else follows the written order.
	for _i in 120:
		if w.siege.scripted.away >= w.siege.scripted.needed():
			break
		_retreat(runner, replay, garrison)
		_run(runner, 40)
	assert_true(w.siege.scripted.away >= w.siege.scripted.needed())
	assert_true(w.siege.scripted.away < w.siege.scripted.people)
	assert_eq(runner.live.winner, SimWorld.NO_WINNER)
	if runner.live.winner != SimWorld.NO_WINNER:
		return
	var original := CampaignCodec.encode(state)
	# Write a genuine same-build signed checkpoint while the evacuation is
	# underway. Continue at exactly the saved position with the same orders.
	assert_eq(BattleSave.write(w, replay, 0, original, retry, PATH), OK)
	var save := BattleSave.read(PATH)
	BattleSave.remove(PATH)
	assert_true(save != null)
	if save == null:
		return
	var restored := CampaignCodec.decode(save.campaign, db, true)
	assert_true(restored != null, CampaignCodec.trouble)
	if restored == null:
		return
	var copy := _begin(db, restored, save.replay, GEN + 1)
	if copy == null:
		return
	assert_true(
		copy.live.restore(
			copy.world, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
		),
		"same signed checkpoint and accepted journal"
	)
	_open_east(runner)
	_open_east(copy)
	_run(runner, 4800)
	_run(copy, 4800)
	var receipt := _terminal(runner, GEN)
	var again := _terminal(copy, GEN + 1)
	assert_eq(receipt.get("winner"), 0)
	assert_eq(w.siege.scripted.outcome, ScriptedBattle.Outcome.AWAY)
	assert_eq(receipt.get("keep_hp"), 0, "actual enemy column took the keep")
	if receipt.is_empty() or again.is_empty():
		return
	assert_eq(receipt.troops[(member - 1) * 4 + 2], 0, "left-behind archer is lost")
	# The terminal receipt must not claim a seat for any of its dead actors.
	var posts: PackedInt64Array = receipt.shared_post_seats
	var troops: PackedInt64Array = receipt.troops
	for i in range(0, posts.size(), 2):
		assert_true(troops[(posts[i] - 1) * 4 + 2] > 0, "seat of a dead actor")
	# Keep the validation strict: deliberately inserting a dead actor's former
	# seat must still be refused by the reconstruction boundary.
	var malformed := receipt.duplicate(true)
	malformed["shared_post_seats"] = PackedInt64Array([member, seat])
	var private := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(runner.live.transaction._army(private, malformed))
	assert_false(DefenseDay._shared_posts(private, malformed))
	assert_eq(CampaignCodec.encode(state), original)
	# The same real result, even resumed from disk, is settled exactly once.
	again.generation = GEN
	assert_eq(receipt, again, "terminal owner receipt after Continue")
	var settled_original := runner.live.settle(state, w)
	var settled_restored := copy.live.settle(restored, copy.world)
	assert_true(settled_original, "original settlement")
	assert_true(settled_restored, "restored settlement")
	if not settled_original or not settled_restored:
		assert_eq(CampaignCodec.encode(state), original, "failed settlement consumed nothing")
		return
	assert_eq(state.scene_end, "evacuated")
	assert_true(_row(state, ARCHER).is_empty(), "no survivors in the abandoned company")
	assert_eq(CampaignCodec.encode(state), CampaignCodec.encode(restored))
	var settled := CampaignCodec.encode(state)
	assert_false(runner.live.settle(state, w), "a receipt cannot be consumed twice")
	assert_eq(CampaignCodec.encode(state), settled)
	assert_empty(state.audit())
	_strategic_opening(state, restored, receipt, db)
	_completed_profile(state, db)


func _strategic_opening(
	state: CampaignState, restored: CampaignState, receipt: Dictionary, db: GameDB
) -> void:
	# The real checked native terminal result, not the legacy clinic settlement,
	# provides the road's only source of people. Both signed replay branches agree.
	var raw: Dictionary = state.get_meta(StoryOperationPrologue.META, {})
	assert_true(not raw.is_empty(), "a verified evacuation has an exact transfer")
	if raw.is_empty():
		return
	assert_eq(restored.get_meta(StoryOperationPrologue.META, {}), raw)
	var exported := StoryOperationEvacuated.read(raw["evacuation"])
	assert_true(exported != null)
	if exported == null:
		return
	var report: PackedInt64Array = receipt["script"]
	assert_eq(exported.people, report[1])
	assert_eq(exported.source_day, 8)
	assert_eq(exported.gold, 0, "a keep's purse is not evacuated cargo")
	assert_eq(exported.powder, 0, "a keep's warehouse is not evacuated cargo")
	assert_true(exported.civilians > 0, "residents from the native exit")
	var roster := exported.roster_for("column")
	for row: Dictionary in roster.squads():
		assert_true(
			DataConvert.to_int(row["id"]) != ARCHER, "left-behind archers cannot appear on the road"
		)
	var changed := exported.write()
	changed["payload"] = str(changed["payload"]).replace('"gold":0', '"gold":22')
	assert_true(StoryOperationEvacuated.read(changed) == null, "edited purse refused")
	var chapter := StrategicChapter.load_default(db)
	assert_empty(chapter.errors)
	var snapshot := chapter.open("evacuation_check", "slot", null, exported)
	assert_true(snapshot != null, "the exact evacuees open the road")
	if snapshot != null:
		assert_eq(snapshot.estate.rosters[chapter.army].write(), roster.write())
		assert_eq(
			snapshot.estate.treasury.balance(snapshot.estate.catalog.account_for(chapter.player)), 0
		)
		assert_eq(
			snapshot.estate.treasury.balance("river_stock", "powder"),
			60,
			"local stock is not cargo"
		)


func test_both_loaded_companies_deliver_only_the_committed_cargo() -> void:
	await _cargo_battle(0)


func test_left_behind_powder_company_does_not_deliver_its_load() -> void:
	await _cargo_battle(1)


func test_both_left_behind_companies_deliver_nothing() -> void:
	await _cargo_battle(2)


func _cargo_battle(left: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db)
	if state == null:
		return
	state = _load_cargo(db, state)
	if state == null:
		return
	var retry := CampaignCodec.encode(state)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var runner := _begin(db, state, replay, GEN)
	if runner == null:
		return
	var w := runner.world
	var garrison := DataConvert.to_int(w.supplies.deployment[ARCHER])
	_run(runner, 60)
	var carriers := w.siege.scripted.resident_company_ids
	assert_eq(carriers.size(), 2, "both actual native resident companies observed")
	if carriers.size() != 2:
		return
	_cargo_tray(w, carriers, carriers)
	var excluded := PackedInt32Array([garrison])
	if left >= 1:
		excluded.append(carriers[1])
	if left == 2:
		excluded.append(carriers[0])
	for i in 125:
		if (
			(left == 2 or w.get_squad(carriers[0]) == null)
			and (left >= 1 or w.get_squad(carriers[1]) == null)
			and w.siege.scripted.away >= w.siege.scripted.needed()
		):
			break
		_retreat_except(runner, replay, excluded)
		_run(runner, 40)
	assert_true(w.siege.scripted.away >= w.siege.scripted.needed())
	assert_eq(
		w.siege.scripted.resident_company_ids, carriers, "departed company identity never shifts"
	)
	assert_eq(BattleSave.write(w, replay, 0, CampaignCodec.encode(state), retry, PATH), OK)
	var saved := BattleSave.read(PATH)
	BattleSave.remove(PATH)
	if saved == null:
		return
	var restored := CampaignCodec.decode(saved.campaign, db, true)
	var copy := _begin(db, restored, saved.replay, GEN + 1)
	if copy == null:
		return
	assert_true(
		copy.live.restore(
			copy.world, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	)
	assert_eq(
		copy.world.siege.scripted.resident_company_ids,
		carriers,
		"replay restores exact carrier ids"
	)
	_cargo_tray(copy.world, carriers, carriers.slice(2 - left))
	_open_east(copy)
	_run(copy, 4800)
	var receipt := _terminal(copy, GEN + 1)
	assert_eq(receipt.get("winner"), 0)
	assert_eq(copy.world.siege.scripted.outcome, ScriptedBattle.Outcome.AWAY)
	assert_true(copy.live.settle(restored, copy.world))
	var proof: Dictionary = restored.get_meta(StoryOperationPrologue.META, {})
	assert_true(not proof.is_empty())
	if proof.is_empty():
		return
	var manifest := StoryOperationEvacuated.read(proof["evacuation"])
	assert_true(manifest != null)
	if manifest == null:
		return
	assert_eq(manifest.gold, 0 if left == 2 else 745)
	assert_eq(manifest.powder, 0 if left >= 1 else 11)
	assert_eq(manifest.cargo["gold"]["squad"], carriers[0])
	assert_eq(manifest.cargo["powder"]["squad"], carriers[1])
	var altered := manifest.cargo.duplicate(true)
	altered["powder"]["squad"] = carriers[0]
	assert_true(
		StoryOperationCargo.read_receipt(altered).is_empty(),
		"one native company cannot deliver two loads"
	)
	var malformed := receipt.duplicate(true)
	var row: PackedInt64Array = malformed["script"]
	row[7] += 1
	malformed["script"] = row
	assert_true(
		StoryOperationCargo.receipt(copy.world, malformed, copy.live.owner._types).is_empty(),
		"wrong native company cohort refused"
	)
	assert_false(copy.live.settle(restored, copy.world), "native receipt can settle only once")
	var chapter := StrategicChapter.load_default(db)
	var snapshot := chapter.open("cargo_check", "slot", null, manifest)
	assert_true(snapshot != null)
	if snapshot != null:
		var account := snapshot.estate.catalog.account_for(chapter.player)
		assert_eq(snapshot.estate.treasury.balance(account), manifest.gold)
		assert_eq(snapshot.estate.treasury.balance(account, "powder"), manifest.powder)
	# Actual receipt -> authoritative road slot, not a fabricated startup party.
	var slot := "cargo_%d" % left
	var path := StoryCampaignCheckpoint.slot_path("cargo_road_test", slot)
	var campaign_road := StrategicCampaign.begin_evacuated(
		chapter, "cargo_road_test", slot, manifest
	)
	assert_true(campaign_road != null)
	if campaign_road != null:
		assert_eq(campaign_road.gold(), manifest.gold)
		assert_eq(campaign_road.carried_powder(), manifest.powder)
		assert_eq(campaign_road.snapshot.evacuation_record(), manifest.write())
		var initial := FileAccess.get_file_as_bytes(path)
		assert_true(
			StrategicCampaign.begin_evacuated(chapter, "cargo_road_test", slot, manifest) == null
		)
		assert_eq(FileAccess.get_file_as_bytes(path), initial)
		var candidate := StoryStrategicSnapshot.read(chapter.roads, campaign_road.snapshot.write())
		candidate.evacuation = null
		assert_true(
			StoryCampaignCheckpoint.save_strategic_slot("cargo_road_test", slot, candidate) != OK
		)
		assert_eq(FileAccess.get_file_as_bytes(path), initial)
		assert_true(campaign_road.advance(30) == 30)
		campaign_road = StrategicCampaign.load_slot(chapter, "cargo_road_test", slot)
		assert_true(campaign_road != null)
		if campaign_road != null:
			assert_eq(campaign_road.snapshot.evacuation_record(), manifest.write())
			assert_eq(campaign_road.carried_powder(), manifest.powder)
			await preload("res://tests/sim/evacuation_report_check.gd").check(
				self,
				campaign_road,
				0 if left == 2 else 745,
				0 if left >= 1 else 11,
				Vector2i(740, 380) if left == 1 else Vector2i(1280, 720)
			)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_persist_cargo_end(db, restored, retry, manifest)


## The native join/leave projection drives actual tray widgets, not inferred
## cargo receipt or tactical order. Loaded amounts remain labels only.
func _cargo_tray(world: SimWorld, carriers: PackedInt32Array, live: PackedInt32Array) -> void:
	var tray := SquadTray.new()
	tray.refresh(world, Selection.new(0), 0)
	for index in carriers.size():
		var id := carriers[index]
		assert_eq(tray._by_id.has(id), id in live, "live native carrier card availability")
		if tray._by_id.has(id):
			var caption := (
				tr("Gold convoy: %d") % 745 if index == 0 else tr("Powder convoy: %d") % 11
			)
			assert_true(tray._by_id[id].text.contains(caption), "the exact native carrier load")
			assert_eq(tray._by_id[id].get_index(), live.find(id))
	tray.free()


func _persist_cargo_end(
	db: GameDB, state: CampaignState, retry: String, manifest: StoryOperationEvacuated
) -> void:
	const RUN := "p3_cargo_test"
	var path := StoryFlow.STRATEGIC_DIRECTORY % RUN
	var flow := StoryFlow.new()
	flow.bind(db)
	assert_true(flow.enable_strategic_prologue(RUN))
	var campaign := CampaignFlow.new()
	campaign.db = db
	flow.adopt(campaign, state, retry)
	assert_true(state.advance())
	flow.sync(state, true)
	assert_eq(flow.strategic_ending(), "evacuated")
	var reopen := StoryFlow.new()
	reopen.bind(db)
	assert_true(reopen.enable_strategic_prologue(RUN))
	assert_eq(reopen.strategic_ending(), "evacuated")
	var reopened := reopen.strategic_evacuation()
	assert_true(reopened != null)
	if reopened != null:
		assert_eq(reopened.write(), manifest.write())
	assert_true(reopen.profile.completed.is_empty(), "ordinary Act I was not unlocked")
	BattleSave.remove(path)


func test_lost_second_defense_restarts_same_sealed_cargo_not_a_second_payment() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db)
	state = _load_cargo(db, state) if state != null else null
	if state == null:
		return
	var retry := CampaignCodec.encode(state)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var runner := _begin(db, state, replay, GEN)
	if runner == null:
		return
	_open_east(runner)
	_run(runner, 4800)
	assert_eq(runner.live.winner, 1)
	assert_true(runner.live.settle(state, runner.world))
	assert_eq(state.phase, CampaignState.Phase.DEFEAT)
	assert_false(state.has_meta(StoryOperationPrologue.META), "no secret or evacuation in loss")
	var flow := StoryFlow.new()
	flow.bind(db)
	assert_true(flow.enable_strategic_prologue("p3_cargo_test"))
	var campaign := CampaignFlow.new()
	campaign.db = db
	flow.adopt(campaign, state, retry)
	flow.sync(state, true)
	assert_eq(flow.strategic_ending(), "")
	assert_true(campaign._restore("retry"))
	assert_eq(CampaignCodec.encode(campaign.state), retry)
	assert_false(StoryOperationCargo.choose(campaign.state, 1, 1), "retry does not debit again")
	BattleSave.remove(StoryFlow.STRATEGIC_DIRECTORY % "p3_cargo_test")


func _load_cargo(db: GameDB, state: CampaignState) -> CampaignState:
	const RUN := "p3_cargo_test"
	var path := StoryFlow.STRATEGIC_DIRECTORY % RUN
	BattleSave.remove(path)
	var flow := StoryFlow.new()
	flow.bind(db)
	assert_true(flow.enable_strategic_prologue(RUN))
	while flow.profile.decline(db.story, flow.profile.prologue_scene(db.story)):
		pass
	var campaign := CampaignFlow.new()
	campaign.db = db
	campaign.state = state
	state.strategic_prologue = true
	flow.profile.battle = state
	flow._active_profile = flow.profile
	var before := CampaignCodec.encode(state)
	assert_false(flow.load_evacuation_cargo(campaign, state.gold + 1, 0))
	assert_eq(CampaignCodec.encode(state), before)
	if not flow.load_evacuation_cargo(campaign, 745, 11):
		fail(flow.notice)
		return null
	assert_eq(CampaignCodec.encode(state), before, "detached atomic preparation")
	assert_eq(campaign.state.gold, state.gold - 745)
	assert_eq(campaign.state.powder, state.powder - 11)
	assert_false(flow.load_evacuation_cargo(campaign, 745, 11), "no double debit")
	var check := StoryFlow.new()
	check.bind(db)
	assert_true(check.enable_strategic_prologue(RUN))
	assert_eq(CampaignCodec.encode(check.profile.battle), CampaignCodec.encode(campaign.state))
	assert_empty(check.profile.battle.audit())
	return campaign.state


func _completed_profile(state: CampaignState, db: GameDB) -> void:
	# CampaignFlow advances a last-day story settlement straight to victory,
	# then StoryFlow persists the profile. That very checkpoint must reopen.
	assert_eq(state.fort.get("keep_hp"), 0)
	assert_true(state.advance())
	var profile := StoryProfile.new()
	while profile.decline(db.story, profile.prologue_scene(db.story)):
		pass
	profile.battle = state
	assert_true(profile.record_victory(db))
	assert_eq(profile.prologue_end, "evacuated")
	var decoded := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(decoded != null, CampaignCodec.trouble)
	if decoded != null:
		assert_eq(decoded.prologue_end, "evacuated")
		assert_eq(
			DataConvert.to_int(decoded.battle.fort.get("keep_hp")),
			0,
			"do not pretend the keep survived"
		)
		assert_true(decoded.available(db.story, db.story.start))
	# Even a correctly signed checkpoint with the wrong ending is not legal.
	profile.prologue_end = "held"
	assert_true(StoryCodec.decode(StoryCodec.encode(profile), db) == null)
	profile.prologue_end = "evacuated"
	var next := profile.prepare(db, db.story.start)
	assert_true(next != null, "next story scene opens")
	if next == null:
		return
	next.day = next.duration
	next.phase = CampaignState.Phase.VICTORY
	next.fort["keep_hp"] = 0
	assert_true(profile.record_victory(db))
	assert_true(StoryCodec.decode(StoryCodec.encode(profile), db) == null, "ordinary victory")


func test_destroyed_keep_cannot_be_loaded_into_a_playable_battle() -> void:
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db)
	if state == null:
		return
	state.fort["keep_hp"] = 0
	# Even the explicit mission permission cannot make a morning or an
	# assault playable on the destroyed keep of an unfinished scene.
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db, false, true, SIEGE) == null)
	assert_true(CampaignBattle.begin(state, false))
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db, true, true, SIEGE) == null)
	var replay := CampaignBattle.scenario(state, db)
	assert_false(CampaignCodec.valid_battle(replay.setup["campaign"] as Dictionary, db))


func _morning(db: GameDB) -> CampaignState:
	# A short author-written last day; the first day has already damaged the
	# keep, carried in a legal checkpoint. No trial commands or mocked battle
	# verdict: the east column itself takes the keep once the gates are opened.
	var calendar: Array = (db.story.nodes[SIEGE]["calendar"] as Array).duplicate()
	calendar[-1] = {
		"day": 8,
		"vanguard": 100,
		"crowd": 100,
		"clock": 240,
		"exit_at": 2,
		"share": 25,
		"grace": 10,
		"residents": 2,
		"marches": [{"at": 70, "from": "east", "kind": "greatsword", "men": 80}]
	}
	db.story.nodes[SIEGE]["calendar"] = calendar
	var profile := StoryProfile.new()
	while profile.decline(db.story, profile.prologue_scene(db.story)):
		pass
	var state := profile.prepare(db, SIEGE)
	while state.day < 8:
		SceneCalendar.rest(state)
		state.advance()
	state.fort["keep_hp"] = 1
	assert_eq(_row(state, ARCHER).get("kind"), "archer")
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := preview.siege.fortress
	var empty: Dictionary[int, int] = {}
	for part: SiegeSegment in wall.ring.rear_sections():
		if RangedWallSlots.plan(wall, part.index, 8, empty, false).size() != 8:
			continue
		assert_eq(CampaignDeployment.post(state, db, [ARCHER], wall.center(part), part.index), "")
		var checkpoint := CampaignCodec.decode(CampaignCodec.encode(state), db)
		assert_true(checkpoint != null, CampaignCodec.trouble)
		return checkpoint
	fail("no west wall with the archer company's seats")
	return null


func _row(state: CampaignState, id: int) -> Dictionary:
	for row in state.roster:
		if DataConvert.to_int(row["id"]) == id:
			return row
	return {}


func _begin(db: GameDB, state: CampaignState, replay: Replay, generation: int) -> SimRunner:
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	var ready := runner.begin_defense(state, generation)
	assert_true(ready, SimRoute.refusal(world, true))
	return runner if ready else null


func _retreat(runner: SimRunner, replay: Replay, garrison: int) -> void:
	_retreat_except(runner, replay, PackedInt32Array([garrison]))


func _retreat_except(runner: SimRunner, replay: Replay, excluded: PackedInt32Array) -> void:
	var w := runner.world
	var fort := w.siege.fortress
	for gate in fort.all_gates:
		var west := fort.center(gate).x < w.siege.keep.point.x
		if west and gate.gate and gate.hp > 0 and not gate.leaves_open:
			_record(
				runner,
				replay,
				SiegeCommand.create(w.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
			)
	var ids := PackedInt32Array()
	for squad in w.squads:
		if squad.id not in excluded and squad.team == 0 and squad.is_alive() and not squad.routed:
			ids.append(squad.id)
	if not ids.is_empty():
		_record(runner, replay, MoveCommand.create(w.tick + 1, ids, w.siege.scripted.exit_point))


func _record(runner: SimRunner, replay: Replay, cmd: SimCommand) -> void:
	if runner.queue_command(cmd):
		replay.record(cmd)


func _open_east(runner: SimRunner) -> void:
	var w := runner.world
	var wall := w.siege.fortress
	for gate in wall.all_gates:
		if wall.center(gate).x > w.siege.keep.point.x:
			runner.queue_command(
				SiegeCommand.create(w.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
			)


func _run(runner: SimRunner, ticks: int) -> void:
	for _i in ceili(ticks / 20.0):
		if runner.live.winner != SimWorld.NO_WINNER or not runner.live.stopped.is_empty():
			break
		runner.start(20)
		runner.collect()
	assert_eq(runner.live.stopped, "")


func _terminal(runner: SimRunner, generation: int) -> Dictionary:
	return runner.live.owner._native.call(&"receipt", generation, runner.world.tick)
