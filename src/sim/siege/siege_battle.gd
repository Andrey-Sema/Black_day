class_name SiegeBattle
extends RefCounted
## Optional fortress rules for a battle. Open-field battles never enter these systems.

enum Phase { ASSAULT, NIGHT, FINISHED }

const MOUNT_DISTANCE: float = 30.0
const EXIT_DELAY: int = SimWorld.TICK_RATE * 2
const RECENT_EVENTS: int = 6
## Towers stand anywhere along the wall but at least this far apart (field px along y;
## TowerLines sets neighbours in two lines so their pictures do not run into each other).
## 0.18.0: three quarters of a wall section (was one section: players found the towers too
## far apart) ...
const TOWER_SPACING: int = 96
## ... and this far from the ends of the wall.
const TOWER_MARGIN: int = 40
const TOO_CLOSE: String = "too close to another tower"
## Where the powder store stands: this far behind the wall line and this far south of the gate
## road (field px).
const POWDER_SETBACK: float = 300.0
const POWDER_SIDE: float = 170.0

var catalog: SiegeCatalog
var fortress: SiegeFortress
var machines: Array[SiegeMachine] = []
## Towers by site (field y along the wall, px); several may share a wall section.
var towers: Dictionary[int, SiegeTower] = {}
## Walls, towers and traps built on the open field rather than on the keep's wall.
var works: FieldWorks
## Where the attackers have died and traps wait (their routing round field works).
var danger: DangerMap = DangerMap.new()
var traps: Dictionary[int, SiegeTrap] = {}
var shots: Array[SiegeShot] = []
var tasks: Dictionary[int, SiegeTask] = {}
var phase: Phase = Phase.ASSAULT
var winner: int = SimWorld.NO_WINNER
var assault_end: int
## The "Iron gate" challenge: the gate and its grate cannot be opened.
var gate_sealed: bool = false
## Story keep upgrades (percent): less damage to walls, stronger and longer-reaching towers.
var wall_guard: int = 0
var tower_damage: int = 0
var tower_reach: int = 0
## Towers' extra health in percent (a doctrine, DoctrineDrill.fortify), also for towers built
## during the battle.
var tower_health: int = 0
## Percent faster fire of the keep's towers (school of bow and powder) and of the attackers'
## engines (their camp's warehouse).
var tower_rate: int = 0
var engine_rate: int = 0
## Quarry workers mending in battle (SiegeQuarry), beyond the quarry's base crew.
var quarry_workers: int = 0
var night_end: int = 0
var objective_x: float
## The castle: its health, its hold timer and its upgrades (SiegeKeep).
var keep: SiegeKeep
## Campaign battle events: traitors at the gate, saboteurs (null outside the campaign).
var incidents: SiegeIncidents
var powder_position: Vector2
var powder_hp: int
var powder_heat: int = 0
var warning_log: PackedStringArray = []
var notice_count: int = 0
var notices: Array[Array] = []  ## [template, args] pairs matching warning_log

var engine_revision: int = 0
var scratch: Array[SimUnit] = []  ## reusable buffer for grid searches (TowerTargeting)
var _next_engine_id: int = 1
var _machines_by_id: Dictionary[int, SiegeMachine] = {}
var _night_repair: bool = true


func _init(p_catalog: SiegeCatalog, bounds: Rect2) -> void:
	catalog = p_catalog
	fortress = SiegeFortress.new(catalog, bounds)
	works = FieldWorks.new(catalog, fortress)
	works.wall_traps = traps
	assault_end = roundi(catalog.number("assault_seconds") * SimWorld.TICK_RATE)
	objective_x = catalog.number("objective_x")
	# The powder store stands in the courtyard south of the gate road, well back from the
	# wall (it used to lean on the gatehouse, among the towers).
	powder_position = Vector2(
		fortress.x - POWDER_SETBACK, fortress.segments[fortress.gate_index].center() + POWDER_SIDE
	)
	powder_hp = roundi(catalog.number("powder_hp"))
	var gate_road := fortress.segments[fortress.gate_index].center()
	keep = SiegeKeep.new(catalog, Vector2(objective_x, gate_road))


func add_machine(kind: StringName, section: int, position: Vector2) -> SiegeMachine:
	var machine := SiegeMachine.new(_next_engine_id, catalog.machines[kind], section, position)
	machines.append(machine)
	_machines_by_id[machine.id] = machine
	_next_engine_id += 1
	engine_revision += 1
	return machine


func get_machine(id: int) -> SiegeMachine:
	return _machines_by_id.get(id)


func prune_spent_engines() -> void:
	var cutoff := maxi(0, machines.size() - 12)
	var kept: Array[SiegeMachine] = []
	for index in machines.size():
		var machine := machines[index]
		if index < cutoff and not machine.active():
			_machines_by_id.erase(machine.id)
			engine_revision += 1
		else:
			kept.append(machine)
	machines = kept


## Records a notice for the player. [param template] is an English msgid with "%" slots and
## [param args] its values; the UI translates both (see UiText.notice), logs keep English.
func message(template: String, args: Array = []) -> void:
	notice_count += 1
	warning_log.append(template % args if not args.is_empty() else template)
	notices.append([template, args])
	if warning_log.size() > RECENT_EVENTS:
		warning_log.remove_at(0)
		notices.remove_at(0)


func damage_wall(world: SimWorld, section: SiegeSegment, amount: int) -> void:
	var already_broken := section.hp == 0
	if wall_guard > 0 and amount > 0:
		amount = maxi(1, amount * (100 - wall_guard) / 100)
	section.damage(amount)
	if not already_broken and section.hp == 0:
		section.captured = false
		message("Breach at section %d", [section.index + 1])
		if world.talk != null:
			var nearest: SimSquad = null
			for squad in world.squads:
				if squad.team == 0 and not squad.routed and squad.is_alive():
					var close := fortress.center(section).distance_to(squad.anchor)
					if (
						nearest == null
						or close < fortress.center(section).distance_to(nearest.anchor)
					):
						nearest = squad
			world.talk.note(nearest, &"breach")
		for squad in world.squads:
			if squad.wall_section == section.index:
				dismount(world, squad, squad.team)
				for member in squad.members:
					Combat.apply_damage(
						world, member, maxi(1, member.max_hp / 6), fortress.center(section)
					)
		for tower in towers_on(section.index):
			tower.hp = 0


func repair_wall(world: SimWorld, section: SiegeSegment, amount: int) -> void:
	if section.captured or section.heat_until > world.tick:
		return
	if section.hp == 0 and fortress.occupied(section, world.units):
		return
	var rebuilding := section.hp == 0
	section.repair(amount)
	if rebuilding and section.hp > 0 and section.gate:
		section.reset_gate()
		if incidents != null and section.index == fortress.gate_index:
			incidents.gate_broken = false


func needs_repair(section: SiegeSegment) -> bool:
	if section.captured:
		return false
	if section.hp < section.max_hp:
		return true
	for tower in towers_on(section.index):
		if tower.hp > 0 and tower.hp < tower.max_hp(catalog):
			return true
	return false


## Mends the standing towers of [param section] by [param amount], or by [param percent] of
## their full health when it is set (a paid repair: a big tower mends as fast as a small one).
func repair_tower(section: SiegeSegment, amount: int, tick: int, percent: int = 0) -> void:
	if section.captured:
		return
	for tower in towers_on(section.index):
		var full := tower.max_hp(catalog)
		var mend := maxi(1, full * percent / 100) if percent > 0 else amount
		if tower.hp > 0 and tower.heat_until <= tick and tower.struck_until <= tick:
			tower.hp = mini(full, tower.hp + mend)


func set_gate(world: SimWorld, operation: SiegeCommand.Action, index: int = -1) -> void:
	var section := fortress.segments[fortress.gate_index if index < 0 else index]
	if not section.gate:
		return
	if section.hp == 0 or section.captured:
		return
	var closing := (
		operation == SiegeCommand.Action.CLOSE_GATE or operation == SiegeCommand.Action.LOWER_GRATE
	)
	if gate_sealed and not closing:
		message("The gate is sealed by the challenge")
		return
	if incidents != null and incidents.gate_broken and section.index == fortress.gate_index:
		message("The gate mechanism is broken: mend it between battles")
		return
	if closing and section.passable() and fortress.occupied(section, world.units):
		message("Gate passage occupied")
		return
	match operation:
		SiegeCommand.Action.OPEN_GATE:
			section.leaves_open = true
		SiegeCommand.Action.CLOSE_GATE:
			section.leaves_open = false
		SiegeCommand.Action.RAISE_GRATE:
			section.grate_raised = true
		SiegeCommand.Action.LOWER_GRATE:
			section.grate_raised = false


## Builds a tower of [param kind] at [param site] (field y along the wall), or at the middle
## of [param section] when [param site] is negative. Wreckage nearby is cleared away.
func build_tower(section: int, kind: StringName, site: int = -1) -> void:
	var spot := default_site(fortress.segments[section]) if site < 0 else site
	if not tower_blocker(spot).is_empty():
		return
	for key: int in towers.keys():
		if key != spot and absi(key - spot) < TOWER_SPACING:
			towers.erase(key)  # a wreck (tower_blocker() refused standing towers)
	towers[spot] = SiegeTower.new(fortress.section_at(spot).index, catalog.towers[kind], spot)
	towers[spot].toughen(tower_health, catalog)


## Why no tower can stand at [param site], or "" when one can.
func tower_blocker(site: int) -> String:
	var field := fortress.bounds
	if site < field.position.y + TOWER_MARGIN or site > field.end.y - TOWER_MARGIN:
		return "too close to the field edge"
	var place := fortress.section_at(site)
	if place.hp == 0:
		return "section breached"
	if place.captured:
		return "section captured"
	for tower: SiegeTower in towers.values():
		if tower.hp > 0 and absi(tower.site - site) < TOWER_SPACING:
			return TOO_CLOSE
	return ""


## The standing tower within TOWER_SPACING of [param site] closest to it, or null.
func tower_near(site: int) -> SiegeTower:
	var best: SiegeTower
	for tower: SiegeTower in towers.values():
		var gap := absi(tower.site - site)
		if tower.hp > 0 and gap < TOWER_SPACING and (best == null or gap < absi(best.site - site)):
			best = tower
	return best


## Site of a tower placed in the middle of [param section] (the old fixed slot).
static func default_site(section: SiegeSegment) -> int:
	return roundi(section.center())


## Towers standing on wall section [param section], wrecks included, in build order.
func towers_on(section: int) -> Array[SiegeTower]:
	var found: Array[SiegeTower] = []
	for tower: SiegeTower in towers.values():
		if tower.section == section:
			found.append(tower)
	return found


## The tower on [param section] closest to [param site] (the middle when negative); a
## standing tower wins over a wreck. Null when the section has none.
func tower_on(section: int, site: int = -1) -> SiegeTower:
	var spot := default_site(fortress.segments[section]) if site < 0 else site
	var best: SiegeTower
	for tower in towers_on(section):
		if (
			best == null
			or (tower.hp > 0 and best.hp == 0)
			or (
				(tower.hp > 0) == (best.hp > 0) and absi(tower.site - spot) < absi(best.site - spot)
			)
		):
			best = tower
	return best


func build_trap(section: int, kind: StringName) -> void:
	var place := fortress.segments[section]
	var current: SiegeTrap = traps.get(section)
	if not place.captured and (current == null or current.spent):
		var tower_position := fortress.face(place, 1, 100.0)
		traps[section] = SiegeTrap.new(section, catalog.traps[kind], tower_position)


func upgrade_tower(section: int, branch: SiegeTower.Branch, site: int = -1) -> void:
	var tower := tower_on(section, site)
	if tower != null and not fortress.segments[section].captured:
		tower.upgrade(branch, catalog)


func toggle_night_repair() -> void:
	_night_repair = not _night_repair


func night_repair_enabled() -> bool:
	return _night_repair


func advance_night(world: SimWorld) -> void:
	if phase != Phase.NIGHT:
		return
	if _night_repair and world.tick % SimWorld.TICK_RATE == 0:
		var amount := roundi(catalog.number("repair"))
		for section in fortress.segments:
			repair_wall(world, section, amount)
			repair_tower(section, amount, world.tick)
	if world.tick >= night_end:
		phase = Phase.FINISHED
		message("Night repairs complete")


## Mounts at the requested place or the nearest place on this section. Defenders reserve
## individual positions and can only finish the climb when the whole squad fits.
func mount(world: SimWorld, squad: SimSquad, section: SiegeSegment, place: int = -1) -> bool:
	if section.hp <= 0:
		return false
	if place < 0:
		place = WallPlaces.pick(world, squad, section.index, false).y
	if place < 0:
		return false
	var slots := PackedVector2Array()
	if squad.team == 0:
		slots = works.free_rampart_slots(world, squad, section, place)
		if slots.size() < squad.members.size():
			return false
	squad.wall_section = section.index
	squad.wall_place = place
	squad.wall_since = world.tick
	squad.finish_order()
	squad.order_queue.clear()
	squad.facing = Vector2.RIGHT if squad.team == 0 else Vector2.LEFT
	squad.spacing_cap = squad.def.radius * catalog.number("wall_spacing")
	squad.file_cap = squad.files_along(WallPlaces.length(self, section))
	squad.anchor = WallPlaces.stand(self, squad, section, place)
	if not slots.is_empty():
		var center := Vector2.ZERO
		for index in squad.members.size():
			center += slots[index]
		squad.anchor = center / squad.members.size()
	squad.prev_anchor = squad.anchor
	squad.refresh_formation()
	for member in squad.members:
		member.z = fortress.height
		if not slots.is_empty():
			member.rampart_slot = slots[member.slot_index]
			_relocate(world, member, member.rampart_slot)
			continue
		_relocate(
			world,
			member,
			fortress.walk_step(
				section.index, squad.slot_position(member.slot_index), member.def.radius
			)
		)

	return true


func dismount(world: SimWorld, squad: SimSquad, side_team: int) -> void:
	var index := squad.wall_section
	var section := fortress.segments[index]
	var old_files := squad.file_cap
	var old_spacing := squad.spacing_cap
	squad.wall_section = -1
	squad.file_cap = 0
	squad.spacing_cap = 0.0
	squad.refresh_formation()
	var padding := squad.back_extent() + 18.0
	if side_team == 0:
		# Surviving rear layers still occupy the ground when a front layer was destroyed.
		for row in range(1, FieldWorks.RAMPART_ROWS + 1):
			if works.wall_at(works.attached_center(section, row)) != null:
				padding = squad.back_extent() + 18.0 + row * fortress.half_width * 2.0
	var preferred := fortress.face(section, side_team, padding)
	if side_team == 0 and DefenderGround.place(world, squad, preferred):
		return
	if side_team == 0 and section.hp > 0:
		# Keep an occupied rampart rather than dropping through a blocked landing.
		squad.wall_section = index
		squad.file_cap = old_files
		squad.spacing_cap = old_spacing
		squad.refresh_formation()
		return
	DefenderGround.land(world, squad, preferred)


func anchor_goal(squad: SimSquad, destination: Vector2) -> Vector2:
	var radius := squad.def.radius
	if squad.def.flyer or squad.tunnel_open:
		return destination
	if squad.wall_section >= 0:
		return (
			squad.anchor
			if squad.has_rampart_positions()
			else fortress.walk_step(squad.wall_section, destination, radius)
		)
	var goal := fortress.ground_goal(squad.anchor, destination, radius)
	if squad.team == 1 and fortress.side(squad.anchor) > 0.0 and fortress.side(destination) < 0.0:
		var engine := entry_machine(squad, destination)
		if engine != null:
			goal = fortress.face(fortress.segments[engine.target_section], 1, radius + 4.0)
	if works.is_empty():
		return goal
	return works.detour(squad.anchor, goal, radius, danger if squad.team == 1 else null)


func anchor_step(squad: SimSquad, to: Vector2) -> Vector2:
	if squad.def.flyer or squad.tunnel_open:
		return to
	if squad.wall_section >= 0:
		return (
			squad.anchor
			if squad.has_rampart_positions()
			else fortress.walk_step(squad.wall_section, to, squad.def.radius)
		)
	var moved := fortress.ground_step(squad.anchor, to, squad.def.radius)
	return moved if works.is_empty() else works.step(squad.anchor, moved, squad.def.radius)


func unit_goal(unit: SimUnit, destination: Vector2, tunneling: bool = false) -> Vector2:
	if unit.rampart_slot.is_finite():
		return unit.rampart_slot
	if unit.def.flyer or tunneling:
		return destination
	if unit.z > 0.0:
		return fortress.walk_step(
			fortress.section_at(unit.pos.y).index, destination, unit.def.radius
		)
	var goal := fortress.ground_goal(unit.pos, destination, unit.def.radius)
	return goal if works.is_empty() else works.detour(unit.pos, goal, unit.def.radius)


func unit_step(unit: SimUnit, to: Vector2, tunneling: bool = false) -> Vector2:
	if unit.rampart_slot.is_finite():
		return unit.rampart_slot
	if unit.def.flyer or tunneling:
		return to
	if unit.z > 0.0:
		return fortress.walk_step(fortress.section_at(unit.pos.y).index, to, unit.def.radius)
	var moved := fortress.ground_step(unit.pos, to, unit.def.radius)
	return moved if works.is_empty() else works.step(unit.pos, moved, unit.def.radius)


func entry_machine(squad: SimSquad, destination: Vector2) -> SiegeMachine:
	if squad.def.has_tag(&"cavalry"):
		return null
	var best: SiegeMachine
	var best_cost := INF
	var passage := fortress.nearest_passage(squad.anchor, destination, squad.def.radius)
	if passage != null:
		var point := fortress.center(passage)
		best_cost = squad.anchor.distance_to(point) + point.distance_to(destination)
	for machine in machines:
		if (
			machine.state != SiegeMachine.State.ACCESS
			or fortress.segments[machine.target_section].hp == 0
		):
			continue
		var point := fortress.center(fortress.segments[machine.target_section])
		var spacing := catalog.number("access_spacing")
		var cost := squad.anchor.distance_to(point) + point.distance_to(destination) + spacing
		if squad.assault_lane == machine.target_section:
			cost -= spacing * 0.5
		if cost < best_cost:
			best = machine
			best_cost = cost
	return best


func melee_possible(a: SimUnit, b: SimUnit) -> bool:
	return a.z == b.z and not fortress.blocks_line(a.pos, b.pos, a.z)


func active_engine_count() -> int:
	var count := 0
	for engine in machines:
		count += int(engine.active() and engine.profile.mode != &"camp")
	return count


func step(world: SimWorld) -> void:
	if not works.is_empty():
		danger.refresh(world, self)
	SiegeWarfare.update(world, self)
	SiegeHazards.update(world, self)
	SiegeQuarry.update(world, self)
	if incidents != null:
		incidents.update(world)


func finish_assault_tick(world: SimWorld) -> void:
	_capture(world)
	_check_outcome(world)


func _capture(world: SimWorld) -> void:
	var occupied := PackedByteArray()
	occupied.resize(fortress.segments.size())
	for squad in world.squads:
		if squad.wall_section >= 0 and squad.team in [0, 1] and squad.is_alive():
			occupied[squad.wall_section] |= 1 << squad.team
	for section in fortress.segments:
		var status := occupied[section.index]
		if section.hp == 0 or status == 0 or status == 3:
			continue
		var red := status == 2
		if section.captured != red:
			section.captured = red
			message("Section %d %s", [section.index + 1, "captured" if red else "retaken"])


func _check_outcome(world: SimWorld) -> void:
	if world.player_captain_fell:
		_finish(world, 1)
		return
	if world.front != null:
		if world.front.objective_failed(world):
			_finish(world, 1)
			return
		if world.front.objective_won(world):
			_finish(world, 0)
			return
	var attackers := 0
	var defenders := 0
	for unit in world.units:
		if unit.team == 0:
			defenders += int(not unit.def.has_tag(&"civilian"))
		elif unit.is_alive():
			attackers += 1
	if keep.update(world):  # destroyed, or held long enough
		message("The castle is destroyed" if keep.destroyed else "The enemy holds the castle")
		_finish(world, 1)
		return
	var waves_left := world.commander != null and world.commander.has_pending()
	if defenders == 0:
		_finish(world, 1)
	elif attackers > 0 and not waves_left and world.routed_for(1, SimWorld.ROUT_VICTORY_TICKS):
		message("The enemy flees the field")
		_finish(world, 0 if world.front == null or world.front.objective_met(world) else 1)
	elif (
		(world.tick >= assault_end and (world.commander == null or not world.commander.endless))
		or (
			attackers == 0
			and active_engine_count() == 0
			and (world.commander == null or not world.commander.has_pending())
		)
	):
		_finish(world, 0 if world.front == null or world.front.objective_met(world) else 1)


func _finish(world: SimWorld, won: int) -> void:
	winner = won
	phase = Phase.NIGHT if won == 0 and world.supplies == null else Phase.FINISHED
	night_end = world.tick + roundi(catalog.number("night_seconds") * SimWorld.TICK_RATE)
	shots.clear()
	world.projectiles.retain(func(_projectile: SimProjectile) -> bool: return false)
	if won == 0:
		message(
			"Assault repelled" if world.supplies != null else "Assault repelled · night repairs"
		)
	else:
		message("The captain has fallen" if world.player_captain_fell else "The keep has fallen")


func _relocate(world: SimWorld, unit: SimUnit, point: Vector2) -> void:
	unit.pos = point
	unit.prev_pos = point
	unit.target_id = -1
	world.grid.move(unit)
