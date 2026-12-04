extends SceneTree
## Same-seed campaign raids with and without three extra rampart crossbow squads.
## Run with: godot --headless -s res://tools/night_raid_survey.gd


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for difficulty: int in [0, 1, 2]:
		for guarded: bool in [false, true]:
			var state := CampaignState.start(db, 56, difficulty, AssaultDirector.Oath.NIGHT_RAIDS)
			state.day = 2
			state.phase = CampaignState.Phase.NIGHT
			CampaignBattle.begin(state, true)
			var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
			var wall := world.siege.fortress
			if guarded:
				for offset: int in [-1, 0, 1]:
					var site := wall.segments[wall.gate_index + offset]
					var squad := world.spawn_squad(
						&"crossbowman", 0, wall.face(site, 0, 55.0), Vector2.RIGHT
					)
					world.siege.mount(world, squad, site)
			world.step()
			var count := 0
			for squad in world.squads:
				count += int(squad.team == 1)
			var budget := world.commander.budget
			var spent := world.commander.spent
			var machines := world.siege.machines.size()
			var smoke_at := -1
			var smoke_depth := -1
			var penetrated := 0
			for step in world.siege.assault_end + 1:
				if world.get_winner() != SimWorld.NO_WINNER:
					break
				world.step()
				if smoke_at < 0 and world.commander.smoke_until > 0:
					smoke_at = world.tick
					smoke_depth = roundi(world.commander.smoke.x - wall.x)
				if step % 20 == 0:
					var past := 0
					for soldier in world.units:
						past += int(
							soldier.team == 1 and soldier.pos.x < wall.x - 28.0 and soldier.z == 0
						)
					penetrated = maxi(penetrated, past)
			var gaps := 0
			for section in wall.segments:
				gaps += int(section.hp == 0)
			print(
				"raid ",
				difficulty,
				" guard=",
				guarded,
				" spend=",
				spent,
				"/",
				budget,
				" squads=",
				count,
				" machines=",
				machines,
				" smoke=",
				smoke_at,
				" depth=",
				smoke_depth,
				" gaps=",
				gaps,
				" inside=",
				penetrated,
				" keep=",
				world.siege.keep.hp,
				" winner=",
				world.get_winner(),
				" ticks=",
				world.tick,
				" hash=",
				world.checksum()
			)
	quit()
