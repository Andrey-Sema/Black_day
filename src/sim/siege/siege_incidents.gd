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

const SILENT: int = 1 << 30  ## a sabotaged tower's next shot (never, this battle)

var rules: EventRules
var hard: bool = false
var gate_broken: bool = false
## Chance earned by the fallen before this battle (hundredths of a percent).
var traitor_bonus: int = 0
## Our soldiers fallen in this battle.
var fallen: int = 0
## Keep buildings saboteurs may strike, and those they put out of action.
var buildings: PackedStringArray = []
var sabotaged: PackedStringArray = []
var _ours: int = -1


func _init(p_rules: EventRules, configuration: Dictionary) -> void:
	rules = p_rules
	hard = DataConvert.to_bool(configuration.get("hard"))
	gate_broken = DataConvert.to_bool(configuration.get("gate_broken"))
	traitor_bonus = clampi(DataConvert.to_int(configuration.get("traitor_bonus")), 0, 10000)
	var targets: Variant = configuration.get("sabotage", [])
	if targets is Array:
		for kind: Variant in targets:
			buildings.append(str(kind))


## The gate a battle opens with when it was broken before: open, grate up.
func install(world: SimWorld) -> void:
	if gate_broken:
		_break_gate(world, false)


func update(world: SimWorld) -> void:
	_count_fallen(world)
	var siege := world.siege
	if siege.phase != SiegeBattle.Phase.ASSAULT:
		return
	var period := rules.traitor_hard_period_ticks if hard else rules.traitor_period_ticks
	if not gate_broken and world.tick % period == 0 and _roll(world, traitor_chance()):
		_break_gate(world, true)
	var sabotage := rules.saboteur_hard_chance if hard else rules.saboteur_chance
	if world.tick % rules.saboteur_period_ticks == 0 and _roll(world, sabotage):
		_sabotage(world)


## The traitors' chance now (hundredths of a percent): base, the fallen's weight, the cap.
func traitor_chance() -> int:
	var base := rules.traitor_hard_chance if hard else rules.traitor_chance
	var weight := traitor_bonus + fallen * rules.traitor_death_bonus
	return mini(rules.traitor_chance_cap, base + weight)


func checksum() -> int:
	return hash([gate_broken, fallen, sabotaged])


static func _roll(world: SimWorld, chance: int) -> bool:
	return chance > 0 and world.rng.randi_range(0, 9999) < chance


func _count_fallen(world: SimWorld) -> void:
	var ours := 0
	for unit in world.units:
		ours += int(unit.team == 0 and not unit.def.has_tag(&"civilian"))
	if _ours >= 0 and ours < _ours:
		fallen += _ours - ours
	_ours = ours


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
			tower.hp = maxi(0, tower.hp - damage)
			siege.message("Saboteurs! A tower was blown up (%d damage)", [damage])
		else:
			tower.ready_at = SILENT
			siege.message("Saboteurs! A tower is out of action for the day")
	elif pick == towers.size():
		var damage := world.rng.randi_range(rules.saboteur_damage_min, rules.saboteur_damage_max)
		siege.keep.damage(world, damage)
		siege.message("Saboteurs! A blast at the castle (%d damage)", [damage])
	else:
		var kind := buildings[pick - towers.size() - 1]
		if kind not in sabotaged:
			sabotaged.append(kind)
		siege.message("Saboteurs! %s is out of action tomorrow", [kind.capitalize()])
