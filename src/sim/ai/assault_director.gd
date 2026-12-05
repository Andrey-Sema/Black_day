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
## Against this many towers a wave comes on behind a shield screen (0.19.0).
const SCREEN_TOWERS: int = 5
## Two frontage slots must be separated by more than the width of one defended approach.
const MIN_FRONT_SEPARATION: float = 225.0

var rules: RulesCatalog.Director
var difficulty: int
var hard: bool = false
var oaths: int
var raid: bool
var endless: bool = false
## Observed dead in recent attacks, aggregated once per wave rather than per soldier.
var recent_lane_losses := PackedInt32Array()
var budget: int
var budget_ceiling: int = -1  ## Story envelope; negative for other modes and legacy replays.
var wave_count: int
var spent: int = 0
var waves: int = 0
var next_wave: int = 1
var smoke: Vector2
var smoke_until: int = 0
## A raid smoke charge is carried in, not spent while still at the field edge.
var raid_smoke_squad: int = -1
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
## This wave's ruse (wheel, split, hidden reserve), 0.16.0.
var ruses: AssaultRuses = AssaultRuses.new()
## The campaign day and the keep's buildings the attackers' camp copies (EnemyCamp).
var camp_day: int = 1
var camp_keep: Array = []
## Story challenge of this assault + 1 (story 0, standard 1, hard 2) for camp.vigor_*, -1 outside
## story missions.
var vigor_level: int = -1
## Story scenes won before this one (CampWorks.harden: the war hardens as the story goes on).
var escalation: int = 0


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
	if raid_smoke_squad >= 0:
		NightRaid.update_smoke(world, self)
	ruses.update(world, self)
	if world.camp == null and world.siege != null and not raid and not endless:
		world.camp = EnemyCamp.new()
	if world.camp != null:
		CampWorks.update(world, world.camp)
	EnemyMercenaries.update(world, self)
	EnemyNecronomicon.update(world, self)
	if camp != null and not camp.update(world):
		next_wave = world.tick + 1  # the next round opens as soon as the truce ends
		return
	if has_pending() and world.tick >= next_wave:
		if endless:
			if world.alive_count(1) >= rules.endless_unit_cap:
				next_wave = world.tick + SimWorld.TICK_RATE * 3
				return
			_prepare_endless_wave(world)
		if world.camp != null and not world.camp.opened and not raid and not endless:
			world.camp.open(world, self, camp_day, camp_keep)
		var before := world.squads.size()
		_send_wave(world)
		if world.camp != null and waves == 1 and not raid and not endless:
			CampWorks.muster(world, world.camp, self)
		if camp != null:
			camp.wave_sent(world.tick, waves)
		if world.talk != null and world.squads.size() > before and waves > 1:
			world.talk.note(world.squads[world.squads.size() - 1], &"reinforce")


func _send_wave(world: SimWorld) -> void:
	observe_wave_losses(world)
	if raid:
		NightRaid.send(world, self)
		return
	if world.front != null:
		FactionWave.send(world, self)
		return
	var siege := world.siege
	var gate := siege.fortress.gate_index
	main_section = gate if difficulty == Difficulty.RECRUIT else weakest(world, -1)
	var limit := spent + (budget - spent) / (1 if endless else wave_count - waves)
	limit = ruses.prepare(world, self, limit)
	var alternate := alternate_front(world)
	var squads_from := world.squads.size()
	var machines_from := siege.machines.size()
	var threat := _observed_threat(world)
	var two_fronts := alternate >= 0 and (oaths & Oath.DOUBLE_FRONT) != 0
	_form_up(world, threat, two_fronts)
	EnemyBattery.deploy(world, self, limit)  # the towers first: before captains and foot
	EnemyAdaptation.answer_works(world, self, limit)  # rams and sappers for the field works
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
	_engine(world, engine, main_section, limit, 175.0)
	_ladders(world, main_section, limit)
	_squad(world, front, main_section, limit, 135.0)
	_squad(world, front if front == &"pikeman" else &"rondashier", main_section, limit, 223.0)
	if difficulty >= Difficulty.VETERAN:
		_squad(world, &"medic", main_section, limit, 290.0)
	if alternate >= 0 and (two_fronts or _splits(world)):
		_contest_flank(world, alternate, limit, &"rondashier", &"crossbowman")
	if difficulty >= Difficulty.VETERAN and waves > 0:
		_smoke_attack(world, main_section, limit)
	var reserve := &"wight" if (oaths & Oath.DREAD) != 0 else &"crossbowman"
	_squad(world, reserve, main_section, limit, 360.0)
	_squad(world, &"militia", main_section, limit, 405.0)
	var mix: Array[StringName] = [front, reserve, &"swordsman"]
	mix.append_array(EnemyAdaptation.counters(world, self, threat))
	_reinforce(world, mix, main_section, limit, 450.0)
	ruses.launch(world, squads_from, machines_from, [front, reserve, &"swordsman"])
	waves += 1
	next_wave = world.tick + SideStats.slow_clock(world, rules.wave_interval_ticks)
	if difficulty == Difficulty.RECRUIT:
		announce(world, "Wave %d: gate assault, %s; %d/%d gold", [waves, reason, spent, budget])
	else:
		announce(
			world,
			"Wave %d: weak section %d, %s; %d/%d gold",
			[waves, main_section + 1, reason, spent, budget]
		)
	announce(world, "The enemy attacks in %s formation", [plan.title()])


## Whether this wave opens a second breach (stratagems.second_front_percent per difficulty,
## rolled per wave from the battle seed apart from the combat dice).
func _splits(world: SimWorld) -> bool:
	if raid or endless:
		return false
	var chances := world.db.rules.stratagems.second_front_percent
	var chance := chances[clampi(difficulty, 0, chances.size() - 1)]
	return posmod(hash([world.rng_seed, waves, "split"]), 100) < chance


func observe_wave_losses(world: SimWorld) -> void:
	recent_lane_losses = AssaultIntel.recent_losses(world, rules.wait_distance * 2.0)


## A second front, unlike a replacement primary target, needs a genuinely separate frontage.
func alternate_front(world: SimWorld) -> int:
	return weakest(world, main_section, MIN_FRONT_SEPARATION)


func weakest(world: SimWorld, excluded: int, separation: float = 0.0) -> int:
	var best := -1
	var score := INF
	var wall := world.siege.fortress
	var gate_y := wall.segments[wall.gate_index].center()
	var lane_span := maxf(1.0, world.siege.catalog.number("section_depth"))
	var excluded_y := wall.segments[excluded].center() if excluded >= 0 else 0.0
	for section in wall.segments:
		if section.index == excluded:
			continue
		if excluded >= 0 and absf(section.center() - excluded_y) < separation:
			continue
		var weight := float(section.hp)
		if intel != null:
			weight -= intel.lane_weight(section.index)
		# Reaching the keep from a distant flank costs marching time after the crossing.
		if world.bounds != BattleSetup.FIELD:
			var lanes_away := absf(section.center() - gate_y) / lane_span
			weight += 105.0 * maxf(0.0, lanes_away - 1.0)
		if section.passable():
			weight *= 0.35
		var tower := world.siege.tower_on(section.index)
		if tower != null and tower.hp > 0:
			weight += 150.0
		if difficulty >= Difficulty.VETERAN or intel != null:
			weight += AttackPlan.crossfire(world.siege, section)
		weight += AssaultIntel.pressure(recent_lane_losses, section.index)
		for squad in world.squads:
			if absf(squad.anchor.y - section.center()) < 75 and AssaultIntel.scouted(wall, squad):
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
	var wall := world.siege.fortress
	for squad in world.squads:
		if not AssaultIntel.scouted(wall, squad):
			continue
		if squad.def.is_ranged():
			counts.x += squad.members.size()
		if squad.def.has_tag(&"cavalry"):
			counts.y += squad.members.size()
	return counts


## Hires [param kind] for [param lane] at [param distance] from the wall, [param across] px
## off the lane's middle, if [param limit] still covers it (null otherwise), outside the
## wave's formation (captains and escorts, a hidden reserve).
func hire(
	world: SimWorld, kind: StringName, lane: int, limit: int, distance: float, across: float = 0.0
) -> SimSquad:
	if across == 0.0:
		return _squad(world, kind, lane, limit, distance, false)
	if spent + world.db.get_unit(kind).cost_gold > limit:
		return null
	var wall := world.siege.fortress
	var point := wall.face(wall.segments[lane], 1, distance) + Vector2(0.0, across)
	return _squad_at(world, kind, lane, world.clamp_to_field(point))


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
	if kind == AttackPlan.Kind.COLUMN and difficulty >= Difficulty.VETERAN:
		kind = AttackPlan.Kind.LINE  # 0.19.0: a column walks into the towers' fire whole
	if kind != AttackPlan.Kind.SCREEN and EngineAim.towers(world.siege).size() >= SCREEN_TOWERS:
		kind = AttackPlan.Kind.SCREEN  # shields up front under many towers
	var variants := AttackPlan.variants(world, kind)
	plan = AttackPlan.new(variants[posmod(world.rng_seed + waves, variants.size())])


## Hires [param kind] at [param point] for [param lane]; the caller checked the budget.
func _squad_at(world: SimWorld, kind: StringName, lane: int, point: Vector2) -> SimSquad:
	spent += world.db.get_unit(kind).cost_gold
	return free_squad(world, kind, lane, point)


## Brings [param kind] in for [param lane] at [param point] without paying for it
## (mercenaries); it enters the field like any wave member.
func free_squad(world: SimWorld, kind: StringName, lane: int, point: Vector2) -> SimSquad:
	var squad := world.spawn_squad(kind, 1, _entry(world, point), Vector2.LEFT)
	squad.assault_lane = lane
	squad.cut_through = AssaultGaps.shared(world, main_section, lane)
	squad.march_x = point.x
	squad.march_speed = rules.march_speed
	CampWorks.equip(world, squad)
	CampWorks.harden(world, squad, vigor_level, escalation)
	DoctrineDrill.equip(world, squad)
	for unit in squad.members:  # 0.19.0: tougher attackers (director.attacker_health_percent)
		unit.max_hp = unit.max_hp * rules.attacker_health_percent / 100
		unit.hp = unit.max_hp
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
		var kind := affordable(world, kinds, i, limit)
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
func affordable(world: SimWorld, kinds: Array[StringName], start: int, limit: int) -> StringName:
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


## Buys engine [param kind] for [param lane] out of [param limit] (EnemyBattery uses it too).
func field_engine(
	world: SimWorld, kind: StringName, lane: int, limit: int, distance: float
) -> void:
	_engine(world, kind, lane, limit, distance)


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
	if EnemyAdaptation.nearby_trap(world.siege, start, 310.0) != null:
		_squad(world, &"sapper", lane, limit, 114.0, false)


func _smoke_attack(world: SimWorld, lane: int, limit: int) -> void:
	var squad := _squad(world, &"saboteur", lane, limit, 105.0, false)
	if squad != null:
		smoke = squad.anchor + Vector2.LEFT * 35.0
		smoke_until = world.tick + 7 * SimWorld.TICK_RATE
		announce(world, "Saboteurs advance under smoke at section %d", [lane + 1])


## Buy the whole detachment or keep the gold on the main attack. Unescorted infantry
## without a way through must not consume the budget or announce a nonexistent front.
func _contest_flank(
	world: SimWorld, lane: int, limit: int, screen: StringName, support: StringName
) -> void:
	if lane < 0:
		return
	var section := world.siege.fortress.segments[lane]
	var engine := &"" if section.passable() else (&"ram" if section.gate else &"ladder")
	var cost := world.db.get_unit(screen).cost_gold + world.db.get_unit(support).cost_gold
	if engine != &"":
		var engine_cost: int = rules.engine_cost.get(String(engine), -1)
		if engine_cost < 0 or (endless and world.siege.active_engine_count() >= 32):
			return
		cost += engine_cost
	if spent + cost > limit:
		return
	if engine != &"":
		_engine(world, engine, lane, limit, 115.0)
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
	var trap := EnemyAdaptation.nearby_trap(world.siege, squad.anchor, 230.0)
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
