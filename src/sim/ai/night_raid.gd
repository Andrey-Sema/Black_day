class_name NightRaid
extends RefCounted
## A short, finite raid using the campaign's existing budget and difficulty limits.
## A detachment gets both a way in and defenders to escort it, or stays with the main push.

## Different approaches need at least two intervals between their centers, not adjacent
## lanes that fall in the same kill zone.
const MIN_FRONT_SEPARATION: float = 225.0
const SCOUT_WIDTH: float = 140.0
## Smoke begins before the nearest ranks take sustained fire, not on the distant spawn edge.
const SMOKE_CONTACT: float = 245.0
const SMOKE_SECONDS: int = 7


static func send(world: SimWorld, d: AssaultDirector) -> void:
	var doctrine: Dictionary = world.front.faction if world.front != null else {}
	d.main_section = _lane(world, d, -1)
	var threat := _threat(world, d.main_section)
	var line := StringName(str(doctrine.get("line", "rondashier")))
	var support := StringName(str(doctrine.get("special", "crossbowman")))
	var role := _observed_role(world, threat)
	var escort := _escort(doctrine, role, line)
	var flank := StringName(str(doctrine.get("flank", "scout_rider")))
	var other := _lane(world, d, d.main_section)
	d._form_up(world, threat, false)
	_open(world, d, d.main_section, d.budget)
	d._squad(world, escort, d.main_section, d.budget, 110.0)
	d._squad(world, support, d.main_section, d.budget, 155.0)
	var saboteur := d._squad(world, &"saboteur", d.main_section, d.budget, 120.0, false)
	if saboteur != null:
		d.raid_smoke_squad = saboteur.id
	var split := (
		d.difficulty >= AssaultDirector.Difficulty.VETERAN
		or (d.oaths & AssaultDirector.Oath.DOUBLE_FRONT) != 0
	)
	if split:
		var west := _western_lane(world, d, other)
		var sent := west >= 0 and _second_front(world, d, doctrine, west, line, flank)
		if not sent and other >= 0:
			_second_front(world, d, doctrine, other, line, flank)
	# Use part of the gold that previously sat idle, but retain the existing per-difficulty
	# squad bounds. Role-specific support comes before generic follow-up.
	var follow_up: Array[StringName] = [line, escort, support]
	if (d.oaths & AssaultDirector.Oath.DREAD) != 0:
		follow_up.append(&"wight")
	d.extra_squads = d._per_difficulty(d.rules.extra_squads)
	d._reinforce(world, follow_up, d.main_section, d.budget, 195.0)
	d.waves += 1
	d.next_wave = world.tick + SideStats.slow_clock(world, d.rules.wave_interval_ticks)
	AssaultDirector.announce(
		world,
		"Night raid: %s, %s; %d/%d gold",
		[WallNames.at(world, d.main_section), role, d.spent, d.budget]
	)
	AssaultDirector.announce(world, "The enemy attacks in %s formation", [d.plan.title()])


static func _second_front(
	world: SimWorld,
	d: AssaultDirector,
	doctrine: Dictionary,
	lane: int,
	line: StringName,
	flank: StringName
) -> bool:
	var wall := world.siege.fortress
	var section := wall.segment(lane)
	var escort := _escort(doctrine, _observed_role(world, _threat(world, lane)), line)
	# A horse cannot climb a ladder: for a standing wall the accompanying squad is foot.
	var support := flank if section.passable() or section.gate else &"crossbowman"
	var engine := _equipment(world, section)
	var engine_cost: int = d.rules.engine_cost.get(String(engine), 0)
	var cost := world.db.get_unit(escort).cost_gold + world.db.get_unit(support).cost_gold
	if d.spent + cost + engine_cost > d.budget:
		return false
	if wall.west_section(lane):
		if engine != &"":
			d.spent += engine_cost
			WestAssault.deploy_engine(world, d, engine, section)
		d._squad_at(world, escort, lane, WestAssault.entry(world, section, 0, 0.0))
		d._squad_at(world, support, lane, WestAssault.entry(world, section, 0, 65.0))
	else:
		_open(world, d, lane, d.budget)
		d._squad(world, escort, lane, d.budget, 120.0, false)
		d._squad(world, support, lane, d.budget, 175.0, false)
	var message := "Western night raid · %s" if wall.west_section(lane) else ("Second front: %s")
	AssaultDirector.announce(world, message, [WallNames.at(world, lane)])
	return true


## A diversion may change sides, not multiply. On equal scouting evidence retain the usual lane.
static func _western_lane(world: SimWorld, d: AssaultDirector, east: int) -> int:
	if not d.west_raid:
		return -1
	var wall := world.siege.fortress
	var lowest := _score(world, d, wall.segment(east)) if east >= 0 else INF
	var lane := -1
	for section in wall.ring.rear_sections():
		if section.closed and not section.gate and section.hp > 0:
			continue  # a tower of the castle: no ladder reaches a walk there
		var score := _score(world, d, section)
		if score < lowest:
			lowest = score
			lane = section.index
	return lane


## A spent charge alone does not open intact masonry. Bring repeatable damage against
## closed gates and climbable access against high walls; only finish fragile sections by blast.
static func _equipment(world: SimWorld, section: SiegeSegment) -> StringName:
	if section.passable():
		return &""
	var charge := &"petardier" if section.gate else &"miner"
	if section.hp <= world.siege.catalog.machines[charge].damage:
		return charge
	return &"ram" if section.gate else &"ladder"


static func _open(world: SimWorld, d: AssaultDirector, lane: int, limit: int) -> void:
	var section := world.siege.fortress.segments[lane]
	var engine := _equipment(world, section)
	if engine != &"":
		d._engine(world, engine, lane, limit, 88.0)


static func _observed_role(world: SimWorld, threat: Vector2i) -> String:
	var rules := world.db.rules.stratagems
	if threat.y >= rules.adapt_riders and threat.y > threat.x:
		return "brace"
	if threat.x >= rules.adapt_ranged:
		return "screen"
	return "line"


static func _escort(doctrine: Dictionary, role: String, line: StringName) -> StringName:
	match role:
		"brace":
			return StringName(str(doctrine.get(role, "pikeman")))
		"screen":
			return StringName(str(doctrine.get(role, "pavise")))
	return line


static func _lane(world: SimWorld, d: AssaultDirector, excluded: int) -> int:
	var wall := world.siege.fortress
	var best := -1
	var best_score := INF
	for section in wall.segments:
		if (
			excluded >= 0
			and (absf(wall.segments[excluded].center() - section.center()) < MIN_FRONT_SEPARATION)
		):
			continue
		var score := _score(world, d, section)
		if score < best_score:
			best = section.index
			best_score = score
	return best


static func _score(world: SimWorld, d: AssaultDirector, section: SiegeSegment) -> float:
	var wall := world.siege.fortress
	var threat := _threat(world, section.index)
	var strength := 0.0 if section.passable() else float(section.hp)
	var travel := absf(section.center() - wall.segments[wall.gate_index].center()) * 0.65
	var tower := world.siege.tower_on(section.index)
	var sentry := 150.0 if tower != null and tower.hp > 0 and tower.profile.damage > 0 else 0.0
	var losses := AssaultIntel.pressure(d.recent_lane_losses, section.index)
	return (
		strength
		+ travel
		+ sentry
		+ losses
		+ AttackPlan.crossfire(world.siege, section)
		+ threat.x * 8.0
		+ threat.y * 5.0
	)


## Only exposed defenders matter: the rampart and the outside approach are visible to scouts;
## troops waiting inside the courtyard are not, and no player resources or orders are read.
static func _threat(world: SimWorld, lane: int) -> Vector2i:
	var wall := world.siege.fortress
	var middle := wall.segment(lane).center()
	var west := wall.west_section(lane)
	var result := Vector2i.ZERO
	for squad in world.squads:
		if absf(squad.anchor.y - middle) > SCOUT_WIDTH:
			continue
		var visible := _scouted_west(wall, squad) if west else AssaultIntel.scouted(wall, squad)
		if not visible:
			continue
		if squad.def.is_ranged():
			result.x += squad.members.size()
		if squad.def.has_tag(&"cavalry"):
			result.y += squad.members.size()
	return result


static func _scouted_west(wall: SiegeFortress, squad: SimSquad) -> bool:
	if squad.team != 0 or squad.routed or not squad.is_alive() or squad.def.has_tag(&"civilian"):
		return false
	if squad.wall_section >= 0 and not FieldRamparts.is_field(squad.wall_section):
		return wall.west_section(squad.wall_section)
	var depth := wall.ring.rear_x - squad.anchor.x
	return depth >= 0.0 and depth <= AssaultIntel.SCOUT_DEPTH


static func update_smoke(world: SimWorld, d: AssaultDirector) -> void:
	if d.raid_smoke_squad < 0:
		return
	var squad := world.get_squad(d.raid_smoke_squad)
	if squad == null or not squad.is_alive() or squad.routed:
		d.raid_smoke_squad = -1
		return
	var wall := world.siege.fortress
	if squad.anchor.x - wall.x > SMOKE_CONTACT:
		return
	d.raid_smoke_squad = -1
	d.smoke = squad.anchor + Vector2.LEFT * (d.rules.smoke_radius * 0.45)
	d.smoke_until = world.tick + SMOKE_SECONDS * SimWorld.TICK_RATE
	AssaultDirector.announce(
		world, "Saboteurs advance under smoke: %s", [WallNames.at(world, squad.assault_lane)]
	)
