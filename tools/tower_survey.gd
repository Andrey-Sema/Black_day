extends SceneTree
## Tower survey (0.15.0): every tower alone on the same wall, against the same attackers on
## the same seeds. Measures health taken from each class of target in SECONDS seconds, engine
## damage, the delay from the first attacker in reach to the first wound, upgrades, and the
## extra damage a tower adds next to a bow tower. Ten scores (1..10) are derived from these
## numbers only (see docs/BALANCE.md, "Башни: аудит 0.15.0").
## Usage: godot --headless -s res://tools/tower_survey.gd -- --seeds=3 [--towers=arrow,cannon]

const SECONDS: int = 35
const CLASSES: Array[StringName] = [
	&"crowd", &"heavy", &"brute", &"cavalry", &"flyer", &"undead", &"engine"
]
const ARMIES: Dictionary[StringName, Array] = {
	&"crowd": [&"militia", 24],
	&"heavy": [&"greatsword", 12],
	&"brute": [&"troll", 12],
	&"cavalry": [&"scout_rider", 16],
	&"flyer": [&"harpy", 20],
	&"undead": [&"bone_guard", 12],
}
## The job each tower was built for (its main class). Support towers have none.
const ROLE: Dictionary[StringName, StringName] = {
	&"arrow": &"crowd",
	&"crossbow": &"heavy",
	&"arquebus": &"heavy",
	&"cannon": &"engine",
	&"mortar": &"crowd",
	&"ballista": &"brute",
	&"catapult": &"engine",
	&"tar": &"crowd",
	&"arcane": &"undead",
	&"frost": &"cavalry",
	&"flame": &"crowd",
	&"bombard": &"engine",
}
const SUPPORT: Array[StringName] = [&"watch", &"healing", &"trapper"]

var db: GameDB
var seeds: int = 3


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var only: PackedStringArray = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			seeds = maxi(1, arg.trim_prefix("--seeds=").to_int())
		elif arg.begins_with("--towers="):
			only = arg.trim_prefix("--towers=").split(",", false)
	var kinds: Array[StringName] = []
	for kind: StringName in db.siege.towers:
		if only.is_empty() or String(kind) in only:
			kinds.append(kind)
	var rows: Dictionary[StringName, Dictionary] = {}
	for kind in kinds:
		rows[kind] = _measure(kind)
	_print_raw(kinds, rows)
	_print_scores(kinds, rows)
	quit()


func _measure(kind: StringName) -> Dictionary:
	var profile := db.siege.towers[kind]
	var row := {"cost": profile.cost, "reach": profile.reach, "reaction": 0.0}
	var reactions := 0.0
	var reacted := 0
	for target in CLASSES:
		var total := 0.0
		for rng_seed in seeds:
			var result := _scenario(rng_seed, [kind], target, SiegeTower.Branch.NONE)
			total += result.x
			if result.y >= 0.0:
				reactions += result.y
				reacted += 1
		row[target] = total / seeds
	row["reaction"] = reactions / maxi(1, reacted) if reacted > 0 else 99.0
	if kind in SUPPORT:
		row["support"] = _support(kind)
		if kind == &"watch":
			var bow := 0.0
			for rng_seed in seeds:
				bow += _scenario(rng_seed, [&"arrow"], &"heavy", SiegeTower.Branch.NONE).x
			row["synergy"] = 1.0 + DataConvert.to_float(row["support"]) / maxf(1.0, bow / seeds)
		return row
	var role: StringName = ROLE.get(kind, &"crowd")
	var power := 0.0
	var reach := 0.0
	for rng_seed in seeds:
		power += _scenario(rng_seed, [kind], role, SiegeTower.Branch.POWER).x
		reach += _scenario(rng_seed, [kind], role, SiegeTower.Branch.RANGE).x
	row["power"] = power / seeds
	row["range"] = reach / seeds
	var pair := 0.0
	var bow := 0.0
	for rng_seed in seeds:
		pair += _scenario(rng_seed, [&"arrow", kind], &"crowd", SiegeTower.Branch.NONE).x
		bow += _scenario(rng_seed, [&"arrow"], &"crowd", SiegeTower.Branch.NONE).x
	# Damage the tower adds beside a bow tower, as a share of what it does alone: below 1 the
	# two overlap (kill the same men), above 1 they help each other (slows, spotting).
	row["synergy"] = (pair - bow) / seeds / maxf(1.0, DataConvert.to_float(row[&"crowd"]))
	return row


## One run: [param kinds] towers on the section beside the gate, [param target] attackers
## marching to the wall foot in front of them. Returns (health or engine hp taken, seconds
## from the first attacker in reach to the first wound, -1 when nobody was hurt).
func _scenario(
	rng_seed: int, kinds: Array, target: StringName, branch: SiegeTower.Branch
) -> Vector2:
	var world := SimWorld.new(db, 1000 + rng_seed, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	world.attacker_controlled = true  # the attackers walk up to the wall as ordered
	var siege := world.siege
	var wall := siege.fortress
	var section := wall.segments[wall.gate_index + 1]
	var site := roundi(section.center())
	for index in kinds.size():
		var kind: StringName = kinds[index]
		var at := site + index * 90
		siege.build_tower(section.index, kind, at)
		if branch != SiegeTower.Branch.NONE and index == kinds.size() - 1:
			siege.upgrade_tower(section.index, branch, at)
			siege.upgrade_tower(section.index, branch, at)
	world.spawn_squad(&"militia", 0, Vector2(250.0, 200.0), Vector2.RIGHT)
	var engines: Array[SiegeMachine] = []
	var start_health := 0
	if target == &"engine":
		for engine_kind: StringName in [&"ram", &"great_tower"]:
			var at := Vector2(wall.x + 640.0, site + (60 if engine_kind == &"ram" else -60))
			var machine := siege.add_machine(engine_kind, section.index, at)
			engines.append(machine)
			start_health += machine.hp
	else:
		var army: Array = ARMIES[target]
		var count: int = army[1]
		var unit_kind: StringName = army[0]
		for i in count:
			var row := i % 5
			var column := i / 5
			var y := site - 140.0 + 70.0 * float(row)
			var squad := world.spawn_squad(
				unit_kind, 1, Vector2(wall.x + 640.0 + column * 70.0, y), Vector2.LEFT
			)
			var stop := Vector2(wall.x + 70.0 + column * 55.0, y)
			squad.issue(SquadOrder.new(SimSquad.Order.MOVE, stop, Vector2.LEFT), false)
		start_health = _health(world)
	var reach := db.siege.towers[kinds[kinds.size() - 1]].reach
	var entered := -1
	var first_wound := -1
	var point := Vector2(wall.x, float(site))
	for i in SimWorld.TICK_RATE * SECONDS:
		world.step()
		if world.get_winner() != SimWorld.NO_WINNER:
			break
		if entered < 0 and _any_in_reach(world, engines, point, reach):
			entered = world.tick
		if first_wound < 0 and _taken(world, engines, start_health) > 0:
			first_wound = world.tick
	var reaction := -1.0
	if entered >= 0 and first_wound >= 0:
		reaction = maxf(0.0, float(first_wound - entered) / SimWorld.TICK_RATE)
	return Vector2(_taken(world, engines, start_health), reaction)


## Support towers: what the same fight looks like with and without them.
## watch: bow tower damage to heavy infantry; healing: defender health kept under archer fire;
## trapper: seconds a ram needs longer to breach the section.
func _support(kind: StringName) -> float:
	var with := 0.0
	var without := 0.0
	for rng_seed in seeds:
		match kind:
			&"watch":
				with += (
					_scenario(rng_seed, [&"watch", &"arrow"], &"heavy", SiegeTower.Branch.NONE).x
				)
				without += _scenario(rng_seed, [&"arrow"], &"heavy", SiegeTower.Branch.NONE).x
			&"healing":
				with += _garrison(rng_seed, true)
				without += _garrison(rng_seed, false)
			_:
				with += _wall_under_ram(rng_seed, true)
				without += _wall_under_ram(rng_seed, false)
	if kind == &"trapper":
		# Seconds of delay as the wall health the ram did not take in them.
		var ram := db.siege.machines[&"ram"]
		return (with - without) / seeds * ram.damage * SimWorld.TICK_RATE / ram.period
	return (with - without) / seeds


## Defender health left after archers shoot a wall section for SECONDS seconds.
func _garrison(rng_seed: int, healer: bool) -> float:
	var world := SimWorld.new(db, 2000 + rng_seed, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	var wall := world.siege.fortress
	var section := wall.segments[wall.gate_index + 1]
	if healer:
		world.siege.build_tower(section.index, &"healing")
	for i in 3:
		var squad := world.spawn_squad(&"swordsman", 0, wall.face(section, 0, 18.0), Vector2.RIGHT)
		world.siege.mount(world, squad, section)
		squad.stance = SimSquad.Stance.HOLD_GROUND
	for i in 3:
		var archers := world.spawn_squad(
			&"archer", 1, Vector2(wall.x + 300.0, section.center() - 60.0 + i * 60.0), Vector2.LEFT
		)
		archers.stance = SimSquad.Stance.HOLD_GROUND
	for i in SimWorld.TICK_RATE * SECONDS:
		world.step()
	var health := 0
	for unit in world.units:
		if unit.team == 0:
			health += unit.hp
	return float(health)


## Seconds a ram needs to bring the section down (SECONDS when it still stands).
func _wall_under_ram(rng_seed: int, sappers: bool) -> float:
	var world := SimWorld.new(db, 3000 + rng_seed, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var wall := world.siege.fortress
	var section := wall.segments[wall.gate_index + 1]
	if sappers:
		world.siege.build_tower(section.index, &"trapper")
	world.spawn_squad(&"militia", 0, Vector2(250.0, 200.0), Vector2.RIGHT)
	world.siege.add_machine(&"ram", section.index, Vector2(wall.x + 120.0, section.center()))
	for i in SimWorld.TICK_RATE * SECONDS:
		world.step()
		if section.hp == 0:
			break
	return float(world.tick) / SimWorld.TICK_RATE


func _any_in_reach(
	world: SimWorld, engines: Array[SiegeMachine], point: Vector2, reach: float
) -> bool:
	for engine in engines:
		if engine.active() and engine.pos.distance_to(point) <= reach:
			return true
	for unit in world.units:
		if unit.team == 1 and unit.pos.distance_to(point) <= reach:
			return true
	return false


func _taken(world: SimWorld, engines: Array[SiegeMachine], start: int) -> float:
	if not engines.is_empty():
		var left := 0
		for engine in engines:
			left += engine.hp
		return float(start - left)
	return float(start - _health(world))


func _health(world: SimWorld) -> int:
	var total := 0
	for unit in world.units:
		if unit.team == 1:
			total += unit.hp
	return total


func _print_raw(kinds: Array[StringName], rows: Dictionary[StringName, Dictionary]) -> void:
	print("\nRaw (health taken in %d s, %d seeds)" % [SECONDS, seeds])
	print(
		(
			"| Tower | cost | reach | crowd | heavy | brute | cavalry | flyer | undead | engine | react s"
			+ " | +Power×2 | +Range×2 | with bow | support |"
		)
	)
	print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
	for kind in kinds:
		var row := rows[kind]
		print(
			(
				"| %s | %d | %d | %d | %d | %d | %d | %d | %d | %d | %.1f | %s | %s | %s | %s |"
				% [
					kind,
					row["cost"],
					roundi(DataConvert.to_float(row["reach"])),
					roundi(DataConvert.to_float(row[&"crowd"])),
					roundi(DataConvert.to_float(row[&"heavy"])),
					roundi(DataConvert.to_float(row[&"brute"])),
					roundi(DataConvert.to_float(row[&"cavalry"])),
					roundi(DataConvert.to_float(row[&"flyer"])),
					roundi(DataConvert.to_float(row[&"undead"])),
					roundi(DataConvert.to_float(row[&"engine"])),
					row["reaction"],
					_cell(row, "power"),
					_cell(row, "range"),
					_cell(row, "synergy"),
					_cell(row, "support"),
				]
			)
		)


func _cell(row: Dictionary, key: String) -> String:
	if not row.has(key):
		return "-"
	var value := DataConvert.to_float(row[key])
	return "%.2f" % value if key == "synergy" else "%d" % roundi(value)


## Ten scores from the raw numbers, each scaled to 1..10 against the best tower.
func _print_scores(kinds: Array[StringName], rows: Dictionary[StringName, Dictionary]) -> void:
	var best_per_gold := 0.0
	var best_class: Dictionary[StringName, float] = {}
	var best_total := 0.0
	var best_reach := 0.0
	var best_upgrade := 0.0
	for kind in kinds:
		var row := rows[kind]
		best_per_gold = maxf(best_per_gold, _best_value(row) / DataConvert.to_float(row["cost"]))
		for target in CLASSES:
			best_class[target] = maxf(
				DataConvert.to_float(best_class.get(target, 1.0)), DataConvert.to_float(row[target])
			)
		best_total = maxf(best_total, _total(row))
		best_reach = maxf(best_reach, DataConvert.to_float(row["reach"]))
		best_upgrade = maxf(best_upgrade, _upgrade_value(row, kind))
	print("\nScores 1..10 (see docs/BALANCE.md for the method)")
	print(
		(
			"| Tower | 1 cost/eff | 2 main | 3 second | 4 reach | 5 reaction | 6 output"
			+ " | 7 combo | 8 upgrades | 9 demand | 10 unique | mean |"
		)
	)
	print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
	for kind in kinds:
		var row := rows[kind]
		var support := kind in SUPPORT
		var main: StringName = ROLE.get(kind, &"")
		var scores: Array[float] = []
		scores.append(_scale(_best_value(row) / DataConvert.to_float(row["cost"]), best_per_gold))
		scores.append(
			_scale(DataConvert.to_float(row[main]), best_class[main]) if main != &"" else 0.0
		)
		var others := 0.0
		for target in CLASSES:
			if target != main:
				others += _scale(DataConvert.to_float(row[target]), best_class[target])
		scores.append(others / (CLASSES.size() - (1 if main != &"" else 0)))
		scores.append(_scale(DataConvert.to_float(row["reach"]), best_reach))
		scores.append(clampf(10.0 - DataConvert.to_float(row["reaction"]) * 2.0, 1.0, 10.0))
		scores.append(_scale(_total(row), best_total))
		var combo := DataConvert.to_float(row.get("synergy", 0.0))
		scores.append(clampf(1.0 + 9.0 * (combo - 0.5), 1.0, 10.0) if combo > 0.0 else 0.0)
		scores.append(_scale(_upgrade_value(row, kind), best_upgrade) if not support else 0.0)
		scores.append(_demand(kinds, rows, kind))
		scores.append(_uniqueness(kinds, rows, kind))
		var line := "| %s |" % kind
		var sum := 0.0
		var counted := 0
		for score in scores:
			if score <= 0.0:
				line += " - |"
			else:
				line += " %d |" % roundi(score)
				sum += score
				counted += 1
		print(line + " %.1f |" % (sum / maxi(1, counted)))


func _scale(value: float, best: float) -> float:
	return clampf(1.0 + 9.0 * value / maxf(best, 0.001), 1.0, 10.0)


func _best_value(row: Dictionary) -> float:
	if row.has("support"):
		return maxf(0.0, DataConvert.to_float(row["support"]))
	var best := 0.0
	for target in CLASSES:
		best = maxf(best, DataConvert.to_float(row[target]))
	return best


func _total(row: Dictionary) -> float:
	var total := 0.0
	for target in CLASSES:
		total += DataConvert.to_float(row[target])
	return total


## Extra damage per gold of the better upgrade path, against a second tower's damage per gold.
func _upgrade_value(row: Dictionary, kind: StringName) -> float:
	if not row.has("power"):
		return 0.0
	var main: StringName = ROLE.get(kind, &"crowd")
	var base := DataConvert.to_float(row[main])
	var economy := db.rules.economy
	var power := (DataConvert.to_float(row["power"]) - base) / (2.0 * economy.upgrade_cost)
	var reach := (DataConvert.to_float(row["range"]) - base) / (2.0 * economy.range_upgrade_cost)
	var second := base / DataConvert.to_float(row["cost"])
	return maxf(0.0, maxf(power, reach) / maxf(second, 0.001))


## How often the tower is the best buy per gold for a class (classes it wins, out of six).
func _demand(
	kinds: Array[StringName], rows: Dictionary[StringName, Dictionary], kind: StringName
) -> float:
	var wins := 0.0
	for target in CLASSES:
		var best := 0.0
		var second := 0.0
		var winner := &""
		for other in kinds:
			var value := (
				DataConvert.to_float(rows[other][target])
				/ DataConvert.to_float(rows[other]["cost"])
			)
			if value > best:
				second = best
				best = value
				winner = other
			elif value > second:
				second = value
		if winner == kind:
			wins += 1.0
		elif (
			best > 0.0
			and (
				DataConvert.to_float(rows[kind][target]) / DataConvert.to_float(rows[kind]["cost"])
				>= best * 0.8
			)
		):
			wins += 0.5
	if kind in SUPPORT:
		wins = 1.0 if DataConvert.to_float(rows[kind].get("support", 0.0)) > 0.0 else 0.0
	return clampf(1.0 + wins * 3.0, 1.0, 10.0)


## 10 when the tower's damage profile over the classes differs from every other's, 1 when
## another tower has the same profile.
func _uniqueness(
	kinds: Array[StringName], rows: Dictionary[StringName, Dictionary], kind: StringName
) -> float:
	if kind in SUPPORT:
		return 9.0  # a job no damage tower does
	var closest := 0.0
	for other in kinds:
		if other == kind or other in SUPPORT:
			continue
		closest = maxf(closest, _similarity(rows[kind], rows[other]))
	return clampf(1.0 + 9.0 * (1.0 - closest) * 4.0, 1.0, 10.0)


func _similarity(a: Dictionary, b: Dictionary) -> float:
	var dot := 0.0
	var aa := 0.0
	var bb := 0.0
	for target in CLASSES:
		var x := DataConvert.to_float(a[target])
		var y := DataConvert.to_float(b[target])
		dot += x * y
		aa += x * x
		bb += y * y
	return dot / maxf(sqrt(aa * bb), 0.001)
