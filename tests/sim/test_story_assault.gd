extends TestCase

const PHASE := CampaignState.Phase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.director.siege_seconds = 0  # timed by the older term (test_siege_clock has the new one)


func test_lower_lane_dispatch_and_equal_expedition_purses() -> void:
	assert_false(db.story.is_assault(db.story.start))
	assert_false(db.story.is_assault("salt_road"))
	var seen: Array[int] = []
	for id in db.story.order:
		if not db.story.is_assault(id):
			continue
		var state := _state(id)
		var mission := db.story.nodes[id]
		var act := DataConvert.to_int(mission["act"])
		if act not in seen:
			seen.append(act)
		var replay := CampaignBattle.scenario(state, db)
		var config: Dictionary = replay.setup["campaign"]
		var enemy := DataConvert.to_int(config["story_budget"])
		assert_eq(state.duration, 5, id)
		assert_eq(state.gold, enemy * db.rules.economy.expedition_gold_percent / 100, id)
		assert_true(DataConvert.to_bool(replay.setup.get("story_assault")), id)
		assert_false(replay.setup.has("commander"))
		var world := BattleSetup.from_replay(db, replay)
		assert_true(world.assault_player != null, id)
		if world.assault_player != null:
			assert_eq(world.assault_player.starting_gold, state.gold, "live purse: " + id)
		assert_empty(state.audit())
	assert_eq(seen, [1])
	var late := _state("oak_barrier")
	late.day = late.duration
	late.challenge = 1
	StoryAssault.fund(late, db)
	var saved := CampaignCodec.decode(CampaignCodec.encode(late), db)
	assert_true(saved != null, "the last expedition purse round-trips")
	if saved != null:
		assert_eq(saved.gold, late.gold)
		assert_empty(saved.audit())


## 0.41.0: the army marches slower, so its term before the castle is longer, as the enemy's is.
func test_the_term_of_an_assault_grows_with_the_slower_march() -> void:
	var state := _state("ridge_pass")
	var stretched := _world(state).siege.assault_end
	var percent := db.rules.director.story_assault_time_percent
	db.rules.director.story_assault_time_percent = 100
	assert_true(percent > 100)
	assert_eq(stretched, _world(state).siege.assault_end * percent / 100)


func test_player_uses_same_roster_and_only_attackers_get_hardened() -> void:
	var state := _state("ridge_pass")
	state.days_before = 12
	var attack := _world(state)
	var copy := _world(state)
	assert_eq(attack.checksum(), copy.checksum())
	assert_true(attack.attacker_controlled and attack.commander == null)
	assert_eq(attack.alive_count(1), state.fit_count())
	assert_false(attack.assault_player.offers.has(&"orc_raider"))
	assert_false(attack.assault_player.offers.has(&"wyvern"))
	assert_true(attack.assault_player.offers.has(&"archer"))
	assert_true(attack.assault_player.offers.has(&"gendarme"))
	var side := attack.allied_squads(1)[0]
	var foe := attack.allied_squads(0)[0]
	assert_true(side.drill != null and side.drill.damage_percent > 0)
	assert_true(foe.drill == null)
	assert_eq(attack.siege.wall_guard, 0)
	assert_eq(state.hire(db, &"gendarme"), "", "the expedition can hire from the army tab")
	assert_true(not state.hire(db, &"orc_raider").is_empty())
	assert_true(not state.build(db, "barracks").is_empty())
	var defense := _world(_state("salt_road"))
	assert_true(defense.assault_player == null and defense.commander != null)
	assert_false(defense.attacker_controlled)
	var defense_drill := defense.allied_squads(0)[0].drill
	assert_eq(defense_drill.damage_percent, 0, "the expedition's hardening stays on its side")
	assert_eq(defense_drill.guard_percent, SideStats.PLAYER_DEFENSE)
	assert_empty(attack.validate())


func test_engines_stay_parked_obey_orders_and_can_be_replaced() -> void:
	var state := _state("ridge_pass")
	assert_true(CampaignBattle.begin(state, false))
	var world := _world(state)
	var ram := world.siege.machines[0]
	var other := world.siege.machines[1]
	var before := ram.pos
	var other_at := other.pos
	for i in 20:
		world.step()
	assert_eq(ram.pos, before)
	assert_eq(other.pos, other_at)
	var wall := world.siege.fortress
	var target := maxi(0, wall.gate_index - 2)
	var move := AssaultPlayerCommand.order_engine(world.tick + 1, ram.id, target)
	assert_true(world.queue_command(SimCommand.from_dict(move.to_dict())))
	world.step()
	assert_eq(ram.target_section, target)
	assert_true(ram.pos.distance_to(before) > 0.0)
	assert_eq(other.pos, other_at)
	assert_true(world.queue_command(AssaultPlayerCommand.hold_engine(world.tick + 1, ram.id)))
	world.step()
	var held := ram.pos
	world.step()
	assert_eq(ram.pos, held)
	assert_false(world.queue_command(AssaultPlayerCommand.hire_engine(world.tick + 1, &"ram")))
	ram.destroy()
	var price: int = world.assault_player.engine_offers[&"ram"]
	assert_true(world.queue_command(AssaultPlayerCommand.hire_engine(world.tick + 1, &"ram")))
	world.step()
	var replacement := world.siege.machines[-1]
	assert_true(replacement.id != ram.id and replacement.active())
	assert_false(replacement.player_ordered)
	assert_eq(world.assault_player.spent, price)
	assert_empty(world.validate())


func test_live_hire_is_atomic_and_cannot_buy_enemy_squads_or_open_gate() -> void:
	var state := _state("ridge_pass")
	var world := _world(state)
	var assault := world.assault_player
	assault.room = 1
	var price: int = assault.offers[&"archer"]
	assert_false(world.queue_command(AssaultPlayerCommand.hire(1, &"orc_raider")))
	assert_false(world.queue_command(AssaultPlayerCommand.hire(1, &"wyvern")))
	var gate := world.siege.fortress.gate_index
	var open_gate := SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, gate, PackedInt32Array())
	assert_false(world.queue_command(open_gate))
	assert_true(world.queue_command(AssaultPlayerCommand.hire(1, &"archer")))
	assert_true(world.queue_command(AssaultPlayerCommand.hire(1, &"archer")))
	world.step()
	assert_eq(assault.hired.size(), 1)
	assert_eq(assault.spent, price)
	assert_eq(assault.hired[0].team, 1)
	assert_true(assault.hired[0].drill != null)
	assert_empty(world.validate())


func test_enemy_powder_store_and_player_powder_are_independent() -> void:
	var world := _world(_state("ridge_pass"))
	var stock := world.supplies.powder
	var siege := world.siege
	SiegeHazards.damage_powder(world, siege, siege.powder_hp)
	assert_eq(world.assault_player.defender_powder, 0)
	assert_eq(world.supplies.powder, stock)
	assert_false(world.supplies.warehouse_lost)
	var defenders := world.allied_squads(0)
	var gunner := world.spawn_squad(&"arquebusier", 1, Vector2(3000, 400), Vector2.LEFT)
	assert_true(not defenders.is_empty())
	assert_true(BattleSupplies.pay_shot(world, gunner.members[0]))
	assert_eq(world.supplies.powder, stock - db.rules.economy.powder_per_shot)


func test_attack_victory_keeps_army_but_not_occupied_fort_or_purse() -> void:
	var profile := StoryProfile.new()
	profile.completed = PackedStringArray([db.story.start])
	var state := profile.prepare(db, "ridge_pass")
	state.day = state.duration
	StoryAssault.fund(state, db)
	assert_true(CampaignBattle.begin(state, false))
	var world := _world(state)
	var before := JSON.stringify(state.fort)
	world.siege.keep.damage(world, world.siege.keep.hp)
	world.step()
	assert_eq(world.get_winner(), 1)
	assert_true(CampaignBattle.settle(state, world))
	assert_false(CampaignBattle.raid_due(state))
	assert_false(CampaignBattle.begin(state, true))
	assert_eq(JSON.stringify(state.fort), before)
	assert_eq(state.phase, PHASE.VICTORY)
	assert_true(profile.record_victory(db))
	var loaded := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(loaded != null)
	var defense := _state("salt_road")
	profile._carry(defense, db)
	assert_eq(defense.gold, defense.economy.story_base_gold, "expedition gold cannot carry over")
	assert_eq(defense.roster.size(), state.roster.size())
	assert_false(_world(defense).attacker_controlled)


func test_a_breach_consumes_the_deployed_ladder_but_keeps_other_machines() -> void:
	var state := _state("ridge_pass")
	assert_true(CampaignBattle.begin(state, false))
	var world := _world(state)
	var siege := world.siege
	var ram := siege.machines[0]
	var ladder := siege.machines[1]
	var wall := siege.fortress
	var zone := wall.segment(ladder.target_section)
	assert_eq(ladder.profile.id, &"ladder")
	assert_eq(world.assault_player.engine_room(world), 0)
	ladder.state = SiegeMachine.State.ACCESS
	ladder.player_ordered = true
	ram.player_ordered = true
	siege.damage_wall(world, zone, zone.hp)
	world.step()
	assert_true(zone.passable())
	assert_false(ladder.active(), "a deployed ladder does not occupy an engine slot after a breach")
	assert_true(ram.active(), "the undeployed machine can still be retargeted")
	assert_false(ram.player_ordered)
	assert_eq(world.assault_player.engine_room(world), 1)
	assert_true(world.queue_command(AssaultPlayerCommand.hire_engine(world.tick + 1, &"ladder")))
	world.step()
	assert_eq(world.assault_player.engine_room(world), 0)
	assert_eq(siege.machines[-1].profile.id, &"ladder")
	assert_false(siege.machines[-1].player_ordered)
	assert_empty(world.validate())


func _state(mission: String) -> CampaignState:
	var data := db.story.nodes[mission]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(data["seed"]),
		DataConvert.to_int(data["difficulty"]),
		DataConvert.to_int(data["oaths"])
	)
	state.story_id = mission
	state.duration = DataConvert.to_int(data["days"])
	StoryAssault.bind_state(state, db)
	if state.story_assault:
		StoryAssault.fund(state, db)
	return state


func _world(state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
