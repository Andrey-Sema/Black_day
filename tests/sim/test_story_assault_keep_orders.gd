extends TestCase

const KEY := "expedition_keep_orders_v1"

var db: GameDB
var replay: Replay
var world: SimWorld
var ours: SimSquad
var routed: SimSquad


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	CampaignBattle.begin(state, false)
	replay = CampaignBattle.scenario(state, db)
	world = BattleSetup.from_replay(db, replay)
	var point := Vector2(2720, 213)
	ours = world.spawn_squad(&"swordsman", 1, point, Vector2.LEFT, 1)
	routed = world.spawn_squad(&"swordsman", 0, point + Vector2(39, 0), Vector2.RIGHT, 1)
	_march(world, ours, world.siege.keep.point)
	world.tick = SquadAI.RETARGET_PERIOD - ours.retarget_phase


func test_keep_order_skips_routed_targets_but_fights_active_threat() -> void:
	routed.routed = true
	assert_true(SquadAI._target_squad(world, ours, false) == null)
	var active := world.spawn_squad(&"swordsman", 0, ours.anchor + Vector2(85, 0), Vector2.RIGHT, 1)
	assert_true(SquadAI._target_squad(world, ours, false) == active)


func test_keep_order_drops_cached_target_before_next_retarget() -> void:
	assert_true(SquadAI._target_squad(world, ours, false) == routed)
	world.tick += 1
	routed.routed = true
	SquadAI._decide(world, ours)
	assert_eq(ours.target_squad_id, -1)
	assert_eq(ours.mode, SimSquad.Mode.ADVANCE)


func test_explicit_attack_and_other_destinations_can_chase_routed_targets() -> void:
	routed.routed = true
	_march(world, ours, world.siege.keep.point + Vector2(world.siege.keep.radius + 1.0, 0))
	assert_true(SquadAI._target_squad(world, ours, false) == routed)
	ours.order_point = world.siege.keep.point
	ours.order = SimSquad.Order.ATTACK
	ours.order_target_id = routed.id
	SquadAI._decide(world, ours)
	assert_eq(ours.target_squad_id, routed.id)


func test_legacy_json_keeps_old_targeting_and_defenders_are_unaffected() -> void:
	assert_true(replay.setup.has(KEY))
	replay.setup.erase(KEY)
	var old := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	var legacy := old.spawn_squad(&"swordsman", 1, ours.anchor, Vector2.LEFT, 1)
	var enemy := old.spawn_squad(&"swordsman", 0, routed.anchor, Vector2.RIGHT, 1)
	_march(old, legacy, old.siege.keep.point)
	enemy.routed = true
	old.tick = SquadAI.RETARGET_PERIOD - legacy.retarget_phase
	assert_true(SquadAI._target_squad(old, legacy, false) == enemy)

	_march(world, routed, world.siege.keep.point)
	ours.routed = true
	world.tick = SquadAI.RETARGET_PERIOD - routed.retarget_phase
	assert_true(SquadAI._target_squad(world, routed, false) == ours)


func test_queued_group_order_keeps_original_intent_for_offset_squads() -> void:
	var ids := PackedInt32Array()
	var group: Array[SimSquad] = []
	for i in 5:
		var squad := world.spawn_squad(
			&"swordsman", 1, ours.anchor + Vector2(0, i * 70.0), Vector2.LEFT
		)
		ids.append(squad.id)
		group.append(squad)
		squad.issue(SquadOrder.new(SimSquad.Order.MOVE, squad.anchor, Vector2.LEFT), false)
	var keep := world.siege.keep
	var attack := AttackMoveCommand.create(1, ids, keep.point, FormationPlan.Arrangement.LINE, true)
	attack = AttackMoveCommand.from_dict(attack.to_dict())
	attack.apply(world)

	var offsets := 0
	for squad in group:
		assert_eq(squad.order, SimSquad.Order.MOVE)
		assert_false(squad.order_prioritize_keep)
		assert_eq(squad.order_queue.size(), 1)
		assert_true(squad.order_queue[0].prioritize_keep)
		squad.finish_order()
		squad.start_queued_order()
		assert_true(squad.order_prioritize_keep)
		if squad.order_point.distance_squared_to(keep.point) > keep.radius * keep.radius:
			offsets += 1
			squad.target_squad_id = routed.id
			routed.routed = true
			world.tick = SquadAI.RETARGET_PERIOD - squad.retarget_phase + 1
			assert_true(SquadAI._target_squad(world, squad, false) == null)
		squad.finish_order()
		assert_false(squad.order_prioritize_keep)
	assert_true(offsets > 0)


func _march(in_world: SimWorld, squad: SimSquad, point: Vector2) -> void:
	AttackMoveCommand.create(1, PackedInt32Array([squad.id]), point).apply(in_world)
