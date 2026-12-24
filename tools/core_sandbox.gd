extends SceneTree
## What the C++ owner of a battle takes: every building of the campaign, one, several and
## every level, in every Act 1 defence, by day and by night, then crowds and full courtyards.
## Prints the refused cases with the owner's reason (docs/CORE_SANDBOX.md).
## Usage: godot --headless --path . -s res://tools/core_sandbox.gd -- [--scenes=raven_keep]
##   [--ticks=40] [--pairs] (every two kinds together at their highest)
##   [--works] (the fortifications only)

const GEN: int = 9100

var db: GameDB
var ticks: int = 40
var pairs: bool = false
var works_only: bool = false
var passed: int = 0
var failed := PackedStringArray()


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
		elif arg == "--works":
			works_only = true
		elif arg == "--pairs":
			pairs = true
		elif arg.begins_with("--ticks="):
			ticks = arg.trim_prefix("--ticks=").to_int()
	for id: String in db.story.order:
		var node: Dictionary = db.story.nodes[id]
		if DataConvert.to_int(node.get("act", 1)) != 1 or (not only.is_empty() and id not in only):
			continue
		var opened := TrialPowers.open_scene(db, id, StoryFlow.TRIAL_PROFILE)
		if opened == null or opened.battle == null or opened.battle.story_assault:
			continue
		_scene(id)
	print("%d admitted and played, %d refused" % [passed, failed.size()])
	for line in failed:
		print("  REFUSED ", line)
	quit(0 if failed.is_empty() else 1)


func _scene(id: String) -> void:
	if works_only:
		_works(id)
		return
	_try(id, "as authored", {})
	for kind: String in _kinds():
		for count: int in [1, 2, 3, 5]:
			if count > 1 and kind not in CampaignState.COUNTED:
				break
			_try(id, "%s x%d" % [kind, count], {kind: count})
	var all := {}
	for kind: String in _kinds():
		all[kind] = 9
	_try(id, "everything", all)
	_works(id)
	_crowd(id)
	if pairs:
		var kinds := _kinds()
		for i in kinds.size():
			for j in i:
				_try(id, "%s and %s" % [kinds[i], kinds[j]], {kinds[i]: 9, kinds[j]: 9})


func _try(id: String, what: String, wanted: Dictionary) -> void:
	for raid: bool in [false, true]:
		var state := TrialPowers.open_scene(db, id, StoryFlow.TRIAL_PROFILE).battle
		CampaignLedger.mark_trial(state)
		state.earn(CampaignLedger.TRIAL_REASON, 50000)
		var built := 0
		for kind: String in wanted:
			while state.building_count(kind) < DataConvert.to_int(wanted[kind]):
				if kind == "tenement" and not state.can_build(kind):
					if state.build(db, "house") != "":
						break
				if state.build(db, kind) != "":
					break
				built += 1
		if built == 0 and not wanted.is_empty():
			continue
		if CampaignCodec.decode(CampaignCodec.encode(state), db, false, true) == null:
			failed.append("%s, %s: the save does not open again" % [id, what])
			continue
		if raid:
			state.phase = CampaignState.Phase.NIGHT
		if not CampaignBattle.begin(state, raid):
			if not raid:
				failed.append("%s, %s: the campaign does not begin the battle" % [id, what])
			continue
		var reason := play(state)
		var label := "%s, %s%s (%s)" % [id, what, ", raid" if raid else "", str(state.buildings)]
		if reason.is_empty():
			passed += 1
		else:
			failed.append("%s: %s" % [label, reason])


## Fortifications: towers of every kind on the wall and on the ground, traps before the wall and
## in the field, field walls; one of each, then as many as the ground takes, all upgraded.
func _works(id: String) -> void:
	var build := SiegeCommand.Action.BUILD_TOWER
	var trap := SiegeCommand.Action.BUILD_TRAP
	var cases: Array[Array] = []
	for many: int in [1, 24]:
		for field: bool in [false, true]:
			for kind: StringName in db.siege.towers:
				if many == 1 or kind == &"ballista":
					cases.append([build, kind, field, many])
			for kind: StringName in db.siege.traps:
				if many == 1 or kind == &"spikes":
					cases.append([trap, kind, field, many])
			if field:
				cases.append([SiegeCommand.Action.BUILD_WALL, &"", field, many])
	for case: Array in cases:
		var state := _rich(id)
		var built := _fortify(state, case)
		if built == 0:
			continue
		CampaignBattle.begin(state, false)
		var reason := play(state)
		var where := "in the field" if case[2] else "on the wall"
		print("%d %s %s: %s" % [built, case[1], where, reason])
		var label := "%s: %d of %s %s" % [id, built, case[1] if case[1] else &"walls", where]
		if reason.is_empty():
			passed += 1
		else:
			failed.append("%s: %s" % [label, reason])


func _fortify(state: CampaignState, case: Array) -> int:
	var action: SiegeCommand.Action = case[0]
	var kind: StringName = case[1]
	var many: int = case[3]
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	var built := 0
	if not case[2]:
		for section in siege.fortress.segments.size():
			if built < many and CampaignFort.change(state, db, action, section, kind) == "":
				built += 1
				for turn in 2:
					CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, section, kind)
		return built
	var ground := siege.fortress.work_bounds()
	var misses := 0
	for x in range(int(ground.position.x) + 60, int(ground.end.x) - 60, 130):
		for y in range(int(ground.position.y) + 60, int(ground.end.y) - 60, 130):
			if built >= many or misses > 60:
				return built
			if CampaignFort.change(state, db, action, -1, kind, -1, Vector2(x, y)) == "":
				built += 1
			else:
				misses += 1
	return built


func _rich(id: String) -> CampaignState:
	var state := TrialPowers.open_scene(db, id, StoryFlow.TRIAL_PROFILE).battle
	CampaignLedger.mark_trial(state)
	state.earn(CampaignLedger.TRIAL_REASON, 500000)
	for kind: String in ["market", "smithy"]:
		state.build(db, kind)
	state.smithy_crew = 1
	state.metal = db.rules.town.metal_cap
	return state


## A court of a hundred buildings of the highest levels and three thousand men on the field.
func _crowd(id: String) -> void:
	var economy := db.rules.economy
	var kept := [economy.max_barracks, economy.max_building_level]
	economy.max_barracks = 90
	economy.max_building_level = 3
	for men: int in [0, 1500, 3000]:
		var state := TrialPowers.open_scene(db, id, StoryFlow.TRIAL_PROFILE).battle
		CampaignLedger.mark_trial(state)
		state.earn(CampaignLedger.TRIAL_REASON, 9000000)
		for turn in 90:
			for kind in _kinds():
				state.build(db, kind)
		var hired := 0
		var offers: Array[UnitDef] = []
		for kind: StringName in db.units:
			if db.get_unit(kind).is_player_offer():
				offers.append(db.get_unit(kind))
		while hired < men:
			var def := offers[state.roster.size() % offers.size()]
			state.reinforce(def)
			hired += def.squad_size
		CampaignBattle.begin(state, false)
		var stands := (state.fort.get("buildings", []) as Array).size()
		var label := "%s: %d buildings, %d men" % [id, stands, hired]
		var began := Time.get_ticks_msec()
		var reason := play(state)
		print(
			(
				"%s: %s, %d ms"
				% [label, "ok" if reason.is_empty() else reason, Time.get_ticks_msec() - began]
			)
		)
		if reason.is_empty():
			passed += 1
		else:
			failed.append("%s: %s" % [label, reason])
	economy.max_barracks = kept[0]
	economy.max_building_level = kept[1]


func play(state: CampaignState) -> String:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GEN):
		return "not admitted, %s" % SimRoute.refusal(world, true)
	while world.tick < ticks and runner.live.stopped.is_empty():
		runner.start(4)
		runner.collect()
	if not runner.live.stopped.is_empty():
		return runner.live.stopped
	var broken := world.validate()
	return "" if broken.is_empty() else str(broken)


func _kinds() -> Array[String]:
	var kinds: Array[String] = ["warehouse", "castle"]
	kinds.append_array(CampaignBuildings.DEFAULT_PLOTS.keys())
	return kinds
