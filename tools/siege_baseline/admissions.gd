extends SceneTree
## Fresh authored setup / order admission only. No profiling, no edited data tables.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const StoryFixture = preload("res://tests/sim/test_story_assault.gd")
const GEN := 21900


func _init() -> void:
	var db := GameDB.load_default(20)
	var fixture := StoryFixture.new()
	fixture.db = db
	var ridge := fixture._state("ridge_pass")
	if not CampaignBattle.begin(ridge, false):
		quit(1)
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(ridge, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_assault(ridge, GEN):
		printerr("Fresh authored Ridge not admitted. Check the native library and ABI.")
		quit(1)
		return
	print("Ridge seed=%d accepted, owner_version=%d" % [world.rng_seed, SiegeSession.VERSION])
	var ok := _orders(runner)
	ok = _not_from_running_replay(db, ridge) and ok
	ok = _prepared_workshop(db, fixture) and ok
	ok = _defenses(db) and ok
	quit(0 if ok else 2)


func _orders(runner: SimRunner) -> bool:
	var world := runner.world
	var ally := world.allied_squads(1)[0]
	var enemy := world.allied_squads(0)[0]
	var ids := PackedInt32Array([ally.id])
	var point := ally.anchor + Vector2(-50, 16)
	var choices: Array[SimCommand] = [
		AttackCommand.create(1, ids, enemy.id),
		RetreatCommand.create(1, ids, point),
		MoveCommand.create(1, ids, point, FormationPlan.Arrangement.LINE, true),
		SetFormationCommand.create(1, ids, FormationDef.Kind.LOOSE),
		SetStanceCommand.create(1, ids, SimSquad.Stance.AGGRESSIVE),
		MoveCommand.create(1, ids, point, FormationPlan.Arrangement.SQUARE),
		MoveCommand.create(1, ids, point)
	]
	var ok := true
	for cmd in choices:
		var before := runner.live.owner.snapshot()
		runner.live._packet.clear()
		world._pending.clear()
		var legal := cmd.validate(world).is_empty()
		var accepted := runner.queue_command(cmd)
		var inert := world.tick == 0 and runner.live.owner.snapshot() == before
		var pending := world._pending.size()
		print(
			(
				"%s legal=%s accepted=%s pending=%d t0=%s"
				% [cmd.get_kind(), legal, accepted, pending, inert]
			)
		)
		ok = ok and legal and inert and pending == int(accepted)
	return ok and runner.world._pending.size() == 1


func _not_from_running_replay(db: GameDB, state: CampaignState) -> bool:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.step()
	var before := world.checksum()
	var admitted := SimRunner.new(world, false).begin_assault(state, GEN + 1)
	var intact := world.tick == 1 and world.checksum() == before
	print("Nonzero restore: t=%d admitted=%s intact=%s" % [world.tick, admitted, intact])
	return intact


func _prepared_workshop(db: GameDB, fixture: TestCase) -> bool:
	var state: CampaignState = fixture.call(&"_state", "ridge_pass")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var camp := StoryFieldCamp.zone(world)
	for y in range(56, int(camp.size.y) - 56, 28):
		for x in range(56, int(camp.size.x) - 56, 28):
			var at := camp.position + Vector2(x + 0.5, y + 0.25)
			if not ExpeditionPlan.buy(state, world, &"workshop", at).is_empty():
				continue
			if not CampaignBattle.begin(state, false):
				return false
			var prepared := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
			var admitted := SiegeSession.start_expedition(prepared, GEN + 1) != null
			print("Paid workshop at a fractional site: ", admitted)
			return admitted
	return false


func _predecessor(db: GameDB, id: String) -> PackedStringArray:
	for candidate: String in db.story.order:
		if id in db.story.next_after(candidate):
			return PackedStringArray([candidate])
	return PackedStringArray()


func _defenses(db: GameDB) -> bool:
	var starts := 0
	var admitted := 0
	var stepped := 0
	var days := PackedStringArray()
	var advanced_days := PackedStringArray()
	for id: String in db.story.order:
		if db.story.is_assault(id):
			continue
		var story := StoryProfile.new()
		story.completed = _predecessor(db, id)
		var state := story.prepare(db, id)
		if state == null or not CampaignBattle.begin(state, false):
			printerr("Authored setup not reachable: ", id)
			return false
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var before := world.checksum()
		var owner := SiegeSession.start_defense(world, GEN + 2)
		var accepted := owner != null
		var advanced := accepted and owner.step()
		# A campaign-owned trial may admit a named pilot which a bare world
		# cannot prove. Count only accepted, unaltered, fresh campaign states.
		var trial := Day.new()
		var original := StoryCodec.encode(story)
		if trial.begin(state, db, GEN + 3):
			days.append(id)
			if trial.session.step():
				advanced_days.append(id)
		if original != StoryCodec.encode(story):
			printerr("Mutated campaign: ", id)
			return false
		var faction := "-" if world.front == null else world.front.faction_id
		print(
			(
				"%s faction=%s water=%s difficulty=%d admitted=%s step1=%s"
				% [id, faction, world.water != null, world.commander.difficulty, accepted, advanced]
			)
		)
		if not world.validate().is_empty() or world.tick != 0 or world.checksum() != before:
			printerr("Invalid or mutated reference: ", id)
			return false
		starts += 1
		admitted += int(accepted)
		stepped += int(advanced)
	print("Defenses: bootstrapped %d/%d, first step %d/%d" % [admitted, starts, stepped, starts])
	print(
		(
			"Campaign trial: bootstrap %d/%d (%s), first step %d/%d (%s)"
			% [
				days.size(),
				starts,
				", ".join(days),
				advanced_days.size(),
				starts,
				", ".join(advanced_days)
			]
		)
	)
	return starts == 52
