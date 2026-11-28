class_name AssaultDirector
extends RefCounted
## Fixed budgets and timings keep the planner deterministic and bound reinforcement count.
## Budgets, wave pacing and engine prices come from the "director" section of rules.json.

enum Difficulty { RECRUIT, VETERAN, OATHBOUND }
enum Oath { DOUBLE_FRONT = 1, NIGHT_RAIDS = 2, DREAD = 4 }

## Reinforcement rows keep this far from the field's far edge (px), and wrapped columns
## stand this far apart across the field.
const REINFORCE_MARGIN: float = 60.0
const REINFORCE_COLUMN_GAP: float = 70.0

var rules: RulesCatalog.Director
var difficulty: int
var oaths: int
var raid: bool
var endless: bool = false
var budget: int
var wave_count: int
var spent: int = 0
var waves: int = 0
var next_wave: int = 1
var smoke: Vector2
var smoke_until: int = 0
var feint_squad: int = -1
var feint_until: int = 0
var main_section: int = 0
## Squads each wave may add from leftover gold (rules.director.extra_squads by difficulty,
## story missions override it per challenge through the campaign settings).
var extra_squads: int = 0
## Ladders each wave adds beside its main engine (rules.director.extra_ladders).
var extra_ladders: int = 0
## Enemy captains of this assault (EnemyCaptains.plan, rolled once): the wave each one marches
## with, by captain kind. [member captain_assault] is the assault they were planned for
## (endless sieges plan again for every wave).
var captain_kinds: Array[StringName] = []
var captain_waves: PackedInt32Array = []
var captain_assault: int = -1


func _init(p_rules: RulesCatalog.Director, level: int, active_oaths: int, is_raid: bool) -> void:
	rules = p_rules
	difficulty = clampi(level, 0, Difficulty.OATHBOUND)
	oaths = active_oaths & 7
	raid = is_raid
	budget = rules.raid_budget if raid else _per_difficulty(rules.budget)
	wave_count = 1 if raid else _per_difficulty(rules.waves)
	extra_squads = 0 if raid else _per_difficulty(rules.extra_squads)
	extra_ladders = 0 if raid else _per_difficulty(rules.extra_ladders)


func _per_difficulty(values: Array[int]) -> int:
	return values[mini(difficulty, values.size() - 1)]


func has_pending() -> bool:
	return endless or waves < wave_count


func update(world: SimWorld) -> void:
	_resolve_feint(world)
	if has_pending() and world.tick >= next_wave:
		if endless:
			_prepare_endless_wave(world)
			if world.alive_count(1) >= rules.endless_unit_cap:
				next_wave = world.tick + SimWorld.TICK_RATE * 3
				return
		var before := world.squads.size()
		_send_wave(world)
		if world.talk != null and world.squads.size() > before and waves > 1:
			world.talk.note(world.squads[world.squads.size() - 1], &"reinforce")


func _send_wave(world: SimWorld) -> void:
	if world.front != null:
		_faction_wave(world)
		return
	var siege := world.siege
	var gate := siege.fortress.gate_index
	main_section = gate if difficulty == Difficulty.RECRUIT and not raid else weakest(world, -1)
	var alternate := weakest(world, main_section)
	var limit := spent + (budget - spent) / (1 if endless else wave_count - waves)
	EnemyCaptains.deploy(world, self, main_section, limit)
	var threat := _threat(world)
	var front := &"swordsman"
	var reason := "line infantry"
	if difficulty >= Difficulty.VETERAN:
		if threat.x >= maxi(1, threat.y):
			front = &"pavise"
			reason = "pavises against ranged defenders"
		elif threat.y > 0:
			front = &"pikeman"
			reason = "pikes against cavalry"
	var main := siege.fortress.segments[main_section]
	var engine := &"ram" if main.gate else &"ladder"
	if raid:
		engine = &"petardier" if main.gate else &"miner"
	_engine(world, engine, main_section, limit, 175.0)
	_ladders(world, main_section, limit)
	_squad(world, front, main_section, limit, 135.0)
	_squad(world, front if front == &"pikeman" else &"rondashier", main_section, limit, 223.0)
	if difficulty >= Difficulty.VETERAN and not raid:
		_squad(world, &"medic", main_section, limit, 290.0)
	var two_fronts := difficulty == Difficulty.OATHBOUND or (oaths & Oath.DOUBLE_FRONT) != 0
	if two_fronts and not raid:
		_second_front(world, alternate, limit)
	if raid or (difficulty >= Difficulty.VETERAN and waves > 0):
		_smoke_attack(world, main_section, limit)
	if not raid and waves == 1 and difficulty >= Difficulty.VETERAN:
		_engine(world, &"catapult", main_section, limit, 380.0)
	var reserve := &"wight" if (oaths & Oath.DREAD) != 0 else &"crossbowman"
	_squad(world, reserve, main_section, limit, 360.0)
	_squad(world, &"militia", main_section, limit, 405.0)
	_reinforce(world, [front, reserve, &"swordsman"], main_section, limit, 450.0)
	waves += 1
	next_wave = world.tick + rules.wave_interval_ticks
	if raid:
		announce(
			world,
			"Night raid: weak section %d, %s; %d/%d gold",
			[main_section + 1, reason, spent, budget]
		)
	elif difficulty == Difficulty.RECRUIT:
		announce(world, "Wave %d: gate assault, %s; %d/%d gold", [waves, reason, spent, budget])
	else:
		announce(
			world,
			"Wave %d: weak section %d, %s; %d/%d gold",
			[waves, main_section + 1, reason, spent, budget]
		)


func weakest(world: SimWorld, excluded: int) -> int:
	var best := -1
	var score := INF
	for section in world.siege.fortress.segments:
		if section.index == excluded:
			continue
		var weight := float(section.hp)
		# Reaching the keep from a distant flank costs marching time after the crossing.
		if world.bounds != BattleSetup.FIELD:
			weight += 105.0 * maxf(0.0, absf(section.index - world.siege.fortress.gate_index) - 1.0)
		if section.passable():
			weight *= 0.35
		var tower := world.siege.tower_on(section.index)
		if tower != null and tower.hp > 0:
			weight += 150.0
		for squad in world.squads:
			if (
				squad.team == 0
				and not squad.routed
				and absf(squad.anchor.y - section.center()) < 75
			):
				weight += 70.0
		if weight < score:
			score = weight
			best = section.index
	return best


static func _threat(world: SimWorld) -> Vector2i:
	var counts := Vector2i.ZERO
	for squad in world.squads:
		if squad.team != 0 or squad.routed:
			continue
		if squad.def.is_ranged():
			counts.x += squad.members.size()
		if squad.def.has_tag(&"cavalry"):
			counts.y += squad.members.size()
	return counts


## Hires [param kind] for [param lane] at [param distance] from the wall if [param limit]
## still covers it (null otherwise).
func hire(world: SimWorld, kind: StringName, lane: int, limit: int, distance: float) -> SimSquad:
	return _squad(world, kind, lane, limit, distance)


func _squad(world: SimWorld, kind: StringName, lane: int, limit: int, distance: float) -> SimSquad:
	var cost := world.db.get_unit(kind).cost_gold
	if spent + cost > limit:
		return null
	var wall := world.siege.fortress
	return _squad_at(world, kind, lane, wall.face(wall.segments[lane], 1, distance))


## Hires [param kind] at [param point] for [param lane]; the caller checked the budget.
func _squad_at(world: SimWorld, kind: StringName, lane: int, point: Vector2) -> SimSquad:
	spent += world.db.get_unit(kind).cost_gold
	var squad := world.spawn_squad(kind, 1, _entry(world, point), Vector2.LEFT)
	squad.assault_lane = lane
	squad.march_x = point.x
	squad.march_speed = rules.march_speed
	return squad


## Where a wave member whose battle position is [param point] enters the field: further out
## by rules.approach_distance, so it marches in from beyond the view instead of appearing there.
func _entry(world: SimWorld, point: Vector2) -> Vector2:
	var edge := world.bounds.end.x - REINFORCE_MARGIN
	return world.clamp_to_field(Vector2(minf(point.x + rules.approach_distance, edge), point.y))


## Spends what is left of the wave's gold on up to [member extra_squads] more squads,
## cycling through [param kinds] and skipping a kind the gold no longer covers. Rows stand
## behind the wave; when the field runs out they wrap into side-by-side columns instead of
## piling up on the field edge.
func _reinforce(
	world: SimWorld, kinds: Array[StringName], lane: int, limit: int, distance: float
) -> void:
	var wall := world.siege.fortress
	var front := wall.face(wall.segments[lane], 1, distance)
	var room := world.bounds.end.x - REINFORCE_MARGIN - rules.approach_distance - front.x
	var rows := maxi(1, floori(room / rules.extra_squad_spacing) + 1)
	for i in extra_squads:
		var kind := _affordable(world, kinds, i, limit)
		if kind == &"":
			return
		var column := i / rows
		var side := 0.0 if column == 0 else (1.0 if column % 2 == 1 else -1.0)
		var offset := Vector2(
			(i % rows) * rules.extra_squad_spacing, side * ((column + 1) / 2) * REINFORCE_COLUMN_GAP
		)
		_squad_at(world, kind, lane, world.clamp_to_field(front + offset))


## The first kind from [param kinds], starting at [param start], that [param limit] still covers.
func _affordable(world: SimWorld, kinds: Array[StringName], start: int, limit: int) -> StringName:
	for step in kinds.size():
		var kind := kinds[(start + step) % kinds.size()]
		if spent + world.db.get_unit(kind).cost_gold <= limit:
			return kind
	return &""


## Raises up to [member extra_ladders] ladders: the main section first, then its neighbours.
func _ladders(world: SimWorld, lane: int, limit: int) -> void:
	var sections := world.siege.fortress.segments.size()
	for i in extra_ladders:
		var side := 1 if i % 2 == 0 else -1
		var section := clampi(lane + side * ((i + 1) / 2), 0, sections - 1)
		_engine(world, &"ladder", section, limit, 160.0 + i * 12.0)


func _engine(world: SimWorld, kind: StringName, lane: int, limit: int, distance: float) -> void:
	if endless and world.siege.active_engine_count() >= 32:
		return
	var cost: int = rules.engine_cost.get(String(kind), -1)
	if cost >= 0 and spent + cost <= limit:
		spent += cost
		var wall := world.siege.fortress
		var point := wall.face(wall.segments[lane], 1, distance)
		var machine := world.siege.add_machine(kind, lane, _entry(world, point))
		machine.march_x = point.x
		machine.march_speed = rules.march_speed


func _smoke_attack(world: SimWorld, lane: int, limit: int) -> void:
	var squad := _squad(world, &"saboteur", lane, limit, 105.0)
	if squad != null:
		smoke = squad.anchor + Vector2.LEFT * 35.0
		smoke_until = world.tick + 7 * SimWorld.TICK_RATE
		announce(world, "Saboteurs advance under smoke at section %d", [lane + 1])


func _second_front(world: SimWorld, lane: int, limit: int) -> void:
	var flank := _squad(world, &"militia", lane, limit, 185.0)
	if flank == null:
		return
	if waves == 0 and not (oaths & Oath.DOUBLE_FRONT):
		feint_squad = flank.id
		feint_until = world.tick + 4 * SimWorld.TICK_RATE
		announce(world, "Feint at section %d", [lane + 1])
	else:
		_engine(world, &"ladder", lane, limit, 115.0)
		announce(world, "Second front at section %d", [lane + 1])


func _resolve_feint(world: SimWorld) -> void:
	if feint_squad < 0 or world.tick < feint_until:
		return
	var squad := world.get_squad(feint_squad)
	if squad != null:
		squad.assault_lane = main_section
		announce(world, "Feint withdraws to section %d", [main_section + 1])
	feint_squad = -1


func obscures(world: SimWorld, point: Vector2) -> bool:
	return world.tick < smoke_until and smoke.distance_squared_to(point) <= rules.smoke_radius ** 2


## Logs a decision and shows it to the player; [param template] is an English msgid.
static func announce(world: SimWorld, template: String, args: Array = []) -> void:
	world.report("Commander: " + (template % args if not args.is_empty() else template))
	world.siege.message(template, args)


func coordinate(world: SimWorld, squad: SimSquad) -> bool:
	var wall := world.siege.fortress
	if squad.assault_lane < 0 or squad.wall_section >= 0 or wall.side(squad.anchor) < 0.0:
		return false
	if squad.def.has_tag(&"captain") and EnemyCaptains.escort(world, squad):
		return true
	var lane := wall.segments[squad.assault_lane]
	if squad.def.has_tag(&"saboteur"):
		return _sabotage(world, squad, lane)
	if squad.def.has_tag(&"healer"):
		var escort := _infantry_screen(world, squad)
		if escort != null and escort.anchor.x > wall.x + 65.0:
			SquadAI.move_for_siege(world, squad, escort.anchor + Vector2.RIGHT * 70.0, 24.0)
			return true
	elif not squad.def.flyer and absf(squad.anchor.y - lane.center()) > 38.0:
		var rally := Vector2(squad.anchor.x, lane.center())
		SquadAI.move_for_siege(world, squad, rally, 20.0)
		return true
	return false


## Saboteurs walk up to their section and blast it; once it is down they go in with the rest
## instead of standing in the rubble.
static func _sabotage(world: SimWorld, squad: SimSquad, lane: SiegeSegment) -> bool:
	if lane.hp == 0:
		return false
	var goal := world.siege.fortress.face(lane, 1, 25.0)
	if squad.anchor.distance_to(goal) > 30.0:
		SquadAI.move_for_siege(world, squad, goal, 20.0)
		return true
	if (world.tick + squad.id) % (4 * SimWorld.TICK_RATE) == 0:
		world.siege.damage_wall(world, lane, 65)
		announce(world, "Saboteurs damage section %d", [lane.index + 1])
	return false


static func _infantry_screen(world: SimWorld, healer: SimSquad) -> SimSquad:
	var best: SimSquad
	var distance := INF
	for squad in world.squads:
		if (
			squad.team != healer.team
			or squad.assault_lane != healer.assault_lane
			or squad.routed
			or not squad.def.has_tag(&"infantry")
			or squad.def.is_ranged()
			or squad.def.has_tag(&"healer")
		):
			continue
		var gap := healer.anchor.distance_squared_to(squad.anchor)
		if gap < distance:
			distance = gap
			best = squad
	return best


static func screens_ram(world: SimWorld, machine: SiegeMachine) -> bool:
	if machine.profile.mode != &"ram":
		return false
	for squad in world.squads:
		if squad.team == 1 and not squad.routed and squad.def.has_tag(&"shield"):
			if squad.anchor.distance_squared_to(machine.pos) <= 110.0 ** 2:
				return true
	return false


func _prepare_endless_wave(world: SimWorld) -> void:
	world.siege.prune_spent_engines()
	var ids := FactionCatalog.IDS
	var index := posmod(world.rng_seed + waves, ids.size())
	world.front.faction = world.db.factions.factions[ids[index]]
	world.front.boss_kind = StringName(str(world.front.faction["boss"]))
	world.front.boss = waves % 5 == 4
	budget = spent + mini(7200, 980 + difficulty * 250 + waves * 210)
	difficulty = mini(Difficulty.OATHBOUND, difficulty + int(waves > 0 and waves % 6 == 0))


func preview() -> String:
	if endless:
		return "Endless siege · Wave %d" % waves
	if raid:
		return "Raid • one wave · %d enemy gold" % budget
	return "Waves %d/%d · %d enemy gold available" % [waves, wave_count, budget - spent]


func _faction_wave(world: SimWorld) -> void:
	var front := world.front
	var doctrine := front.faction
	var wall := world.siege.fortress
	main_section = weakest(world, -1)
	if raid:
		main_section = wall.gate_index
	elif front.objective == "sortie":
		main_section = weakest(world, wall.gate_index)
	var limit := spent + (budget - spent) / (1 if endless else wave_count - waves)
	if front.boss and (waves == 0 or endless):
		_deploy_boss(world, front.boss_kind)
		limit = maxi(spent, limit)
	EnemyCaptains.deploy(world, self, main_section, limit)
	var threat := _threat(world)
	var role := "line"
	if difficulty >= Difficulty.VETERAN:
		role = "screen" if threat.x > threat.y else ("brace" if threat.y > 0 else "line")
	var engine := StringName(str(doctrine["engine"]))
	if front.boss and engine == front.boss_kind:
		engine = &"ladder"
	if front.objective != "sortie":
		_engine(world, engine, main_section, limit, 180.0)
		_ladders(world, main_section, limit)
	_squad(world, StringName(str(doctrine[role])), main_section, limit, 146.0)
	_squad(world, StringName(str(doctrine["special"])), main_section, limit, 230.0)
	_squad(world, StringName(str(doctrine["flank"])), weakest(world, main_section), limit, 245.0)
	_squad(world, StringName(str(doctrine["line"])), main_section, limit, 310.0)
	var kinds: Array[StringName] = [
		StringName(str(doctrine["line"])),
		StringName(str(doctrine[role])),
		StringName(str(doctrine["special"]))
	]
	_reinforce(world, kinds, main_section, limit, 370.0)
	waves += 1
	next_wave = world.tick + rules.wave_interval_ticks
	announce(
		world,
		"%s · wave %d · section %d · %s",
		[str(doctrine["name"]), waves, main_section + 1, role]
	)


func _deploy_boss(world: SimWorld, kind: StringName) -> void:
	var front := world.front
	if kind == &"dragon":
		var dragon := _squad(world, kind, main_section, budget, 85.0)
		front.boss_squad = dragon.id if dragon != null else -1
	elif rules.engine_cost.has(String(kind)):
		var count := world.siege.machines.size()
		_engine(world, kind, main_section, budget, 112.0)
		if world.siege.machines.size() > count:
			front.boss_engine = world.siege.machines[count].id
	else:
		var general := _squad(world, kind, main_section, budget, 104.0)
		front.boss_squad = general.id if general != null else -1
