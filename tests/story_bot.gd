class_name StoryBot
extends RefCounted
## The scripted garrison used by the story content tests (tests/sim/test_story.gd) and by the
## difficulty survey (tools/difficulty_survey.gd). One copy, so the survey always measures the
## tested bot. It prepares the keep the same way every day and gives only scripted orders:
## no micro and no hero abilities, so its hold rate is a lower bound for players.


## Morning preparation: smithy, repairs, cannon towers, archers up to 22 fit soldiers, powder.
static func prepare(db: GameDB, state: CampaignState) -> void:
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
