extends TestCase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_flying_and_tunneling_use_distinct_crossings() -> void:
	var world := _battle("horde", "rain", "gates")
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var outside := wall.face(gate, 1, 22)
	var inside := wall.face(gate, 0, 34)
	var harpy := world.spawn_squad(&"harpy", 1, outside, Vector2.LEFT)
	var tunnel := world.spawn_squad(&"tunneler", 1, outside, Vector2.LEFT)
	tunnel.assault_lane = gate.index
	assert_eq(world.siege.anchor_step(harpy, inside), inside)
	assert_true(world.siege.anchor_step(tunnel, inside) != inside)
	assert_true(world.front.tunnel(world, tunnel))
	world.tick = tunnel.tunnel_ready
	assert_false(world.front.tunnel(world, tunnel))
	assert_eq(world.siege.anchor_step(tunnel, inside), inside)


func test_necromancer_consumes_corpses_and_respects_cap() -> void:
	var world := _battle("undead", "winter", "hold")
	var at := Vector2(1470, 148)
	world.spawn_squad(&"necromancer", 1, at, Vector2.LEFT)
	world.add_corpse(SimCorpse.new(at, db.get_unit(&"militia"), 0, 0))
	world.tick = SimWorld.TICK_RATE
	world.front.update(world)
	assert_eq(world.front.raised, 1)
	assert_eq(world.corpses.size(), 0)
	assert_eq(world.squads.back().def.id, &"risen")
	world.front.raised = world.front.raise_limit(world)
	world.add_corpse(SimCorpse.new(at, db.get_unit(&"militia"), 0, 0))
	world.front.update(world)
	assert_eq(world.corpses.size(), 1)


func test_two_gates_and_boss_victory_require_the_objectives() -> void:
	var world := _battle("horde", "wind", "gates")
	var wall := world.siege.fortress
	var frontage_gates := wall.segments.filter(func(piece: SiegeSegment) -> bool: return piece.gate)
	assert_eq(frontage_gates.size(), 2)
	if frontage_gates.size() != 2:
		return
	var second: SiegeSegment = (
		frontage_gates[1] if frontage_gates[0].index == wall.gate_index else frontage_gates[0]
	)
	var open := SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, second.index)
	assert_eq(open.validate(world), "")
	open.apply(world)
	assert_true(second.passable())
	for section in wall.segments:
		if section.gate:
			section.hp = 0
	assert_false(world.front.objective_met(world))
	var beast := _battle("beasts", "fog", "boss", true)
	beast.step()
	var dragon := beast.get_squad(beast.front.boss_squad)
	assert_true(dragon != null and dragon.def.id == &"dragon")
	assert_false(beast.front.objective_met(beast))
	Combat.apply_damage(beast, dragon.members[0], 5000, dragon.anchor)
	beast.step()
	assert_true(beast.front.objective_met(beast))


func test_weather_is_seeded_and_replayed() -> void:
	var original := _replay("empire", "rain", "hold", false)
	var west := BattleSetup.from_replay(db, original)
	var east := BattleSetup.from_replay(db, Replay.from_json(original.to_json()))
	for tick in 135:
		west.step()
		east.step()
	assert_eq(west.checksum(), east.checksum())
	assert_true(west.front.speed(Vector2(1300, 80), Rect2(0, 0, 2000, 640)) < 1.0)
	var allowed := 0
	for i in 30:
		allowed += int(west.front.firearm_ready(west))
	assert_true(allowed > 0 and allowed < 30)


func _battle(faction: String, weather: String, goal: String, boss: bool = false) -> SimWorld:
	return BattleSetup.from_replay(db, _replay(faction, weather, goal, boss))


func _replay(faction: String, weather: String, goal: String, boss: bool) -> Replay:
	var state := CampaignState.start(db, 23, 1, 0)
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	settings.merge(
		{"faction": faction, "weather": weather, "terrain": "ford", "objective": goal, "boss": boss}
	)
	return replay


## Bug: a cannon tower paid its powder before the rain misfire check, so every misfire burned
## powder for no shot (shooters already checked first).
func test_a_cannon_misfire_in_the_rain_keeps_the_powder() -> void:
	var world := _battle("horde", "rain", "hold")
	var siege := world.siege
	var cannon: SiegeTower
	for tower: SiegeTower in siege.towers.values():
		if tower.profile.id == &"cannon":
			cannon = tower
	# Straight ahead of the cannon: since 0.21.0 it fires only into its sector.
	var ahead := cannon.point(siege.fortress) + Vector2(200.0, 0.0)
	world.spawn_squad(&"militia", 1, ahead, Vector2.LEFT)
	world.front.weather_rules.rain_misfire_chance = 1.0
	var powder := world.supplies.powder
	SiegeWarfare._tower(world, siege, cannon)
	assert_eq(world.supplies.powder, powder, "a misfire costs no powder")
	assert_true(siege.shots.is_empty())
	world.front.weather_rules.rain_misfire_chance = 0.0
	SiegeWarfare._tower(world, siege, cannon)
	assert_eq(world.supplies.powder, powder - db.rules.economy.powder_per_cannon)
	assert_eq(siege.shots.size(), 1)
