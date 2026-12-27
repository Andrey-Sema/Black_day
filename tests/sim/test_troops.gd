extends TestCase
## Troops (0.14.0): routed squads rally, medics tend the wounded, loose ranks blunt missiles,
## and the garrison answers siege engines on its own (GarrisonWatch).

const FIELD := BattleSetup.FIELD
const ACTION := SiegeCommand.Action

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 41, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege
	_world.morale = BattleMorale.new()
	_wall = _siege.fortress


# Before 0.14.0 nothing ever cleared SimSquad.routed: a broken squad ran off the field.
func test_routed_defender_rallies_and_returns_to_its_wall_section() -> void:
	var section := _wall.segments[1]
	var line := _spawn(&"swordsman", _wall.face(section, 0, 18))
	_siege.mount(_world, line, section)
	_spawn(&"militia", Vector2(2700, 590), 1)
	line.shock = 300
	_world.morale.assess(_world, line)
	assert_true(line.routed)
	line.broken = false  # the blow is only a way to rout it: not broken for good
	assert_eq(line.wall_section, -1)
	assert_eq(line.post_section, section.index)
	var rallied_at := -1
	for unused in SimWorld.TICK_RATE * 20:
		_world.step()
		if rallied_at < 0 and not line.routed:
			rallied_at = _world.tick
		if line.wall_section == section.index:
			break
	assert_true(rallied_at > 0, "the squad rallied")
	assert_eq(line.rallies, 1)
	assert_eq(line.members.size(), line.def.squad_size, "nobody left the field")
	assert_eq(line.wall_section, section.index, "back on its wall section")
	assert_true("A routed squad rallies" in _siege.warning_log)
	assert_empty(_world.validate())


func test_rally_needs_calm_and_comes_sooner_near_a_banner() -> void:
	var troops := _db.rules.troops
	var line := _spawn(&"swordsman", Vector2(700, 300))
	var enemy := _spawn(&"militia", Vector2(800, 300), 1)
	_rout(line)
	BattleMorale.recover(_world, line, troops.rally_ticks * 3)
	assert_true(line.routed, "an enemy within rally_distance keeps it running")
	assert_eq(line.rally_calm, 0)
	enemy.anchor = Vector2(2900, 300)
	BattleMorale.recover(_world, line, troops.rally_ticks - 1)
	assert_true(line.routed)
	BattleMorale.recover(_world, line, 1)
	assert_false(line.routed)
	assert_true(line.rally_until > _world.tick, "steadied after rallying")
	var other := _spawn(&"swordsman", Vector2(700, 450))
	_spawn(&"standard", Vector2(700, 520))
	_rout(other)
	BattleMorale.recover(_world, other, ceili(troops.rally_ticks / 2.0))
	assert_false(other.routed, "a banner nearby doubles the pace")


# Playtest 0.26.0: the banner and the drum did the same thing. The banner steadies
# hardest beside it; the drum is weaker but carries further, steadying and rallying farther off.
func test_drums_carry_further_than_a_banner_for_less_resolve() -> void:
	var morale := _db.rules.morale
	assert_true(morale.drum_range > morale.support_range)
	assert_true(morale.drum_support < morale.banner_support)
	var between := (morale.support_range + morale.drum_range) * 0.5
	var resolve: Dictionary[StringName, int] = {}
	for kind: StringName in [&"", &"standard", &"drummer"]:
		_world = SimWorld.new(_db, 41, FIELD)
		_world.morale = BattleMorale.new()
		var line := _spawn(&"swordsman", Vector2(700, 300))
		if kind != &"":
			_spawn(kind, Vector2(700, 300 + between))
		_world.morale.assess(_world, line)
		resolve[kind] = line.resolve
	assert_eq(resolve[&"standard"], resolve[&""], "a banner does not reach that far")
	assert_eq(resolve[&"drummer"], resolve[&""] + morale.drum_support, "the drums do")
	# Close by, the banner steadies more than the drum.
	for kind: StringName in [&"standard", &"drummer"]:
		_world = SimWorld.new(_db, 41, FIELD)
		_world.morale = BattleMorale.new()
		var line := _spawn(&"swordsman", Vector2(700, 300))
		_spawn(kind, Vector2(700, 300 + morale.support_range * 0.5))
		_world.morale.assess(_world, line)
		resolve[kind] = line.resolve
	assert_true(resolve[&"standard"] > resolve[&"drummer"])
	# A routed squad out of the banner's reach rallies faster within the drums'.
	_world = SimWorld.new(_db, 41, FIELD)
	_world.morale = BattleMorale.new()
	var routed := _spawn(&"swordsman", Vector2(700, 300))
	_spawn(&"drummer", Vector2(700, 300 + between))
	_rout(routed)
	BattleMorale.recover(_world, routed, ceili(_db.rules.troops.rally_ticks / 2.0))
	assert_false(routed.routed, "the drums double the rally pace from afar")


func test_morale_uses_current_anchors_including_the_exact_ranges_across_cells() -> void:
	var rules := _db.rules.morale
	var line := _spawn(&"swordsman", Vector2(1024, 512))
	_world.morale.assess(_world, line)
	var base := line.resolve
	for i in 40:
		_world.spawn_squad(&"militia", i % 2, Vector2(2600, 300 + i), Vector2.RIGHT, 1)
	var banner := _spawn(&"standard", line.anchor - Vector2(rules.support_range, 0))
	var drums := _spawn(&"drummer", line.anchor + Vector2(rules.drum_range, 0))
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, base + rules.banner_support + rules.drum_support)
	banner.anchor.x -= 0.25
	drums.anchor.x += 0.25
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, base, "nearby grid cells do not extend either range")
	drums.anchor.x = 100
	banner.anchor.x = 2700
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, base)
	banner.anchor = line.anchor
	banner.routed = true
	var enemy := _spawn(&"wight", line.anchor + Vector2(rules.support_range, 0), 1)
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, base - rules.fear_pressure, "new enemy, no routed support")
	banner.routed = false
	enemy.anchor.x += 0.25
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, base + rules.banner_support, "a rallied banner counts immediately")


func test_morale_support_can_outreach_the_drums_and_order_auras_are_independent() -> void:
	var rules := _db.rules.morale
	rules.support_range = 284.0
	rules.drum_range = 128.0
	var line := _spawn(&"swordsman", Vector2(260, 380))
	for i in 36:
		_world.spawn_squad(&"militia", 1, Vector2(2700, 200 + i), Vector2.LEFT, 1)
	_world.morale.assess(_world, line)
	var base := line.resolve
	var drum := _spawn(&"drummer", line.anchor + Vector2(rules.support_range, 0))
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, base + rules.drum_support)
	drum.anchor.x += 0.25
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, base, "outside the larger normal support radius")
	var priest := _spawn(&"patriarch", line.anchor + Vector2(400, 0))
	_world.morale.assess(_world, line)
	assert_true(line.resolve > base, "an order can bless outside morale support")
	priest.routed = true
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, base)


func test_morale_rechecks_leaders_and_blessings_when_the_roster_changes() -> void:
	var line := _spawn(&"swordsman", Vector2(700, 380))
	for i in 40:
		_world.spawn_squad(&"militia", 1, Vector2(2500, 200 + i), Vector2.LEFT, 1)
	var period := _db.rules.morale.check_ticks
	_world.tick = period - line.id % period
	_world.morale.update(_world)
	var base := line.resolve
	assert_false(line.led)
	var hero := _spawn(&"captain", line.anchor)
	var priest := _spawn(&"patriarch", line.anchor + Vector2(400, 0))
	_world.tick += period
	_world.morale.update(_world)
	assert_true(line.led)
	var boosted := line.resolve
	_world.morale.assess(_world, line)
	assert_eq(line.resolve, boosted, "the same result with a full list of orders")
	priest.anchor.x += 0.25
	_world.tick += period
	_world.morale.update(_world)
	assert_true(line.resolve < boosted and line.resolve > base)
	hero.routed = true
	priest.anchor = line.anchor
	priest.routed = true
	_world.tick += period
	_world.morale.update(_world)
	assert_false(line.led)
	assert_eq(line.resolve, base)
	hero.routed = false
	priest.routed = false
	_world.tick += period
	_world.morale.update(_world)
	assert_true(line.led)
	assert_eq(line.resolve, boosted)


func test_rally_attackers_switch_and_rallies_are_limited() -> void:
	var attacker := _spawn(&"militia", Vector2(2000, 300), 1)
	_rout(attacker)
	assert_eq(_db.rules.troops.rally_attackers, 1, "attackers of a fortress rally too (0.14.2)")
	assert_true(BattleMorale.may_rally(_world, attacker))
	_db.rules.troops.rally_attackers = 0
	assert_false(BattleMorale.may_rally(_world, attacker), "switched off: only defenders rally")
	var line := _spawn(&"swordsman", Vector2(700, 300))
	_rout(line)
	assert_true(BattleMorale.may_rally(_world, line))
	line.rallies = _db.rules.troops.rally_limit
	assert_false(BattleMorale.may_rally(_world, line))
	_world.siege = null
	attacker.rallies = 0
	assert_true(BattleMorale.may_rally(_world, attacker), "field armies rally on both sides")


func test_hero_rally_calls_back_routed_squads_in_reach() -> void:
	var line := _spawn(&"swordsman", Vector2(700, 300))
	var far := _spawn(&"swordsman", Vector2(700, 600))
	var hero := _spawn(&"captain", Vector2(760, 300))
	_spawn(&"militia", Vector2(800, 330), 1)
	_rout(line)
	_rout(far)
	HeroCommand.create(_world.tick + 1, hero.id).apply(_world)
	assert_false(line.routed, "rallied at once, enemy or not")
	assert_true(far.routed, "out of the hero's reach")


func test_each_medic_tends_the_most_wounded_soldier_in_field_battles() -> void:
	var world := SimWorld.new(_db, 5, FIELD)
	var line := world.spawn_squad(&"swordsman", 0, Vector2(800, 300), Vector2.RIGHT)
	var medics := world.spawn_squad(&"medic", 0, Vector2(760, 300), Vector2.RIGHT)
	var heal := _db.rules.troops.medic_heal
	var hp: Array[int] = [20, 35, 50, 65, 80]
	for i in hp.size():
		line.members[i].hp = hp[i]
	var ticks := 0
	while ticks < _db.rules.troops.medic_interval_ticks:
		world.step()
		ticks += 1
	assert_eq(medics.members.size(), 4, "four medics (0.17.0)")
	for i in 4:
		assert_eq(line.members[i].hp, hp[i] + heal, "the most wounded first, one each")
	assert_eq(line.members[4].hp, hp[4], "four medics, four patients a round")


func test_medics_do_not_reach_soldiers_on_another_level() -> void:
	var section := _wall.segments[1]
	var line := _spawn(&"swordsman", _wall.face(section, 0, 18))
	_siege.mount(_world, line, section)
	var medics := _spawn(&"medic", _wall.face(section, 0, 30))
	line.members[0].hp = 30
	for unused in _db.rules.troops.medic_interval_ticks:
		FieldMedic.treat(_world, medics)
		_world.tick += 1
	assert_eq(line.members[0].hp, 30)


func test_loose_ranks_take_less_missile_damage_and_cost_resolve() -> void:
	var loose: FormationDef = _db.formations[FormationDef.Kind.LOOSE]
	assert_true(loose.projectile_damage < 1.0)
	var tight := _spawn(&"swordsman", Vector2(700, 200))
	var spread := _spawn(&"swordsman", Vector2(700, 400))
	SetFormationCommand.create(1, [spread.id], FormationDef.Kind.LOOSE).apply(_world)
	assert_near(spread.projectile_damage_factor, loose.projectile_damage)
	_world.morale.assess(_world, tight)
	_world.morale.assess(_world, spread)
	assert_eq(tight.resolve - spread.resolve, _db.rules.troops.loose_resolve_penalty)


func test_garrison_pushes_a_landed_ladder_after_a_delay() -> void:
	var section := _wall.segments[1]
	var line := _spawn(&"pikeman", _wall.face(section, 0, 18))
	_siege.mount(_world, line, section)
	_spawn(&"militia", Vector2(2700, 590), 1)
	var ladder := _landed(&"ladder", section.index)
	_run(_db.rules.troops.push_delay_ticks - 1)
	assert_eq(ladder.state, SiegeMachine.State.ACCESS, "not before the delay")
	assert_eq(ladder.heat_until, 0, "a ladder it will push is not set alight")
	_run(_db.rules.troops.response_ticks + 1)
	assert_eq(ladder.state, SiegeMachine.State.DESTROYED)
	assert_true(line.engine_ready > _world.tick, "the squad rests after a push")


func test_aggressive_or_busy_squads_leave_engines_to_the_player() -> void:
	var section := _wall.segments[1]
	var line := _spawn(&"pikeman", _wall.face(section, 0, 18))
	_siege.mount(_world, line, section)
	line.stance = SimSquad.Stance.AGGRESSIVE
	var ladder := _landed(&"ladder", section.index)
	ladder.ready_at -= _db.rules.troops.push_delay_ticks
	assert_false(GarrisonWatch.watching(_world, line))
	line.stance = SimSquad.Stance.HOLD_GROUND
	assert_true(GarrisonWatch.watching(_world, line))
	_siege.tasks[line.id] = SiegeTask.new(ACTION.MOUNT, section.index)
	assert_false(GarrisonWatch.watching(_world, line), "a player's task comes first")


func test_garrison_sets_a_working_ram_alight_and_sappers_countermine() -> void:
	_db.rules.troops.auto_ignite = 1  # off in the data, see TroopRules.auto_ignite
	var gate := _wall.segments[_wall.gate_index]
	var archers := _spawn(&"archer", _wall.face(gate, 0, 18))
	_siege.mount(_world, archers, gate)
	_spawn(&"militia", Vector2(2700, 590), 1)
	var ram := _engine(&"ram", gate.index)
	ram.state = SiegeMachine.State.WORK
	ram.ready_at = 100000
	var section := _wall.segments[1]
	var sapper := _spawn(&"sapper", _wall.face(section, 0, 120))
	sapper.stance = SimSquad.Stance.DEFENSIVE
	var miner := _engine(&"miner", section.index)
	miner.state = SiegeMachine.State.WORK
	miner.ready_at = 100000
	_run(SimWorld.TICK_RATE * 10)
	assert_true(ram.heat_until > 0, "the ram was set alight")
	assert_eq(miner.state, SiegeMachine.State.DESTROYED, "the sappers dug against the mine")
	assert_empty(_world.validate())


func _spawn(kind: StringName, point: Vector2, team: int = 0) -> SimSquad:
	var squad := _world.spawn_squad(kind, team, point, Vector2.RIGHT if team == 0 else Vector2.LEFT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	return squad


func _rout(squad: SimSquad) -> void:
	squad.shock = 300
	_world.morale.assess(_world, squad)
	assert_true(squad.routed)
	squad.broken = false  # the blow is only a way to rout it: not broken for good


func _engine(kind: StringName, section: int) -> SiegeMachine:
	var definition := _db.siege.machines[kind]
	var point := _wall.face(_wall.segments[section], 1, definition.reach + 18)
	return _siege.add_machine(kind, section, point)


## An access engine that has just landed at [param section].
func _landed(kind: StringName, section: int) -> SiegeMachine:
	var machine := _engine(kind, section)
	machine.state = SiegeMachine.State.ACCESS
	machine.ready_at = _world.tick + machine.profile.period
	return machine


func _run(ticks: int) -> void:
	for unused in ticks:
		_world.step()
