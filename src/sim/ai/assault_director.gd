class_name AssaultDirector
extends RefCounted
## Fixed budgets and timings keep the planner deterministic and bound reinforcement count.
## Budgets, wave pacing and engine prices come from the "director" section of rules.json.

enum Difficulty { RECRUIT, VETERAN, OATHBOUND }
enum Oath { DOUBLE_FRONT = 1, NIGHT_RAIDS = 2, DREAD = 4 }

const HARD_OATHS: int = Oath.DOUBLE_FRONT | Oath.DREAD

## Reinforcement rows keep this far from the field's far edge (px), and wrapped columns
## stand this far apart across the field.
const REINFORCE_MARGIN: float = 60.0
const REINFORCE_COLUMN_GAP: float = 70.0
## Waves form up towards the far edge of the field: a squad this far from the wall (px)
## enters at the very edge, closer ones as much nearer as they stand to the wall, so the
## formation is kept on the march in (they used to appear in the middle of a wide field).
const SPAWN_DEPTH: float = 900.0
## Squads keep their place in the wave's formation (lane_offset) while farther than this from
## the wall (px); closer in they gather on their ladder, breach or gate as before.
const FORMATION_HOLD: float = 340.0

var rules: RulesCatalog.Director
var difficulty: int
var hard: bool = false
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
## Rounds, truces and the garrison's war chest of the endless siege (null otherwise).
var camp: EndlessCamp
## Attack formation of the current wave (null before the first wave).
var plan: AttackPlan
var intel: AssaultIntel


func _init(p_rules: RulesCatalog.Director, level: int, active_oaths: int, is_raid: bool) -> void:
	rules = p_rules
	difficulty = clampi(level, 0, Difficulty.OATHBOUND)
	hard = difficulty == Difficulty.OATHBOUND
	oaths = effective_oaths(difficulty, active_oaths)
	raid = is_raid
	budget = rules.raid_budget if raid else _per_difficulty(rules.budget) + rules.assault_bonus_gold
	budget += rules.enemy_bonus_gold
	wave_count = 1 if raid else _per_difficulty(rules.waves)
	extra_squads = 0 if raid else _per_difficulty(rules.extra_squads)
	extra_ladders = 0 if raid else _per_difficulty(rules.extra_ladders)


static func effective_oaths(level: int, active_oaths: int) -> int:
	return (active_oaths & 7) | (HARD_OATHS if level == Difficulty.OATHBOUND else 0)


func _per_difficulty(values: Array[int]) -> int:
	return values[mini(difficulty, values.size() - 1)]


func has_pending() -> bool:
	return endless or waves < wave_count


## Turns this director into the endless siege's: waves without end, in rounds with truces.
func make_endless(economy: RulesCatalog.Economy) -> void:
	endless = true
	camp = EndlessCamp.new(rules, economy)


func update(world: SimWorld) -> void:
	_resolve_feint(world)
	if camp != null and not camp.update(world):
		next_wave = world.tick + 1  # the next round opens as soon as the truce ends
		return
	if has_pending() and world.tick >= next_wave:
		if endless:
			_prepare_endless_wave(world)
			if world.alive_count(1) >= rules.endless_unit_cap:
				next_wave = world.tick + SimWorld.TICK_RATE * 3
				return
		var before := world.squads.size()
		_send_wave(world)
		if camp != null:
			camp.wave_sent(world.tick, waves)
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
	var threat := _observed_threat(world)
	var two_fronts := (oaths & Oath.DOUBLE_FRONT) != 0
	_form_up(world, threat, two_fronts)
	EnemyCaptains.deploy(world, self, main_section, limit)
	var front := &"swordsman"
	var reason := "line infantry"
	if difficulty >= Difficulty.VETERAN or intel != null:
		if threat.x >= maxi(1, threat.y):
			front = &"pavise"
			reason = "pavises against ranged defenders"
		elif threat.y > 0:
			front = &"pikeman"
			reason = "pikes against cavalry"
	_hire_sapper(world, main_section, limit)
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
	announce(world, "The enemy attacks in %s formation", [plan.title()])


func weakest(world: SimWorld, excluded: int) -> int:
	var best := -1
	var score := INF
	for section in world.siege.fortress.segments:
		if section.index == excluded:
			continue
		var weight := float(section.hp)
		if intel != null:
			weight -= intel.lane_weight(section.index)
		# Reaching the keep from a distant flank costs marching time after the crossing.
		if world.bounds != BattleSetup.FIELD:
			weight += 105.0 * maxf(0.0, absf(section.index - world.siege.fortress.gate_index) - 1.0)
		if section.passable():
			weight *= 0.35
		var tower := world.siege.tower_on(section.index)
		if tower != null and tower.hp > 0:
			weight += 150.0
		if hard or intel != null:
			weight += AttackPlan.crossfire(world.siege, section)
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


func _observed_threat(world: SimWorld) -> Vector2i:
	var present := _threat(world)
	return intel.threat(present) if intel != null else present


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
## still covers it (null otherwise), outside the wave's formation (captains and escorts).
func hire(world: SimWorld, kind: StringName, lane: int, limit: int, distance: float) -> SimSquad:
	return _squad(world, kind, lane, limit, distance, false)


func _squad(
	world: SimWorld, kind: StringName, lane: int, limit: int, distance: float, formed: bool = true
) -> SimSquad:
	var def := world.db.get_unit(kind)
	if spent + def.cost_gold > limit:
		return null
	var wall := world.siege.fortress
	if plan == null or not formed or lane != main_section:
		return _squad_at(world, kind, lane, wall.face(wall.segments[lane], 1, distance))
	var offset := plan.place(def, distance)
	var y := wall.segments[lane].center()
	if world.bounds.size.y > AttackPlan.FILE_GAP * 8.0:
		y = clampf(y, world.bounds.position.y + 410.0, world.bounds.end.y - 410.0)
	var point := world.clamp_to_field(Vector2(wall.x + wall.half_width + offset.x, y + offset.y))
	# The squad keeps its lane (the engines' lane) and remembers its place across the field
	# from the lane's middle: every attacker routine aims at lane middle + this offset.
	var squad := _squad_at(world, kind, lane, point)
	squad.lane_offset = Vector2(
		maxf(0.0, offset.x - AttackPlan.FRONT), point.y - wall.segments[lane].center()
	)
	var shape := plan.formation_for(def)
	if shape != FormationDef.Kind.TURTLE or def.has_tag(&"shield"):
		squad.set_formation(shape, world.db.formations[shape])
	if plan.kind != AttackPlan.Kind.COLUMN and not squad.def.flyer:
		plan.mark_march(world, squad, point, SPAWN_DEPTH, FORMATION_HOLD, rules.formation_pace)
	return squad


## Picks this wave's attack formation (AttackPlan.choose) from the defenders' threat.
func _form_up(world: SimWorld, threat: Vector2i, two_fronts: bool) -> void:
	var main := world.siege.fortress.segments[main_section]
	var opening := main.passable() or main.hp * 3 <= main.max_hp
	var kind := AttackPlan.choose(threat, opening, two_fronts and not raid, world.rng_seed + waves)
	var variants := AttackPlan.variants(world, kind)
	plan = AttackPlan.new(variants[posmod(world.rng_seed + waves, variants.size())])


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
	return world.clamp_to_field(Vector2(minf(point.x + _entry_shift(world), edge), point.y))


## How much further out than its battle position a wave member enters (px).
func _entry_shift(world: SimWorld) -> float:
	var edge := world.bounds.end.x - REINFORCE_MARGIN
	return maxf(rules.approach_distance, edge - world.siege.fortress.x - SPAWN_DEPTH)


## Spends what is left of the wave's gold on up to [member extra_squads] more squads,
## cycling through [param kinds] and skipping a kind the gold no longer covers. Rows stand
## behind the wave; when the field runs out they wrap into side-by-side columns instead of
## piling up on the field edge.
func _reinforce(
	world: SimWorld, kinds: Array[StringName], lane: int, limit: int, distance: float
) -> void:
	var wall := world.siege.fortress
	var front := wall.face(wall.segments[lane], 1, distance)
	var room := world.bounds.end.x - REINFORCE_MARGIN - _entry_shift(world) - front.x
	var rows := maxi(1, floori(room / rules.extra_squad_spacing) + 1)
	for i in extra_squads:
		var kind := _affordable(world, kinds, i, limit)
		if kind == &"":
			return
		if plan != null and plan.kind != AttackPlan.Kind.COLUMN and lane == main_section:
			_squad(world, kind, lane, limit, distance)  # its place in the wave's formation
			continue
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
	if hard and world.siege.fortress.segments[lane].passable() and kind in [&"ladder", &"ram"]:
		return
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
		if kind == &"ladder":
			var crew := LadderCrew.attach(world, machine)
			if crew != null:
				crew.march_x = point.x
				crew.march_speed = rules.march_speed


func _hire_sapper(world: SimWorld, lane: int, limit: int) -> void:
	var wall := world.siege.fortress
	var start := wall.face(wall.segments[lane], 1, 130.0)
	if _nearby_trap(world.siege, start, 310.0) != null:
		_squad(world, &"sapper", lane, limit, 114.0, false)


static func _nearby_trap(siege: SiegeBattle, at: Vector2, reach: float) -> SiegeTrap:
	var best := reach * reach
	var result: SiegeTrap
	for trap: SiegeTrap in siege.traps.values():
		var distance := at.distance_squared_to(trap.position)
		if not trap.spent and distance < best:
			best = distance
			result = trap
	for trap in siege.works.traps:
		var distance := at.distance_squared_to(trap.position)
		if not trap.spent and distance < best:
			best = distance
			result = trap
	return result


func _smoke_attack(world: SimWorld, lane: int, limit: int) -> void:
	var squad := _squad(world, &"saboteur", lane, limit, 105.0, false)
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
		_contest_flank(world, lane, limit, &"rondashier", &"crossbowman")


## Enough troops to contest the other approach, paid out of the same wave budget.
func _contest_flank(
	world: SimWorld, lane: int, limit: int, screen: StringName, support: StringName
) -> void:
	var section := world.siege.fortress.segments[lane]
	if not section.passable():
		_engine(world, &"ram" if section.gate else &"ladder", lane, limit, 115.0)
	_squad(world, screen, lane, limit, 145.0, false)
	_squad(world, support, lane, limit, 330.0, false)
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


## Where [param squad] keeps from its lane's waiting point right now: its place in the
## formation on the approach (x further back, y across), nothing near the wall. Every
## attacker routine uses this one rule, or they would pull a squad back and forth.
static func formation_offset(wall: SiegeFortress, squad: SimSquad) -> Vector2:
	return squad.lane_offset if squad.anchor.x - wall.x > FORMATION_HOLD else Vector2.ZERO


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
	if AttackPlan.march_to_marker(world, squad) or _clear_trap(world, squad):
		return true
	if squad.def.has_tag(&"saboteur"):
		return _sabotage(world, squad, lane)
	if squad.def.has_tag(&"healer"):
		var escort := _infantry_screen(world, squad)
		if escort != null and escort.anchor.x > wall.x + 65.0:
			SquadAI.move_for_siege(world, squad, escort.anchor + Vector2.RIGHT * 70.0, 24.0)
			return true
	return false


func _clear_trap(world: SimWorld, squad: SimSquad) -> bool:
	var wall := world.siege.fortress
	if not squad.def.has_tag(&"sapper") or squad.anchor.x >= wall.x + rules.wait_distance + 240.0:
		return false
	var trap := _nearby_trap(world.siege, squad.anchor, 230.0)
	if trap == null:
		return false
	SquadAI.move_for_siege(world, squad, trap.position, 8.0)
	return true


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
	budget += rules.endless_bonus(waves + 1)
	if waves == 0:
		budget += rules.enemy_bonus_gold
	difficulty = mini(Difficulty.OATHBOUND, difficulty + int(waves > 0 and waves % 6 == 0))
	hard = difficulty == Difficulty.OATHBOUND
	oaths = effective_oaths(difficulty, oaths)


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
	var threat := _observed_threat(world)
	_form_up(world, threat, difficulty == Difficulty.OATHBOUND or (oaths & Oath.DOUBLE_FRONT) != 0)
	EnemyCaptains.deploy(world, self, main_section, limit)
	var role := "line"
	if difficulty >= Difficulty.VETERAN:
		role = "screen" if threat.x > threat.y else ("brace" if threat.y > 0 else "line")
	var engine := StringName(str(doctrine["engine"]))
	if front.boss and engine == front.boss_kind:
		engine = &"ladder"
	_hire_sapper(world, main_section, limit)
	if front.objective != "sortie":
		_engine(world, engine, main_section, limit, 180.0)
		_ladders(world, main_section, limit)
	_squad(world, StringName(str(doctrine[role])), main_section, limit, 146.0)
	var special := StringName(str(doctrine["special"]))
	_squad(world, special, main_section, limit, 230.0)
	var flank_lane := weakest(world, main_section)
	_squad(world, StringName(str(doctrine["flank"])), flank_lane, limit, 245.0)
	var reserve := &"wight" if (oaths & Oath.DREAD) != 0 else special
	if (oaths & Oath.DOUBLE_FRONT) != 0 and not raid and front.objective != "sortie":
		_contest_flank(world, flank_lane, limit, StringName(str(doctrine["screen"])), special)
	if reserve != special:
		_squad(world, reserve, main_section, limit, 360.0)
	_squad(world, StringName(str(doctrine["line"])), main_section, limit, 310.0)
	var kinds: Array[StringName] = [
		StringName(str(doctrine["line"])), StringName(str(doctrine[role])), reserve
	]
	_reinforce(world, kinds, main_section, limit, 370.0)
	waves += 1
	next_wave = world.tick + rules.wave_interval_ticks
	announce(
		world,
		"%s · wave %d · section %d · %s",
		[str(doctrine["name"]), waves, main_section + 1, role]
	)
	announce(world, "The enemy attacks in %s formation", [plan.title()])


func _deploy_boss(world: SimWorld, kind: StringName) -> void:
	var front := world.front
	if kind == &"dragon":
		var dragon := _squad(world, kind, main_section, budget, 85.0, false)
		front.boss_squad = dragon.id if dragon != null else -1
	elif rules.engine_cost.has(String(kind)):
		var count := world.siege.machines.size()
		_engine(world, kind, main_section, budget, 112.0)
		if world.siege.machines.size() > count:
			front.boss_engine = world.siege.machines[count].id
	else:
		var general := _squad(world, kind, main_section, budget, 104.0, false)
		front.boss_squad = general.id if general != null else -1
