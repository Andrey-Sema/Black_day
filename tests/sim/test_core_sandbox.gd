extends TestCase
## What the player may build and hire, the C++ battle owner takes: level-2 stores with other
## houses, full courts, towers and traps in the open field, thousands of men (playtest 0.35.0:
## "the battle was refused" after the second building).

const Lean = preload("res://tests/sim/lean_enemy.gd")
const TOWER := SiegeCommand.Action.BUILD_TOWER
const TRAP := SiegeCommand.Action.BUILD_TRAP
const FELL := "A field tower fell"
const GEN := 7788

var db: GameDB


func before_each() -> void:
	db = Lean.load_db()


func _rich() -> CampaignState:
	var state := TrialPowers.open_scene(db, "raven_keep", StoryFlow.TRIAL_PROFILE).battle
	CampaignLedger.mark_trial(state)
	state.earn(CampaignLedger.TRIAL_REASON, 900000)
	state.metal = db.rules.town.metal_cap
	return state


func _admit(state: CampaignState, what: String, ticks: int = 8) -> SimRunner:
	assert_true(CampaignBattle.begin(state, false), what)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GEN):
		fail("%s: %s" % [what, SimRoute.refusal(world, true)])
		return null
	_run(runner, ticks)
	assert_eq(runner.live.stopped, "", what)
	assert_eq(world.validate().size(), 0, what)
	return runner


func _run(runner: SimRunner, ticks: int) -> void:
	for i in ceili(ticks / 20.0):
		runner.start(mini(20, ticks))
		runner.collect()
		if runner.live.winner != SimWorld.NO_WINNER or not runner.live.stopped.is_empty():
			return


func test_a_level_two_store_stands_beside_other_buildings() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _rich()
	while state.building_count("warehouse") < 2 and state.build(db, "warehouse") == "":
		pass
	assert_eq(state.building_count("warehouse"), 2)
	assert_eq(state.build(db, "infirmary"), "")
	_admit(state, "a level-2 store and an infirmary")


func test_a_full_court_is_saved_reopened_and_defended() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	db.rules.economy.max_barracks = 90
	db.rules.economy.max_building_level = 3
	var state := _rich()
	var kinds: Array[String] = ["warehouse", "castle"]
	kinds.append_array(CampaignBuildings.DEFAULT_PLOTS.keys())
	for turn in 60:
		for kind in kinds:
			state.build(db, kind)
	var stands := (state.fort.get("buildings", []) as Array).size()
	assert_true(stands > 28, "%d buildings stand" % stands)
	assert_eq(state.building_count("market"), 3, "a third level is open to the rules")
	var opened := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(opened != null, "the save opens again: %s" % CampaignCodec.trouble)
	var runner := _admit(state, "a full court")
	if runner != null:
		var yard := runner.world.siege.works.buildings.size()
		assert_eq(yard, stands, "no building is lost on the way to the battle")


func test_every_tower_and_trap_may_stand_in_the_field() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _rich()
	state.build(db, "market")
	state.build(db, "smithy")
	state.smithy_crew = 1
	var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var at := Vector2(wall.x + 260.0, wall.work_bounds().position.y + 120.0)
	var orders: Array[Array] = []
	for kind: StringName in db.siege.towers:
		if db.siege.can_build_tower(kind):
			orders.append([TOWER, kind])
	for kind: StringName in db.siege.traps:
		orders.append([TRAP, kind])
	var built := 0
	var refused := {}
	for order: Array in orders:
		var kind: StringName = order[1]
		var action: SiegeCommand.Action = order[0]
		for turn in 60:
			var refusal := CampaignFort.change(state, db, action, -1, kind, -1, at)
			at.y += 150.0
			if at.y > wall.work_bounds().end.y - 100.0:
				at = Vector2(at.x + 170.0, wall.work_bounds().position.y + 120.0)
			if refusal == "":
				built += 1
				refused.erase(kind)
				break
			refused[kind] = refusal
	assert_eq(refused, {}, "every kind found its ground")
	var runner := _admit(state, "one of each in the field", 400)
	if runner == null:
		return
	var works := runner.world.siege.works
	assert_eq(works.towers.size() + works.traps.size(), built)


## A tower before the gate draws the enemy, falls, leaves the ground free, and stays down in the
## campaign after the day.
func test_a_field_tower_fights_falls_and_is_settled() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _rich()
	var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var gate := wall.segments[wall.gate_index].center()
	var near := Vector2(wall.x + 330.0, gate + 10.0)
	var safe := Vector2(wall.x - 120.0, wall.yard.position.y + 90.0)
	assert_eq(CampaignFort.change(state, db, TOWER, -1, &"arrow", -1, near), "")
	assert_eq(CampaignFort.change(state, db, TRAP, -1, &"caltrops", -1, near + Vector2(230, 0)), "")
	var stood := 1
	if CampaignFort.change(state, db, TOWER, -1, &"arrow", -1, safe) == "":
		stood = 2
	var works: Dictionary = state.fort["works"]
	((works["towers"] as Array)[0] as Dictionary)["hp"] = 60
	var runner := _admit(state, "a tower before the gate", 20)
	if runner == null:
		return
	var world := runner.world
	var tower := world.siege.works.towers[0]
	var shot := false
	var said := ""
	while runner.live.winner == SimWorld.NO_WINNER and world.tick < 20000:
		_run(runner, 100)
		shot = shot or tower.ready_at > 0
		said += str(world.siege.warning_log)  # the log keeps only the last lines
		if not runner.live.stopped.is_empty():
			break
	assert_eq(runner.live.stopped, "")
	assert_true(shot, "the tower shot")
	assert_true(FELL in said or "A tower was blown up" in said, said)
	assert_eq(world.siege.works.towers.size(), stood, "a paid fallen tower remains a ruin")
	assert_eq(tower.hp, 0)
	assert_eq(world.siege.works.tower_at(near, 0.0, true), tower)
	assert_eq(world.siege.works.tower_at(near, 0.0), null)
	assert_false(world.siege.works.solids().has(world.siege.works.tower_rect(tower)))
	assert_true(runner.live.transaction.settle(state, GEN), "the campaign takes the day")
	var left: Array = (state.fort["works"] as Dictionary)["towers"]
	assert_eq(left.size(), stood, "the paid ruin persists in the campaign")
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(loaded != null, CampaignCodec.trouble)
	if loaded != null:
		var saved := CampaignFort.saved_battle(db, loaded.fort)
		CampaignFort.restore(saved, loaded.fort)
		var wreck := saved.works.tower_at(near, 0.0, true)
		assert_true(wreck != null)
		if wreck != null:
			assert_eq(wreck.site, tower.site)
			assert_eq(wreck.hp, 0)


func test_a_refusal_names_its_reason() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _rich()
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.siege.keep.hp = 0
	var runner := SimRunner.new(world, false)
	assert_false(runner.begin_defense(state, GEN))
	var said := SimRoute.refusal(world, true)
	assert_true(said.length() > 60, "the report says where it was refused: %s" % said)


func test_an_order_to_a_whole_army_is_carried_out() -> void:
	# An order to more than 64 squads at once used to stop the battle's core.
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	db.rules.economy.max_barracks = 90
	var state := _rich()
	for i in 100:
		state.reinforce(db.get_unit(&"archer" if i % 2 else &"pikeman"))
	var runner := _admit(state, "a hundred squads more")
	if runner == null:
		return
	var world := runner.world
	var all := PackedInt32Array()
	var bows := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and squad.is_alive() and squad.def.id in [&"archer", &"pikeman"]:
			all.append(squad.id)
			if squad.def.id == &"archer":
				bows.append(squad.id)
	assert_true(all.size() >= 100 and bows.size() >= 50)
	var at := world.siege.court
	var orders: Array[SimCommand] = [
		SetFireModeCommand.create(0, all, SimSquad.FireMode.HOLD_FIRE),
		SetFireModeCommand.create(0, bows, SimSquad.FireMode.AT_WILL),
		SetFormationCommand.create(0, all, FormationDef.Kind.LOOSE),
		SetStanceCommand.create(0, all, SimSquad.Stance.HOLD_GROUND),
		MoveCommand.create(0, all, at),
		AttackMoveCommand.create(0, all, at + Vector2(60, 0)),
		RetreatCommand.create(0, all, at),
		FormLineCommand.create(0, all, at - Vector2(0, 200), at + Vector2(0, 200), false, true),
	]
	for order in orders:
		order.tick = world.tick + 1
		var heard := runner.queue_command(order)
		assert_true(heard, "%s: %s" % [order.get_kind(), SiegeRefusal.native()])
		_run(runner, 4)
		assert_eq(runner.live.stopped, "", order.get_kind())
	assert_eq(world.validate().size(), 0)


func test_orders_of_every_kind_fit_in_one_pause() -> void:
	# Before 0.36 the second unlike order of a pause was "unavailable in this simulation".
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _rich()
	for i in 6:
		state.reinforce(db.get_unit(&"archer" if i % 2 else &"pikeman"))
	var runner := _admit(state, "a mixed pause")
	if runner == null:
		return
	var world := runner.world
	var all := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and squad.is_alive() and squad.def.id in [&"archer", &"pikeman"]:
			all.append(squad.id)
	var at := world.siege.court
	var gate := world.siege.fortress.gate_index
	for order: SimCommand in [
		SetFireModeCommand.create(0, all, SimSquad.FireMode.HOLD_FIRE),
		SetFormationCommand.create(0, all, FormationDef.Kind.LOOSE),
		SiegeCommand.create(0, SiegeCommand.Action.OPEN_GATE, gate),
		MoveCommand.create(0, all, at),
		SetStanceCommand.create(0, all, SimSquad.Stance.DEFENSIVE),
		SiegeCommand.create(0, SiegeCommand.Action.CLOSE_GATE, gate),
	]:
		order.tick = world.tick + 1
		var heard := runner.queue_command(order)
		assert_true(heard, "%s: %s" % [order.get_kind(), SiegeRefusal.native()])
	_run(runner, 4)
	assert_eq(runner.live.stopped, "")
	for id in all:
		var squad := world.get_squad(id)
		assert_eq(squad.formation, FormationDef.Kind.LOOSE)
		assert_eq(squad.stance, SimSquad.Stance.DEFENSIVE)


## Relief cavalry and gifts come past the hiring cap: with every barracks full the campaign
## must still open and fight (before 0.37.0 it was refused as a broken file).
func test_gifts_past_a_full_keep_do_not_lose_the_campaign() -> void:
	var state := _rich()
	while state.can_build("barracks"):
		assert_eq(state.build(db, "barracks"), "")
	var def := db.get_unit(&"swordsman")
	while state.roster.size() < state.squad_cap(false):
		state.reinforce(def)
	for gift in 12:
		state.reinforce(def)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null, CampaignCodec.trouble)
	_admit(state, "a keep fuller than full")


## A single company of mercenaries used to refuse the whole expedition (before 0.36.1).
func test_every_squad_for_hire_may_go_on_an_expedition() -> void:
	var state := TrialPowers.open_scene(db, "ridge_pass", StoryFlow.TRIAL_PROFILE).battle
	CampaignLedger.mark_trial(state)
	var kinds := 0
	for kind: StringName in db.units:
		if db.get_unit(kind).is_player_offer():
			state.reinforce(db.get_unit(kind))
			kinds += 1
	assert_true(kinds > 20, "%d kinds" % kinds)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	assert_true(runner.begin_assault(state, GEN), SiegeRefusal.text())
	runner.start(8)
	runner.collect()
	assert_eq(runner.live.stopped, "")
	assert_eq(world.tick, 8)


## The first morning of an F9 report (0.34.0, PR #380): the core refused this very battle.
func test_the_reported_raven_keep_morning_starts_on_the_core() -> void:
	var path := "res://tests/sim/fixtures/f9_034_raven_keep.json"
	var world := BattleSetup.from_replay(db, Replay.from_json(FileAccess.get_file_as_string(path)))
	assert_eq(world.units.size(), 232)
	var session := SiegeSession.start_defense(world, GEN)
	assert_true(session != null, SiegeRefusal.text())
