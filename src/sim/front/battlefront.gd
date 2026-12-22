class_name Battlefront
extends RefCounted
## Optional campaign rules. Every parameter comes from the replay setup; numbers come from
## the "front", "weather" and "traits" sections of data/rules.json.

## Difficult ground, in world px: a ford across the river, a mountain pass and a harbour.
## These describe the map layout, not balance, so they stay with the code that draws them.
const FORD_X: float = 1300.0
const FORD_HALF_WIDTH: float = 83.0
const FORD_BANK: float = 80.0
const PASS_X: float = 1120.0
const PASS_HALF_WIDTH: float = 180.0
const PORT_X: float = 1150.0
const PORT_DEPTH_SHARE: float = 0.73

var faction: Dictionary
var weather: String
var terrain: String
## The fortress: "plain", "hill" (a slope before the wall), "river" (a river with a causeway
## to the gate and a water gate) or "double" (an outer palisade). See FrontRules.
var layout: String = "plain"
var objective: String
var boss: bool
var boss_kind: StringName
var boss_squad: int = -1
var boss_engine: int = -1
var camp_id: int = -1
var evacuated: int = 0
var raised: int = 0
var evac_started: bool = false
## "well": poison points so far (see FrontRules) and whether the well is lost.
var well_taint: int = 0
var well_lost: bool = false
var faction_id: String
var front_rules: FrontRules
var weather_rules: RulesCatalog.Weather
var _wall_x: float = 0.0
var _gate_y: float = 0.0
## The field before the castle's front, without the room beside its walls; empty in the open.
var _band: Rect2


func _init(db: GameDB, rules: Dictionary, raid: bool) -> void:
	faction_id = str(rules["faction"])
	faction = db.factions.factions[faction_id]
	front_rules = db.rules.front
	weather_rules = db.rules.weather
	weather = "night" if raid else str(rules["weather"])
	terrain = str(rules["terrain"])
	var shape := str(rules.get("layout", "plain"))
	layout = shape if shape in FactionCatalog.LAYOUTS else "plain"
	objective = "hold" if raid else str(rules["objective"])
	boss = not raid and (DataConvert.to_bool(rules.get("boss")) or objective == "commander")
	boss_kind = StringName(str(rules.get("boss_id", faction["boss"])))


func install(world: SimWorld) -> void:
	var siege := world.siege
	var wall := siege.fortress
	_wall_x = wall.x
	_band = wall.bounds
	_gate_y = wall.segments[wall.gate_index].center()
	_install_water(world)
	# The march fortress already has two front and two rear gates. Scenario-specific
	# openings still apply to legacy fields, not to the fixed four-gate perimeter.
	if wall.ring == null:
		if layout == "river":
			wall.segments[water_gate(wall)].gate = true
		if objective == "gates":
			wall.segments[wall.gate_index - 1].gate = true
	if objective == "sortie":
		var gate := wall.segments[wall.gate_index]
		gate.leaves_open = true
		camp_id = siege.add_machine(&"field_camp", gate.index, wall.face(gate, 1, 118.0)).id
	siege.message("%s · %s · %s", description_parts())


func _install_water(world: SimWorld) -> void:
	if terrain != "ford" and terrain != "port" and layout != "river":
		return
	var field := world.bounds
	var water := FrontWater.new(field)
	if terrain == "ford":
		water.add_band(FORD_X - FORD_HALF_WIDTH, FORD_X + FORD_HALF_WIDTH, _gate_y, FORD_BANK)
	elif terrain == "port":
		var shore := shore_of(world.siege.fortress.bounds)
		water.add_area(Rect2(PORT_X, shore, field.end.x - PORT_X, field.end.y - shore))
	if layout == "river":
		water.add_band(
			_wall_x + front_rules.river_near,
			_wall_x + front_rules.river_far,
			_gate_y,
			front_rules.causeway_half
		)
	if not water.areas.is_empty():
		water.install(world)


func update(world: SimWorld) -> void:
	if objective == "evacuate":
		if not evac_started:
			_start_evacuation(world)
		_evacuation(world)
	elif objective == "well" and world.siege.phase == SiegeBattle.Phase.ASSAULT:
		_guard_well(world)
	if world.tick % SimWorld.TICK_RATE == 0:
		_raise(world)


func _start_evacuation(world: SimWorld) -> void:
	evac_started = true
	var wall := world.siege.fortress
	for row: int in [wall.gate_index - 1, wall.gate_index + 1]:
		var squad := world.spawn_squad(
			&"refugees", 0, wall.face(wall.segments[row], 0, 165.0), Vector2.LEFT
		)
		squad.issue(
			SquadOrder.new(
				SimSquad.Order.MOVE,
				Vector2(world.siege.objective_x - 100.0, squad.anchor.y),
				Vector2.LEFT
			),
			false
		)


func _evacuation(world: SimWorld) -> void:
	for unit in world.units:
		if (
			unit.def.has_tag(&"civilian")
			and unit.is_alive()
			and unit.pos.x <= world.siege.objective_x
		):
			unit.state = SimUnit.State.FLED
			evacuated += 1


## Where the well stands: in the courtyard, halfway between the keep and the wall.
func well_point(world: SimWorld) -> Vector2:
	var siege := world.siege
	var wall := siege.fortress
	return Vector2(lerpf(siege.objective_x, wall.x, 0.5), wall.bounds.get_center().y)


## Attackers inside the walls make for the well; every enemy soldier at it poisons it.
func _guard_well(world: SimWorld) -> void:
	if well_lost:
		return
	var well := well_point(world)
	var reach := front_rules.well_radius
	var wall := world.siege.fortress
	var near := 0
	for squad in world.squads:
		if squad.team != 1 or squad.routed or squad.wall_section >= 0 or not squad.is_alive():
			continue
		if wall.side(squad.anchor) >= 0.0 or (wall.west_field and wall.ring.outside(squad.anchor)):
			continue
		if squad.order == SimSquad.Order.NONE and squad.anchor.distance_to(well) > reach * 0.5:
			squad.issue(SquadOrder.new(SimSquad.Order.ATTACK_MOVE, well, Vector2.LEFT), false)
		for unit in squad.members:
			if (
				unit.is_alive()
				and unit.z == 0.0
				and unit.pos.distance_squared_to(well) <= reach ** 2
			):
				near += 1
	if near > 0:
		well_taint = mini(front_rules.well_poison_ticks, well_taint + near)
	else:
		well_taint = maxi(0, well_taint - front_rules.well_recover)
	if well_taint >= front_rules.well_poison_ticks:
		well_lost = true
		world.siege.message("The well is poisoned")


## True once the goal can no longer be reached: the battle is lost at once.
func objective_failed(_world: SimWorld) -> bool:
	return objective == "well" and well_lost


## True once the goal is reached early: "commander" ends in victory when he falls.
func objective_won(world: SimWorld) -> bool:
	return objective == "commander" and _boss_down(world)


func _boss_down(world: SimWorld) -> bool:
	var engine := world.siege.get_machine(boss_engine)
	var killed := boss_squad > 0 and world.get_squad(boss_squad) == null
	return killed or (engine != null and not engine.active())


func raise_limit(world: SimWorld) -> int:
	return front_rules.raise_limit + FactionDoctrine.raise_bonus(world)


func _raise(world: SimWorld) -> void:
	if raised >= raise_limit(world) or world.corpses.is_empty():
		return
	var eligible := world.squads.duplicate()
	for caster: SimSquad in eligible:
		if not caster.def.has_tag(&"necromancer") or caster.support_ready > world.tick:
			continue
		for i in world.corpses.size():
			var body := world.corpses[i]
			if (
				body.def.has_tag(&"raised")
				or caster.anchor.distance_squared_to(body.pos) > front_rules.raise_range ** 2
			):
				continue
			if world.siege.fortress.blocks_line(caster.anchor, body.pos, 0.0):
				continue
			raise_corpse(world, caster, i)
			caster.support_ready = world.tick + front_rules.raise_cooldown_ticks
			world.siege.message("The dead are rising")
			break
		if raised >= raise_limit(world):
			return


## Turns corpse [param index] into a risen squad of [param caster]'s team.
func raise_corpse(world: SimWorld, caster: SimSquad, index: int) -> void:
	var body := world.corpses[index]
	world.corpses.remove_at(index)
	world.spawn_squad(&"risen", caster.team, body.pos, caster.facing)
	raised += 1


func tunnel(world: SimWorld, squad: SimSquad) -> bool:
	if not squad.def.burrower or squad.tunnel_open:
		return false
	var wall := world.siege.fortress
	var lane := wall.segment(squad.assault_lane)
	if lane == null:
		lane = wall.segments[clampi(squad.assault_lane, 0, wall.segments.size() - 1)]
	var hole := wall.face(lane, 1, squad.def.radius + 10)
	if squad.anchor.distance_squared_to(hole) > 31.0 ** 2:
		SquadAI.move_for_siege(world, squad, hole, 22.0)
		return true
	if squad.tunnel_ready == 0:
		squad.tunnel_ready = world.tick + front_rules.tunnel_ticks
		world.siege.message("Tunnel detected: %s", [WallNames.at(world, lane.index)], lane.index)
	if world.tick >= squad.tunnel_ready:
		squad.tunnel_open = true
	return not squad.tunnel_open


func objective_met(world: SimWorld) -> bool:
	match objective:
		"evacuate":
			return evacuated >= front_rules.evacuate_required
		"sortie":
			var camp := world.siege.get_machine(camp_id)
			return camp != null and not camp.active()
		"gates":
			return world.siege.fortress.segments.any(
				func(segment: SiegeSegment) -> bool: return segment.gate and segment.hp > 0
			)
		"boss", "commander":
			return _boss_down(world)
		"well":
			return not well_lost
	return true


## English faction name, weather and goal (the UI translates each part).
func description_parts() -> Array:
	var goals := {
		"hold": "Hold the keep",
		"evacuate": "Evacuate %d refugees" % front_rules.evacuate_required,
		"sortie": "Destroy the siege camp",
		"gates": "Keep one of the two gates standing",
		"boss": "Defeat the enemy commander",
		"well": "Keep the enemy away from the well",
		"commander": "Slay the enemy commander: his army flees when he falls",
	}
	return [str(faction["name"]), weather.capitalize(), goals.get(objective, "Hold the keep")]


func description() -> String:
	return " · ".join(PackedStringArray(description_parts()))


## The section that becomes the water gate in the "river" layout (near the river's end).
static func water_gate(wall: SiegeFortress) -> int:
	if wall.ring != null:
		return wall.segments.size() - 1 - wall.gate_index
	return mini(1, wall.segments.size() - 1)


## Where the sea of a port begins on [param band].
static func shore_of(band: Rect2) -> float:
	return band.position.y + band.size.y * PORT_DEPTH_SHARE


## How fast the ground at [param point] of [param field] is walked.
func speed(point: Vector2, field: Rect2) -> float:
	var band := _band if _band.has_area() else field
	return _terrain_speed(point, band) * layout_speed(point)


## Slow ground of the fortress layout at [param point]; the gate approach stays open.
func layout_speed(point: Vector2) -> float:
	var out := point.x - _wall_x
	var on_causeway := absf(point.y - _gate_y) <= front_rules.causeway_half
	match layout:
		"hill":
			if out > 40.0 and out < front_rules.hill_slope:
				return front_rules.hill_speed
		"river":
			if out > front_rules.river_near and out < front_rules.river_far and not on_causeway:
				return front_rules.river_speed
		"double":
			if absf(out - front_rules.palisade_x) < front_rules.palisade_depth and not on_causeway:
				return front_rules.palisade_speed
	return 1.0


func _terrain_speed(point: Vector2, band: Rect2) -> float:
	var middle := band.get_center().y
	if (
		terrain == "ford"
		and absf(point.x - FORD_X) < FORD_HALF_WIDTH
		and absf(point.y - middle) > FORD_BANK
	):
		return weather_rules.ford_speed
	if terrain == "pass" and point.x > PASS_X and absf(point.y - middle) > PASS_HALF_WIDTH:
		return weather_rules.pass_speed
	if terrain == "port" and point.x > PORT_X and point.y > shore_of(band):
		return weather_rules.port_speed
	return 1.0


## Whether a matchlock of [param team] fires: in the rain it may misfire (a misfortune, which
## an arcane tower wards for the defenders).
func firearm_ready(world: SimWorld, team: int = 1) -> bool:
	if weather != "rain":
		return true
	var misfire := weather_rules.rain_misfire_chance
	return not Misfortune.strikes(world, Misfortune.Kind.MISFIRE, misfire, team)


func visibility() -> float:
	return weather_rules.low_visibility if weather in ["fog", "night"] else 1.0


func checksum() -> int:
	var parts: Array = [
		str(faction["name"]),
		weather,
		terrain,
		objective,
		boss_squad,
		boss_engine,
		camp_id,
		evacuated,
		raised,
		evac_started
	]
	if layout != "plain":  # only here, so the other battles keep their checksums
		parts.append(layout)
	if objective == "well":
		parts.append_array([well_taint, well_lost])
	return hash(parts)
