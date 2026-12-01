class_name StoryBot
extends RefCounted
## The scripted garrison used by the story content tests (tests/sim/test_story.gd) and by the
## difficulty survey (tools/difficulty_survey.gd). One copy, so the survey always measures the
## tested bot. It prepares the keep the same way every day and gives only scripted orders:
## no micro and no hero abilities, so its hold rate is a lower bound for players.

## Towers the bot adds with gold left after its basic preparation, nearest to the gate first.
const SPARE_TOWERS: Array[StringName] = [&"crossbow", &"crossbow", &"arquebus", &"arquebus"]
## Squads it hires after the towers and their upgrades, while gold and room allow.
const SPARE_SQUADS: Array[StringName] = [&"arquebusier", &"archer"]
## Spending the surplus (spend_surplus): gold kept back, the buildings it adds in order (the
## castle twice), and towers further from the gate (offsets from the gate's section).
const SURPLUS_RESERVE: int = 400
const SURPLUS_BUILDINGS: Array[String] = ["castle", "infirmary", "cathedral", "castle", "armory"]
const SURPLUS_SECTIONS: Array[int] = [-3, 3, -4, 4]
const SURPLUS_TOWERS: Array[StringName] = [&"crossbow", &"crossbow", &"arrow", &"arrow"]


## Morning preparation. The basic one (smithy, repairs, cannon towers, archers up to 22 fit
## soldiers, powder) left about half the gold unspent; unless [param thrifty], the bot then
## spends the rest the way a sensible player would: damage towers beside the gate, their
## power upgrades, then shooters. difficulty_survey --bot=thrifty measures the old bot.
static func prepare(db: GameDB, state: CampaignState, thrifty: bool = false) -> void:
	_basic(db, state)
	if not thrifty:
		spend_rest(db, state)


## Spends the gold left after the basic preparation: towers first, then troops.
static func spend_rest(db: GameDB, state: CampaignState) -> void:
	var gate := (state.fort["walls"] as Array).size() / 2
	var sections: Array[int] = [gate - 1, gate + 1, gate - 2, gate + 2]
	var built: Array[int] = []
	for i in sections.size():
		var section := sections[i]
		var action := SiegeCommand.Action.BUILD_TOWER
		if CampaignFort.change(state, db, action, section, SPARE_TOWERS[i]).is_empty():
			built.append(section)
	for section in built:
		CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, section, &"")
	if state.building_count("war_school") == 0:
		state.build(db, "war_school")  # arquebusiers are tier 4 (0.16.0)
	_hire_spares(db, state)
	spend_surplus(db, state)


## Gold still left once the keep is full (0.17.0): the bot used to sit on thousands with no
## room for more squads. A sensible player raises barracks and hires into them, builds the
## castle up and the buildings that help in battle, then towers further from the gate and
## their upgrades, keeping SURPLUS_RESERVE for the next morning's food and repairs.
static func spend_surplus(db: GameDB, state: CampaignState) -> void:
	while state.roster.size() >= state.squad_cap() and _affords(state, "barracks"):
		if not state.build(db, "barracks").is_empty():
			break
		_hire_spares(db, state)
	for kind: String in SURPLUS_BUILDINGS:
		if _affords(state, kind):
			state.build(db, kind)
	var gate := (state.fort["walls"] as Array).size() / 2
	var walls := (state.fort["walls"] as Array).size()
	for i in SURPLUS_SECTIONS.size():
		var section := gate + SURPLUS_SECTIONS[i]
		if section < 0 or section >= walls or state.gold < SURPLUS_RESERVE * 2:
			continue
		var action := SiegeCommand.Action.BUILD_TOWER
		if CampaignFort.change(state, db, action, section, SURPLUS_TOWERS[i]).is_empty():
			CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, section, &"")
	while state.gold >= SURPLUS_RESERVE * 2 and state.stock("mana").is_empty():
		pass  # the market's crystal packs, a few a day
	study(db, state)


static func _hire_spares(db: GameDB, state: CampaignState) -> void:
	for kind in SPARE_SQUADS:
		while state.hire(db, kind).is_empty():
			pass


static func _affords(state: CampaignState, kind: String) -> bool:
	return state.can_build(kind) and state.gold - state.building_price(kind) >= SURPLUS_RESERVE


static func _basic(db: GameDB, state: CampaignState) -> void:
	if not state.buildings.has("market"):
		state.build(db, "market")  # food for the garrison (0.17.0): hungry, it fights at -20%
	if not state.buildings.has("smithy"):
		state.build(db, "smithy")
	var gate := (state.fort["walls"] as Array).size() / 2
	for section: int in [gate, gate - 1, gate + 1, gate - 2, gate + 2]:
		for i in 3:
			CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, section, &"")
	var node: Dictionary = db.story.nodes.get(state.story_id, {})
	if node.get("objective") == "gates":
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, gate - 1, &"cannon")
	CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, gate, &"cannon")
	CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, gate, &"")
	while state.fit_count() < 22 and state.hire(db, &"archer").is_empty():
		pass
	state.stock("powder")


## Keep works bought with [param renown] the way the bot spends it: one rank at a time in
## turn, artillery first, then masonry, then the garrison.
static func buy_keep(rules: KeepRules, renown: int) -> Dictionary:
	var ranks := {}
	var left := renown
	var bought := true
	while bought:
		bought = false
		for branch: String in ["artillery", "masonry", "garrison"]:
			var cost := KeepWorks.next_cost(rules, ranks, branch)
			if cost > 0 and cost <= left:
				ranks[branch] = KeepWorks.rank(ranks, branch) + 1
				left -= cost
				bought = true
	return ranks


## Doctrine ranks the bot studies with the crystals it holds (0.18.0): one rank at a time in
## turn, the army first, then the Science of Lies, the castle, the house and the ledger.
static func study(db: GameDB, state: CampaignState) -> void:
	var bought := true
	while bought:
		bought = false
		for branch: String in ["war", "lies", "castle", "house", "ledger"]:
			if Doctrine.buy(state, db, branch).is_empty():
				bought = true


## Crystals a player holds before scene [param id] after winning every scene before it in
## the story order with a good rating: the start, the victories, bosses, the story's mana
## rewards and one crystal a day from enemy mages and flyers (no market purchases).
static func crystals_before(db: GameDB, id: String) -> int:
	var rules := db.rules.doctrine
	var crystals := rules.start_crystals
	for earlier in db.story.order:
		if earlier == id:
			break
		var row: Dictionary = db.story.nodes[earlier]
		var days := DataConvert.to_int(row["days"])
		crystals += days * (rules.victory_crystals[1] + 1)
		crystals += rules.boss_crystals if DataConvert.to_bool(row.get("boss")) else 0
		crystals += rules.relic_crystals if str(row.get("reward")) == "mana" else 0
	return crystals


## Renown a player has before scene [param id] after winning every scene before it in the
## story order (one per scene, one more for a boss).
static func renown_before(db: GameDB, id: String) -> int:
	var renown := 0
	for earlier in db.story.order:
		if earlier == id:
			break
		var row: Dictionary = db.story.nodes[earlier]
		renown += 1 + int(DataConvert.to_bool(row.get("boss")))
	return renown


## Plays the battle [param state] has begun until it ends or its deadline passes and returns
## the finished world; the caller checks the winner and settles the campaign.
static func fight(db: GameDB, state: CampaignState) -> SimWorld:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if world.front != null and world.front.objective == "sortie":
		order_sortie(world)
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < world.siege.assault_end:
		world.step()
		if world.front != null and world.front.objective in ["boss", "gates"]:
			if world.tick % (5 * SimWorld.TICK_RATE) == 1:
				focus_threat(world)
	return world


static func order_sortie(world: SimWorld) -> void:
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and not squad.def.is_ranged():
			ids.append(squad.id)
	world.queue_command(
		SiegeCommand.create(1, SiegeCommand.Action.ATTACK_ENGINE, world.front.camp_id, ids)
	)


static func focus_threat(world: SimWorld) -> void:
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
