extends "res://tools/siege_baseline/events.gd"
## Replays combat operations through the real game systems.


func _initialize() -> void:
	_buffer.resize(8)
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	for seed_value: int in [0, 1, 2, 3, 5, 7, 9, 11, 12, 13, 23, 33, 71, 99, 1300, 1785]:
		_melee(seed_value, &"archer", &"militia", true)
		_melee(seed_value, &"swordsman", &"pikeman")
		_melee(seed_value, &"gendarme", &"pikeman")
		_melee(seed_value, &"pikeman", &"gendarme")
		_melee(seed_value, &"gendarme", &"rondashier")
		_shot(seed_value, &"archer", &"halberdier")
		_shot(seed_value, &"crossbowman", &"militia")
		_shot(seed_value, &"arquebusier", &"gendarme")
		_shot(seed_value, &"arquebusier", &"rondashier", 0)
		_shot(seed_value, &"patriarch", &"militia")
		_shot(seed_value, &"frost_mage", &"swordsman")
		_shot(seed_value, &"curse_mage", &"swordsman")
		_shot(seed_value, &"fire_mage", &"witch_hunter")
		_shot(seed_value, &"grenadier", &"militia")
	for close: bool in [false, true]:
		_crossing(close)
	for team in 2:
		_breach(team, false)
		_breach(team, true)
		_breach(team, false, 4)
		_breach(team, true, 4)
	_tower_battle()
	for kind: StringName in [&"stakes", &"tar_pit", &"moat", &"mine", &"caltrops", &"ward_rune"]:
		_hazard(kind, 20)
	_hazard(&"mine", 0)
	print("B4 DONE")
	quit()


func _setup(
	seed_value: int, attacker: StringName, victim: StringName, stock: int, distance: float
) -> void:
	_world = SimWorld.new(_db, seed_value, BattleSetup.FIELD)
	_world.tick = 90
	_world.supplies = BattleSupplies.new({"powder": stock, "armor": 2}, _db.rules.economy)
	var a := _world.spawn_squad(attacker, 0, Vector2(200, 350), Vector2.RIGHT, 1)
	var b := _world.spawn_squad(victim, 1, Vector2(200 + distance, 350), Vector2.LEFT, 1)
	a.think_now = false
	b.think_now = false
	a.settled = true
	b.settled = true
	a.contact_until = 91
	var drill := SquadDrill.ensure(a)
	drill.kill_gold = 3
	drill.crit = 4
	drill.powder_save = 40
	drill.guard_percent = 22
	drill.shot_percent = 13
	drill.flat_damage = 2
	drill.extra_reach = 20
	if seed_value % 3 == 0:
		b.facing = Vector2.RIGHT
	if seed_value % 2 == 0:
		b.members[0].hp = 1
	if seed_value % 3 == 1:
		b.guard_until = 150
	for unit in _world.units:
		if unit.def.has_tag(&"cavalry"):
			unit.run_ticks = 20
		else:
			unit.still_ticks = 24


func _melee(seed_value: int, attacker: StringName, victim: StringName, backup := false) -> void:
	_setup(seed_value, attacker, victim, 10, 25)
	_record()
	var a := _world.units[0]
	var b := _world.units[1]
	for turn in 2:
		_row("STRIKE", [a.id, b.id, backup])
		if a.is_alive() and b.is_alive():
			if backup:
				Combat.backup_attack(_world, a, b)
			else:
				Combat.melee_attack(_world, a, b)
		_check()


func _shot(seed_value: int, attacker: StringName, victim: StringName, stock := 10) -> void:
	_setup(seed_value, attacker, victim, stock, 100 + (seed_value % 4) * 80)
	var a := _world.units[0]
	var b := _world.units[1]
	if seed_value % 3 == 1:
		_world.squads[0].surge_until = _world.tick + 60
	if a.def.has_tag(&"mage") or a.def.has_tag(&"grenade"):
		_world.spawn_squad(&"archer", 1, b.pos + Vector2(27, 0), Vector2.LEFT, 1).members[0].hp = 2
	if seed_value % 2 == 1:
		_world.siege = SiegeBattle.new(_db.siege, _world.bounds)
	if seed_value % 3 == 0:
		b.velocity = Vector2(-15, 7)
	_record()
	_row("FIRE", [a.id, b.id])
	var paid := Combat.fire(_world, a, b)
	_check(int(paid))
	while not _world.projectiles.active.is_empty():
		var arrival := _world.projectiles.active[0].arrive_tick
		for p in _world.projectiles.active:
			arrival = mini(arrival, p.arrive_tick)
		_world.tick = arrival
		_world.events.clear()
		_row("DUE", [arrival])
		Combat.resolve_impacts(_world, _query)
		_check()


func _siege(stock: int) -> void:
	_world = SimWorld.new(_db, 71, BattleSetup.FIELD)
	_world.tick = 91
	_world.supplies = BattleSupplies.new({"powder": stock, "armor": 2}, _db.rules.economy)
	_world.siege = SiegeBattle.new(_db.siege, _world.bounds)
	_world.siege.wall_guard = 18
	var wall := _world.siege.fortress
	_section = wall.segments[wall.gate_index - 1]
	_section.siege_stamp = SiegeSegment.PassageStamp.new()
	_machine = null
	_tower = null
	_trap = null


func _breach(team: int, lethal: bool, size := 1) -> void:
	_siege(10)
	var siege := _world.siege
	var squad := _world.spawn_squad(&"archer", team, Vector2(700, 200), Vector2.RIGHT, size)
	var files := squad.files()
	var spacing := squad.spacing()
	if not siege.mount(_world, squad, _section, 0):
		printerr("Cannot mount breach fixture")
		quit(1)
		return
	if lethal:
		squad.members[0].hp = 1
	_section.captured = team == 0
	siege.build_tower(_section.index, &"arrow")
	_tower = siege.tower_on(_section.index)
	_record_siege()
	_row("FORMATION", [files, spacing])
	for turn in 2:
		_row("CAPTURE")
		WallGarrison.capture(_world, siege)
		_check()
	for amount: int in [5, 2 * _section.max_hp, 50]:
		_row("BREACH", [_section.index, amount])
		siege.damage_wall(_world, _section, amount)
		_check()


func _tower_battle() -> void:
	_siege(10)
	var siege := _world.siege
	if not WallTowerWorks.build(siege, _section.index, &"arrow"):
		printerr("Cannot attach tower fixture")
		quit(1)
		return
	_tower = siege.tower_on(_section.index)
	_machine = siege.add_machine(&"ram", _section.index, Vector2(1350, 200))
	_record_siege()
	for factor: int in [1, 2]:
		var damage := 15 if factor == 1 else _tower.hp * 2
		_row("STRIKE_TOWER", [_tower.site, damage])
		EngineAim.strike(_world, siege, _tower, damage)
		_check()
	for amount: int in [11, _machine.hp * 10, 30]:
		_row("STRIKE_ENGINE", [_machine.id, amount, true])
		_machine.damage(amount, true)
		_check()


func _hazard(kind: StringName, stock: int) -> void:
	_siege(stock)
	var siege := _world.siege
	siege.build_trap(_section.index, kind)
	_trap = siege.traps[_section.index]
	var at := _trap.position
	if kind != &"mine":
		_machine = siege.add_machine(&"ram", _section.index, at)
	var types: Array[StringName] = [&"gendarme", &"archer", &"swordsman"]
	if kind == &"tar_pit":
		types[0] = &"sapper"
	for i in types.size():
		var squad := _world.spawn_squad(types[i], 1, at + Vector2(0, i * 6), Vector2.LEFT, 1)
		if i == 1:
			squad.members[0].hp = 1
	_record_siege()
	for turn in 2:
		_row("TRIGGER")
		SiegeHazards.update(_world, siege)
		_check()


func _crossing(close: bool) -> void:
	_setup(71, &"archer", &"swordsman", 10, 240)
	_world.siege = SiegeBattle.new(_db.siege, _world.bounds)
	_world.army_balance = true
	var wall := _world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	gate.leaves_open = true
	var a := _world.units[0]
	var b := _world.units[1]
	for u in _world.units:
		u.pos = wall.center(gate) + Vector2(120 if u.team else -120, 0)
		_world.grid.move(u)
	_record()
	_row("FIRE", [a.id, b.id])
	_check(int(Combat.fire(_world, a, b)))
	if close:
		gate.leaves_open = false
		_row("CLOSE", [gate.index])
	while not _world.projectiles.active.is_empty():
		_world.tick += 1
		_world.events.clear()
		_row("DUE", [_world.tick])
		Combat.resolve_impacts(_world, _query)
		_check()
