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
	_hazard(&"mine", 30, true)
	for seed_value in 12:
		_chain(seed_value, seed_value % 3 != 0)
		_artillery(seed_value)
	for kind: StringName in [
		&"ladder",
		&"ram",
		&"miner",
		&"barrel_raider",
		&"petardier",
		&"catapult",
		&"ballista",
		&"bombard"
	]:
		_engine(kind, false)
		_engine(kind, true)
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


func _siege(stock: int, seed_value := 71) -> void:
	_world = SimWorld.new(_db, seed_value, BattleSetup.FIELD)
	_world.tick = 91
	_world.supplies = BattleSupplies.new({"powder": stock, "armor": 2}, _db.rules.economy)
	_world.siege = SiegeBattle.new(_db.siege, _world.bounds)
	_world.siege.wall_guard = 18
	var wall := _world.siege.fortress
	_section = wall.segments[wall.gate_index - 1]
	_section.siege_stamp = SiegeSegment.PassageStamp.new()
	_extended = false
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


func _hazard(kind: StringName, stock: int, chain := false) -> void:
	_siege(stock)
	var siege := _world.siege
	siege.build_trap(_section.index, kind)
	_trap = siege.traps[_section.index]
	var at := _trap.position
	if chain:
		_extended = true
		siege.powder_position = at
		siege.powder_hp = 35
	if kind != &"mine" or chain:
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

	if chain:
		_world.tick = 100
		_world.events.clear()
		_row("PULSE", [100])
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


func _chain(seed_value: int, spark: bool) -> void:
	_siege(70, seed_value)
	_extended = true
	var siege := _world.siege
	var c := siege.fortress.center(_section)
	var at := c - Vector2(65, 0)
	_machine = siege.add_machine(&"ram", _section.index, at)
	siege.build_tower(_section.index, &"arcane" if seed_value % 2 else &"arrow")
	_tower = siege.tower_on(_section.index)
	siege.powder_position = at - Vector2(155 if spark else 40, 0)
	siege.powder_hp = 75
	_section.hp = 65
	for team in 2:
		_world.spawn_squad(&"archer", team, siege.powder_position, Vector2.RIGHT, 1)
	_record_siege()
	_row("LIGHT", [at.x, at.y])
	SiegeHazards.ignite_near(_world, siege, at, 1.0)
	_check()
	for tick in range(100, 261, 20):
		_world.tick = tick
		_world.events.clear()
		_row("PULSE", [tick])
		SiegeHazards.update(_world, siege)
		_check()


func _engine(kind: StringName, has_tower: bool) -> void:
	_siege(60)
	_extended = true
	var siege := _world.siege
	var c := siege.fortress.center(_section)
	if has_tower:
		siege.build_tower(_section.index, &"arrow")
		_tower = siege.tower_on(_section.index)
		_tower.hp = 1
	_machine = siege.add_machine(kind, _section.index, c + Vector2(50, 0))
	if not has_tower and EngineAim.shoots(_machine):
		_machine.pos = WestAssault.engine_goal(siege, _machine, _section)
	_section.hp = 21
	_world.spawn_squad(&"archer", 0, c - Vector2(42, 0), Vector2.RIGHT, 1)
	_record_siege()
	_row("WORK")
	SiegeWarfare._machine_work(_world, siege, _machine, _section)
	_check()
	_resolve()


func _artillery(seed_value: int) -> void:
	_siege(40, seed_value)
	_extended = true
	var siege := _world.siege
	var c := siege.fortress.center(_section)
	var at := c + Vector2(115, 0)
	_machine = siege.add_machine(&"ram", _section.index, at)
	for kind: StringName in [&"rondashier", &"gendarme", &"militia"]:
		_world.spawn_squad(kind, 1, at, Vector2.LEFT, 1)
	if seed_value % 2:
		siege.build_tower(_section.index, &"arrow")
		_tower = siege.tower_on(_section.index)
		_tower.hp = 1
		for n in 2:
			var salvo := SiegeShot.new(SiegeShot.Target.TOWER, 1, at, c, 91, 2, 60)
			salvo.target_id = _tower.site
			salvo.section = _section.index
			salvo.bounces = true
			siege.shots.append(salvo)
	var shots := [
		SiegeShot.Target.MACHINE,
		SiegeShot.Target.AREA,
		SiegeShot.Target.WALL,
		SiegeShot.Target.AREA,
		SiegeShot.Target.AREA,
		SiegeShot.Target.WALL
	]
	for i in shots.size():
		var target: SiegeShot.Target = shots[i]
		var p := SiegeShot.new(
			target,
			int(target == SiegeShot.Target.WALL),
			c + Vector2(40, 0),
			c if target == SiegeShot.Target.WALL else at,
			91,
			i + 1,
			27
		)
		p.effect = [&"tar", &"frost", &"", &"frost", &"fire", &""][i]
		p.section = _section.index if target == SiegeShot.Target.WALL else -1
		p.target_id = _machine.id if i == 0 else -1
		p.lob = i == 2
		p.bounces = i == 4
		p.arrow = i == 0 or i == 1
		p.pierce = 0.2
		p.bonus_vs[&"infantry"] = 1.2
		p.bonus_vs[&"armored"] = 0.8
		p.radius = 34
		p.skewer = i == 3
		p.skewer_from = at - Vector2(50, 0)
		siege.shots.append(p)
	_record_siege()
	_resolve()


func _resolve() -> void:
	var siege := _world.siege
	while not siege.shots.is_empty():
		_world.tick += 1
		_world.events.clear()
		_row("RESOLVE", [_world.tick])
		SiegeWarfare._resolve_shots(_world, siege)
		_check()
