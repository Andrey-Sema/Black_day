extends TestCase
## Rank I keeps the landmark defended without adding invisible, recruitable soldiers.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _world() -> SimWorld:
	var world := SimWorld.new(_db, 37, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	return world


func test_raised_keep_uses_real_rooftop_arrows_not_spawned_archers() -> void:
	var world := _world()
	var keep := world.siege.keep
	keep.raise(world, 1, true)
	assert_eq(keep.max_hp, 2050)
	assert_eq(world.squads.size(), 1)
	var guard := world.squads[0]
	assert_eq(guard.def.id, &"halberdier")
	assert_eq(guard.def.tier, 4)
	var foe := world.spawn_squad(&"militia", 1, keep.point + Vector2(130, 0), Vector2.LEFT, 1)
	assert_true(foe != null)
	keep.update(world)
	assert_eq(world.projectiles.active.size(), 4)
	var origins: Dictionary[Vector2, int] = {}
	for shot in world.projectiles.active:
		assert_eq(shot.shooter_def.id, &"archer")
		assert_eq(shot.team, 0)
		assert_true(shot.origin_height > 0.0, "arrows start above the battlefield")
		origins[shot.origin] = origins.get(shot.origin, 0) + 1
	assert_eq(origins.size(), 2)
	for origin: Vector2 in origins:
		assert_eq(origins[origin], 2)
	var interval := _db.get_unit(&"archer").attack_interval_ticks
	world.tick = interval - 1
	keep.update(world)
	assert_eq(world.projectiles.active.size(), 4, "two archer attacks per ready tower")
	world.tick += 1
	keep.update(world)
	assert_eq(world.projectiles.active.size(), 8, "uses archer cadence")
	keep.damage(world, keep.max_hp)
	world.tick += interval
	keep.update(world)
	assert_eq(world.projectiles.active.size(), 8, "ruined battlements cannot shoot")


func test_rank_one_guard_only_reacts_near_the_keep_and_rejects_player_orders() -> void:
	var world := _world()
	var keep := world.siege.keep
	keep.raise(world, 1, true)
	var guard := world.squads[0]
	var spot := guard.anchor
	var selection := Selection.new(0)
	for member in guard.members:
		assert_false(member.player_selectable)
	selection.select_rect(world.units, world.bounds, Transform2D.IDENTITY, 1.0, false)
	assert_true(selection.ids().is_empty())
	var ids := PackedInt32Array([guard.id])
	assert_false(world.queue_command(MoveCommand.create(4, ids, spot + Vector2.RIGHT * 100.0)))
	var far := world.spawn_squad(&"militia", 1, keep.point + Vector2.RIGHT * 440.0, Vector2.LEFT, 1)
	world.tick = posmod(-guard.retarget_phase, SquadAI.RETARGET_PERIOD)
	SquadAI.update(world, guard)
	assert_eq(guard.anchor, spot, "it does not join the general field battle")
	assert_eq(guard.target_squad_id, -1)
	var near := world.spawn_squad(&"militia", 1, keep.point + Vector2(95.0, 54.0), Vector2.LEFT, 1)
	SquadAI.update(world, guard)
	assert_eq(guard.target_squad_id, near.id)
	assert_true(guard.anchor.distance_to(near.anchor) < spot.distance_to(near.anchor))
	near.routed = true
	SquadAI.update(world, guard)
	assert_eq(guard.target_squad_id, -1, "does not pursue fleeing enemies")
	assert_true(far.is_alive())


func test_new_campaign_configuration_gets_two_slots_with_one_reserved() -> void:
	var state := CampaignState.start(_db, 37, 0, 0)
	var cap := state.squad_cap()
	assert_eq(state.build(_db, "castle"), "")
	assert_eq(state.squad_cap(), cap + 1, "second physical place is used by castle guard")
	var replay := CampaignBattle.scenario(state, _db)
	var world := BattleSetup.from_replay(_db, replay)
	var guards := 0
	for squad in world.squads:
		if squad.autonomous_guard:
			guards += 1
			assert_false(
				squad.id in world.supplies.deployment.values(), "not a hireable roster entry"
			)
	assert_eq(guards, 1)
	assert_true(world.siege.keep.defense != null)
	var old: Dictionary = replay.setup["campaign"]
	old.erase("keep_defense")
	var legacy := BattleSetup.from_replay(_db, replay)
	assert_true(legacy.siege.keep.defense == null)
	assert_eq(legacy.squads[0].def.id, &"archer")
	assert_eq(legacy.squads[1].def.id, &"archer")
