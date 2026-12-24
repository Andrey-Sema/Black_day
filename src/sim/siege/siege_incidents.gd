class_name SiegeIncidents
extends RefCounted
## Campaign battle events (rules.json "events"), rolled with SimWorld.rng so replays agree.
##   Traitors: every period a roll may throw the gate open and break its mechanism: it stays
##   open (the player cannot shut it) until mended for gold between battles or the campaign
##   ends. Each of our soldiers fallen (in this battle and, at half weight a day, before) makes
##   the next roll likelier, up to the cap.
##   Saboteurs: every period a roll may blow up a tower or the castle (damage_min..damage_max)
##   or put a tower (for the rest of the battle) or a keep building (for the next day) out of
##   action.

## The old barn: this far along the field from the gate (px, as BattlefieldDressing paints it).
const ROYAL_GUARD: StringName = &"guard_pike"
const BARN_OFFSET: float = 970.0
## The bandits by the barn: a squad of tier 3 infantry.
const BANDITS: StringName = &"rondashier"
const BANDIT_LINE: String = "Thought it'd be easy pickings, did you?"

## World ticks; a mass kill cannot roll a string of purses in one salvo.
const FIND_COOLDOWN: int = 60 * SimWorld.TICK_RATE

var rules: EventRules
var hard: bool = false
var gate_broken: bool = false
## Chance earned by the fallen before this battle (hundredths of a percent).
var traitor_bonus: int = 0
var traitor_frequency_percent: int = 100
## Our soldiers fallen in this battle.
var fallen: int = 0
## Keep buildings saboteurs may strike, and those they put out of action.
var buildings: PackedStringArray = []
var sabotaged: PackedStringArray = []
var lost_squads: int = 0
var king_at: int = 0
var king_arrived: bool = false
var friendly_only: bool = false
## The purse at the old barn (rules events.barn_*): its gold (0: none today), whether bandits
## wait by it, where it lies, and whether a squad of ours took it.
var barn_gold: int = 0
var barn_bandits: bool = false
var barn_spot := Vector2.INF
var barn_taken: bool = false
var find_ready_at: int = 0


func _init(p_rules: EventRules, configuration: Dictionary) -> void:
	rules = p_rules
	friendly_only = DataConvert.to_bool(configuration.get("friendly_only"))
	hard = DataConvert.to_bool(configuration.get("hard"))
	gate_broken = DataConvert.to_bool(configuration.get("gate_broken"))
	traitor_bonus = clampi(DataConvert.to_int(configuration.get("traitor_bonus")), 0, 10000)
	var barn: Variant = configuration.get("barn", {})
	if barn is Dictionary:
		barn_gold = clampi(DataConvert.to_int((barn as Dictionary).get("gold")), 0, 10000)
		barn_bandits = DataConvert.to_bool((barn as Dictionary).get("bandits"))
	var targets: Variant = configuration.get("sabotage", [])
	if targets is Array:
		for kind: Variant in targets:
			buildings.append(str(kind))


## The gate a battle opens with when it was broken before: open, grate up.
func install(world: SimWorld) -> void:
	if gate_broken:
		_break_gate(world, false)
	if barn_gold > 0:
		barn_spot = barn_point(world)


## The old barn stands by the field's south edge, BARN_OFFSET past the gate (the valley
## dressing paints it there: BattlefieldDressing, CIDER_BARN); the purse lies before it.
static func barn_point(world: SimWorld) -> Vector2:
	var wall := world.siege.fortress
	var gate := wall.center(wall.segments[wall.gate_index])
	return world.clamp_to_field(Vector2(gate.x + BARN_OFFSET, wall.bounds.end.y - 46.0))


func update(world: SimWorld) -> void:
	var siege := world.siege
	if siege.phase != SiegeBattle.Phase.ASSAULT:
		return
	if barn_gold > 0 and not barn_taken and world.tick % 5 == 0:
		_visit_barn(world)
	if friendly_only:
		_king_roll(world)
		return
	var period := rules.traitor_hard_period_ticks if hard else rules.traitor_period_ticks
	if not gate_broken and world.tick % period == 0 and roll(world, traitor_chance()):
		_break_gate(world, true)
	var sabotage := rules.saboteur_hard_chance if hard else rules.saboteur_chance
	if world.tick % rules.saboteur_period_ticks == 0 and roll(world, sabotage):
		_sabotage(world)
	_king_roll(world)


## The traitors' chance now (hundredths of a percent): base, the fallen's weight, the cap.
func traitor_chance() -> int:
	var base := rules.traitor_hard_chance if hard else rules.traitor_chance
	var weight := traitor_bonus + fallen * rules.traitor_death_bonus
	return mini(rules.traitor_chance_cap, base + weight) * traitor_frequency_percent / 100


func checksum() -> int:
	var state := [gate_broken, fallen, sabotaged, lost_squads, king_at, king_arrived]
	if find_ready_at > 0:
		state.append(find_ready_at)
	return hash(state)


static func roll(world: SimWorld, chance: int) -> bool:
	return chance > 0 and world.rng.randi_range(0, 9999) < chance


## A squad whose last soldier was killed counts as lost; flight alone does not.
func record_death(world: SimWorld, unit: SimUnit, squad: SimSquad) -> void:
	if unit.team != 0 or unit.def.has_tag(&"civilian"):
		return
	fallen += 1
	if (
		squad != null
		and not squad.members.any(func(member: SimUnit) -> bool: return member.is_alive())
	):
		lost_squads += 1
		if lost_squads == rules.king_loss_threshold + 1:
			king_at = world.tick + rules.king_period_ticks


func king_chance() -> int:
	var extra := lost_squads - rules.king_loss_threshold - 1
	return mini(rules.king_chance_cap, rules.king_chance + maxi(0, extra) * rules.king_loss_bonus)


func _king_roll(world: SimWorld) -> void:
	if king_arrived or king_at == 0 or world.tick < king_at:
		return
	king_at += rules.king_period_ticks
	if not roll(world, king_chance()):
		return
	king_arrived = true
	_king_relief(world)


func _king_relief(world: SimWorld) -> void:
	for squad in world.squads:
		if squad.team != 0 or not squad.is_alive() or squad.def.has_tag(&"civilian"):
			continue
		squad.king_rally_until = world.tick + rules.king_grace_ticks
		squad.resolve += rules.king_resolve
		if squad.routed:
			squad.broken = false
			BattleMorale.rally(world, squad)
		for unit in squad.members:
			unit.withdrawing = false
	var keep := world.siege.keep
	var wall := world.siege.fortress
	var start := world.bounds.position.x + 42.0
	if wall.west_field:
		# Relief enters by the keep's secure road, not through the active western siege.
		start = wall.courtyard_bounds().position.x + 90.0
	for i in 3:
		var y := clampf(
			keep.point.y + (i - 1) * 85.0, wall.bounds.position.y + 32.0, wall.bounds.end.y - 32.0
		)
		var kind := ROYAL_GUARD if i < 2 else &"winged_hussar"
		var at := Vector2(start, y)
		if wall.west_field:
			at = DefenderGround.muster(world, world.db.get_unit(kind), at)
			if not at.is_finite():
				continue
		var squad := world.spawn_squad(kind, 0, at, Vector2.RIGHT)
		squad.king_destination = Vector2(keep.line_x, y)
		squad.march_speed = rules.king_march_speed
		squad.march_x = keep.line_x
		squad.stance = SimSquad.Stance.HOLD_GROUND
		post_guard(squad)

	world.siege.message("The King sends aid! Long live the King!")


## The royal pikes of the King's aid stand guard at the castle: nobody selects or orders them.
static func post_guard(squad: SimSquad) -> void:
	if squad != null and squad.def.id == ROYAL_GUARD:
		for member in squad.members:
			member.player_selectable = false


static func is_guard(squad: SimSquad) -> bool:
	return (
		squad.autonomous_guard
		or (squad.def.id == ROYAL_GUARD and not squad.members[0].player_selectable)
	)


func lucky_find(world: SimWorld, def: UnitDef) -> void:
	if (
		world.tick < find_ready_at
		or def.tier < rules.find_tier
		or not roll(world, rules.find_chance)
	):
		return
	var rolled := world.rng.randi_range(rules.find_gold_min, rules.find_gold_max)
	var gold := 0
	if world.supplies != null:
		var supplies := world.supplies
		gold = mini(
			rolled, supplies.costs.gold_limit - supplies.starting_gold - supplies.found_gold
		)
		supplies.found_gold += gold
	elif world.commander != null and world.commander.camp != null:
		gold = world.commander.camp.earn_spoils(rolled)
	if gold > 0:
		find_ready_at = world.tick + FIND_COOLDOWN
		world.siege.message("Lucky find! +%d gold", [gold])


## A squad of ours at the barn takes the purse (and meets the bandits, if they wait there).
func _visit_barn(world: SimWorld) -> void:
	var reach := rules.barn_reach
	var finder: SimUnit = null
	var near: Array[SimUnit] = world.siege.scratch
	near.clear()
	world.grid.query_radius(barn_spot, reach, near)
	for unit in near:
		if unit.team == 0 and unit.is_alive() and unit.pos.distance_to(barn_spot) <= reach:
			finder = unit
			break
	near.clear()
	if finder == null:
		return
	barn_taken = true
	var gold := barn_gold
	if world.supplies != null:
		var supplies := world.supplies
		var room := supplies.costs.gold_limit - supplies.starting_gold - supplies.found_gold
		gold = clampi(gold, 0, maxi(0, room))
		supplies.found_gold += gold
	world.siege.message("A lucky find by the old barn: a purse of %d gold!", [gold])
	if not barn_bandits:
		return
	var toward := (finder.pos - barn_spot).normalized()
	var at := world.clamp_to_field(barn_spot - toward * 90.0 + Vector2(60.0, 0.0))
	var bandits := world.spawn_squad(
		BANDITS, 1, at, toward if toward != Vector2.ZERO else Vector2.LEFT
	)
	bandits.stance = SimSquad.Stance.AGGRESSIVE
	bandits.target_squad_id = finder.squad_id
	world.siege.message("Bandits were lying in wait by the barn!")
	if world.talk != null:
		var look := BattleTalk.style(BattleTalk.Effect.NONE, TalkCatalog.Tone.SERIOUS, 1)
		world.talk.emit(world, bandits, BANDIT_LINE, BANDIT_LINE, look, &"approach")


func _break_gate(world: SimWorld, announce: bool) -> void:
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	if gate.hp == 0:
		return
	gate_broken = true
	gate.leaves_open = true
	gate.grate_raised = true
	if announce:
		world.siege.message("Traitors! They threw the gate open and broke its mechanism")


func _sabotage(world: SimWorld) -> void:
	var siege := world.siege
	var towers: Array[SiegeTower] = []
	for tower: SiegeTower in siege.towers.values():
		if tower.hp > 0:
			towers.append(tower)
	for tower in siege.works.towers:
		if tower.hp > 0:
			towers.append(tower)
	# Targets: a standing tower, the castle, or a keep building (by name).
	var choices := towers.size() + 1 + buildings.size()
	var pick := world.rng.randi_range(0, choices - 1)
	var blast := world.rng.randi_range(0, 1) == 0
	if pick < towers.size():
		var tower := towers[pick]
		if blast:
			var damage := world.rng.randi_range(
				rules.saboteur_damage_min, rules.saboteur_damage_max
			)
			if tower.on_field():
				siege.works.damage_tower(tower, damage)
			else:
				tower.hp = maxi(0, tower.hp - damage)
				WallTowerWorks.clear_for(siege, tower)
			siege.message("Saboteurs! A tower was blown up (%d damage)", [damage])
		else:
			tower.sabotaged_until = world.tick + rules.saboteur_silence_ticks
			tower.ready_at = maxi(tower.ready_at, tower.sabotaged_until)
			var seconds := ceili(float(rules.saboteur_silence_ticks) / SimWorld.TICK_RATE)
			siege.message("Saboteurs! A tower is out of action for %d s", [seconds])
	elif pick == towers.size():
		var damage := world.rng.randi_range(rules.saboteur_damage_min, rules.saboteur_damage_max)
		siege.keep.damage(world, damage)
		siege.message("Saboteurs! A blast at the castle (%d damage)", [damage])
	else:
		var kind := buildings[pick - towers.size() - 1]
		if kind not in sabotaged:
			sabotaged.append(kind)
		siege.message("Saboteurs! %s is out of action tomorrow", [kind.capitalize()])
