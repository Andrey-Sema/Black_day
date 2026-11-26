extends SceneTree
## Difficulty survey: a scripted garrison (the same preparation as the story bot in
## tests/sim/test_story.gd, no micro, no hero abilities) plays every story scenario at each
## campaign challenge and reports how often the keep holds.
## The garrison plays worse than a person, so its hold rate is a lower bound for players.
## Usage: godot --headless -s res://tools/difficulty_survey.gd -- [--challenges=-1,0,1] [--every=1]
## The standalone three-day campaign (difficulty = commander level): add --standalone=SEEDS.

const CHALLENGE_NAMES: Dictionary[int, String] = {-1: "Story", 0: "Standard", 1: "Hard"}
const DIFFICULTY_NAMES: Array[String] = ["Recruit", "Veteran", "Oathbound"]

var db: GameDB


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var challenges: Array[int] = [-1, 0, 1]
	var every := 1
	var standalone := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--challenges="):
			challenges.clear()
			for part in arg.trim_prefix("--challenges=").split(","):
				challenges.append(part.to_int())
		elif arg.begins_with("--every="):
			every = maxi(1, arg.trim_prefix("--every=").to_int())
		elif arg.begins_with("--standalone="):
			standalone = maxi(1, arg.trim_prefix("--standalone=").to_int())
	if standalone > 0:
		_standalone(standalone)
		quit()
		return
	print("| Challenge | Keep held | Lost scenarios |")
	print("|---|---:|---|")
	for challenge in challenges:
		var held := 0
		var played := 0
		var lost: PackedStringArray = []
		for index in range(0, db.story.order.size(), every):
			var id := db.story.order[index]
			played += 1
			if _campaign(id, challenge):
				held += 1
			else:
				lost.append(id)
		print(
			(
				"| %s | %d/%d (%d%%) | %s |"
				% [
					CHALLENGE_NAMES.get(challenge, str(challenge)),
					held,
					played,
					held * 100 / played,
					", ".join(lost)
				]
			)
		)
	quit()


func _standalone(seeds: int) -> void:
	print("| Difficulty | Three days held |")
	print("|---|---:|")
	for difficulty in DIFFICULTY_NAMES.size():
		var held := 0
		for seed_id in seeds:
			var state := CampaignState.start(db, 5003 + seed_id * 97, difficulty, 0)
			if _play(state):
				held += 1
		print("| %s | %d/%d |" % [DIFFICULTY_NAMES[difficulty], held, seeds])


func _campaign(id: String, challenge: int) -> bool:
	var row := db.story.nodes[id]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(row["seed"]),
		DataConvert.to_int(row["difficulty"]),
		DataConvert.to_int(row["oaths"])
	)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	state.challenge = challenge
	return _play(state)


func _play(state: CampaignState) -> bool:
	while state.phase != CampaignState.Phase.VICTORY:
		_prepare(state)
		if not CampaignBattle.begin(state, false) or not _battle(state):
			return false
		if CampaignBattle.raid_due(state):
			if not CampaignBattle.begin(state, true) or not _battle(state):
				return false
		state.ransom()
		if not state.advance():
			return false
	return true


func _prepare(state: CampaignState) -> void:
	if not state.buildings.has("smithy"):
		state.build(db, "smithy")
	for section: int in [2, 1, 3, 0, 4]:
		for i in 3:
			CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, section, &"")
	var node: Dictionary = db.story.nodes.get(state.story_id, {})
	if node.get("objective") == "gates":
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 1, &"cannon")
	CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 2, &"cannon")
	CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, 2, &"")
	while state.fit_count() < 22 and state.hire(db, &"archer").is_empty():
		pass
	state.stock("powder")


func _battle(state: CampaignState) -> bool:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if world.front != null and world.front.objective == "sortie":
		_order_sortie(world)
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < world.siege.assault_end:
		world.step()
		if world.front != null and world.front.objective in ["boss", "gates"]:
			if world.tick % (5 * SimWorld.TICK_RATE) == 1:
				_focus_threat(world)
	if world.get_winner() != 0:
		return false
	return CampaignBattle.settle(state, world)


## Same scripted orders as tests/sim/test_story.gd, so the survey measures the tested bot.
static func _order_sortie(world: SimWorld) -> void:
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and not squad.def.is_ranged():
			ids.append(squad.id)
	world.queue_command(
		SiegeCommand.create(1, SiegeCommand.Action.ATTACK_ENGINE, world.front.camp_id, ids)
	)


static func _focus_threat(world: SimWorld) -> void:
	var threat: SiegeMachine
	for machine in world.siege.machines:
		if machine.active() and (threat == null or machine.id == world.front.boss_engine):
			threat = machine
	if threat == null:
		return
	var ids := PackedInt32Array()
	for squad in world.squads:
		if (
			squad.team == 0
			and squad.def.is_ranged()
			and squad.wall_section == threat.target_section
		):
			ids.append(squad.id)
	if not ids.is_empty():
		world.queue_command(
			SiegeCommand.create(world.tick + 1, SiegeCommand.Action.ATTACK_ENGINE, threat.id, ids)
		)
