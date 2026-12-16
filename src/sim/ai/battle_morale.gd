class_name BattleMorale
extends RefCounted
## Squad resolve. Every number comes from the "morale" section of data/rules.json.

## Distance at which a withdrawing soldier counts as having left the field (px).
const EXIT_MARGIN: float = 10.0
## Withdrawing wounded fall back this far behind the squad's last rank (px).
const REAR_GAP: float = 52.0
## Ceiling of shock from a fallen leader (the same as heavy artillery's).
const SHOCK_CAP: int = 55
## Performance cutoff only; both scans use the same contributions and ranges.
const LOCAL_SCAN_MIN: int = 32

const WOUNDED_ROUTES := "wounded_routes_v1"

var escaped: Dictionary[int, int] = {}
var wounded_routes: bool


func _init(follow_routes: bool = true) -> void:
	wounded_routes = follow_routes


func update(world: SimWorld) -> void:
	var period := world.db.rules.morale.check_ticks
	# During this pass membership is fixed, but an order can rout or rally. Keep only
	# live references for the pass; query position and status at the point of use.
	var orders := world.squads
	if orders.size() >= LOCAL_SCAN_MIN:
		orders = []
		for source in world.squads:
			if source.def.has_tag(&"order"):
				orders.append(source)
	for squad in world.squads:
		if (world.tick + squad.id) % period != 0:
			continue
		squad.led = Leadership.led(world, squad)
		if squad.def.has_tag(&"undead"):
			continue
		if squad.routed:
			recover(world, squad, period)
		else:
			_assess(world, squad, orders)


func assess(world: SimWorld, squad: SimSquad) -> void:
	_assess(world, squad, world.squads)


func _assess(world: SimWorld, squad: SimSquad, orders: Array[SimSquad]) -> void:
	if squad.morale_immune or squad.routed or squad.def.has_tag(&"undead"):
		return
	var rules := world.db.rules.morale
	var losses := (
		(squad.initial_members - squad.members.size()) * rules.loss_weight / squad.initial_members
	)
	var pressure := 0
	var support := squad.veteran_grade * rules.veteran_support
	if squad.rally_until > world.tick:
		support += rules.rally_support
	var wounds := 0
	var general_on_raid_duty := (
		squad.team == 0
		and squad.def.id == &"captain"
		and world.supplies != null
		and world.supplies.general_raid_duty
		and world.commander != null
		and world.commander.raid
	)
	for unit in squad.members:
		if (
			not general_on_raid_duty
			and squad.king_rally_until <= world.tick
			and unit.hp * 100 <= unit.max_hp * rules.wound_percent
		):
			if not unit.withdrawing and world.talk != null:
				world.talk.note(squad, &"wounded")
			unit.withdrawing = true
		if unit.withdrawing:
			wounds += 1
	# Only integer contributions commute. Query the live index for each assessment:
	# earlier squads may have routed, rallied or moved. Keep the exact inclusive limits.
	var support_sq := rules.support_range * rules.support_range
	var reach := maxf(rules.support_range, rules.drum_range)
	var reach_sq := reach * reach
	for other in _neighbors(world, squad.anchor, reach):
		if other.routed:
			continue
		var offset := other.anchor - squad.anchor
		var distance_sq := offset.length_squared()
		if distance_sq <= support_sq:
			if other.team != squad.team:
				pressure += _pressure(world, squad, other, offset)
			else:
				support += _support(rules, other.def) + EnemyCaptains.support(world, other.def)
		elif distance_sq <= reach_sq and other.team == squad.team:
			if _reach(rules, other.def) > rules.support_range:
				support += rules.drum_support
	var bonus := Leadership.resolve_bonus(world, squad)
	if squad.drill != null:
		bonus += squad.drill.resolve
	if squad.king_rally_until > world.tick:
		bonus += world.db.rules.events.king_resolve
	if squad.formation == FormationDef.Kind.LOOSE:
		bonus -= world.db.rules.troops.loose_resolve_penalty
	var blows := losses + wounds * rules.wound_penalty + mini(rules.pressure_cap, pressure)
	blows += squad.shock
	if squad.drill != null and squad.drill.steady > 0:
		blows -= blows * squad.drill.steady / 100  # a book of the art of war
	var steady := rules.base + squad.def.morale
	if squad.team == 1 and world.siege != null:
		steady = steady * rules.attacker_resolve_percent / 100  # 0.19.0: they hold on longer
	bonus += steady * HolyOrders.aura_from(world, squad, orders) / 100
	squad.resolve = (steady - blows + mini(rules.support_cap, support) + bonus + squad.heart)
	squad.shock = maxi(0, squad.shock - rules.shock_decay)
	squad.heart = maxi(0, squad.heart - world.db.rules.talk.heart_decay)
	if HolyOrders.steadfast(squad):
		return  # the holy orders never break
	if TownDrill.mercenaries_quit(world, squad):
		_route(world, squad)
		squad.broken = true  # paid to fight, not to die: they leave for good
		if world.siege != null and squad.team == 0:
			world.siege.message("Mercenaries have had enough and leave the field")
	elif squad.resolve <= rules.rout_resolve:
		_route(world, squad)


## Small forces cost less to scan directly. The grid is a broad phase only: include
## a pixel of padding for rounded cell boundaries, just like SquadAI.
static func _neighbors(world: SimWorld, center: Vector2, reach: float) -> Array[SimSquad]:
	if world.squads.size() < LOCAL_SCAN_MIN or world.squad_grid.size() != world.squads.size():
		return world.squads
	var nearby: Array[SimSquad] = []
	world.squad_grid.query(center, reach + 1.0, nearby)
	return nearby


## Leaders who fell this tick (DIED events of heroes, captains and bosses, read before the dead
## are removed): their side within tactics.leader_loss_range is shaken, veterans and elites
## less, and the enemy around the spot takes heart. Undead neither grieve nor cheer.
static func leader_losses(world: SimWorld) -> void:
	var rules := world.db.rules.tactics
	var reach_sq := rules.leader_loss_range * rules.leader_loss_range
	for event in world.events:
		if event.type != SimEvent.Type.DIED:
			continue
		var fallen := world.get_unit(event.target_id)
		if fallen == null or not is_leader(fallen.def):
			continue
		var mourned := false
		for squad in world.squads:
			if (
				squad.morale_immune
				or squad.routed
				or squad.def.has_tag(&"undead")
				or squad.id == fallen.squad_id
			):
				continue
			if squad.anchor.distance_squared_to(event.to) > reach_sq:
				continue
			squad.alarm_tick = world.tick
			if squad.team == fallen.team:
				if world.talk != null and not mourned:
					mourned = true
					world.talk.note(squad, &"leader_down")
				var blow := leader_loss(rules, squad)
				if EnemyCaptains.other_captain_near(world, squad, fallen):
					blow = roundi(blow * world.db.rules.captains.chain_share)
				squad.shock = mini(SHOCK_CAP, squad.shock + blow)
			else:
				squad.shock = maxi(0, squad.shock - rules.leader_kill_relief)
		world.report("Morale: team %d lost its %s" % [fallen.team, fallen.def.id])


static func is_leader(def: UnitDef) -> bool:
	return def.has_tag(&"hero") or def.has_tag(&"boss") or def.has_tag(&"captain")


## Shock [param squad] takes when a leader falls nearby: steadier for veterans and elites.
static func leader_loss(rules: TacticsRules, squad: SimSquad) -> int:
	var share := 1.0 - 0.15 * float(squad.veteran_grade)
	if squad.def.has_tag(&"elite"):
		share *= 0.7
	return roundi(rules.leader_loss_shock * maxf(0.25, share))


static func _support(rules: RulesCatalog.Morale, def: UnitDef) -> int:
	if def.has_tag(&"hero"):
		return rules.hero_support
	if def.has_tag(&"banner"):
		return rules.banner_support
	return rules.drum_support if def.has_tag(&"drum") else 0


## How far [param def]'s support carries: drums further than the rest.
static func _reach(rules: RulesCatalog.Morale, def: UnitDef) -> float:
	if def.has_tag(&"drum") and not def.has_tag(&"hero") and not def.has_tag(&"banner"):
		return maxf(rules.support_range, rules.drum_range)
	return rules.support_range


static func _pressure(world: SimWorld, squad: SimSquad, other: SimSquad, offset: Vector2) -> int:
	var rules := world.db.rules.morale
	var flank := offset.length_squared() < rules.flank_range * rules.flank_range
	flank = flank and squad.facing.dot(offset.normalized()) < 0.25
	var fear := 0
	var undead := other.def.has_tag(&"undead")
	var unafraid := squad.drill != null and squad.drill.fearless
	if undead and (unafraid or not HolyOrders.fears_undead(squad)):
		return rules.flank_pressure if flank else 0
	if other.def.has_tag(&"fear"):
		fear = FactionDoctrine.fear_pressure(world, other)
	elif undead:
		fear = rules.undead_fear_pressure  # the dead walking dismay the living
	if undead and squad.drill != null and squad.drill.undead_ward > 0:
		fear -= fear * squad.drill.undead_ward / 100  # the cathedral's blessing
	return (rules.flank_pressure if flank else 0) + fear


static func _route(world: SimWorld, squad: SimSquad) -> void:
	squad.routed = true
	squad.routed_at = world.tick
	squad.broken = squad.resolve <= world.db.rules.troops.broken_resolve
	squad.rally_calm = 0
	squad.post_section = squad.wall_section
	squad.post_point = squad.anchor
	# Fugitives turn their backs on the enemy and run, instead of backing away facing it.
	squad.facing = -front(world, squad)
	squad.turn_to = Vector2.ZERO
	squad.refresh_formation()
	squad.finish_order()
	squad.order_queue.clear()
	if world.siege != null:
		world.siege.tasks.erase(squad.id)
		if squad.wall_section >= 0:
			world.siege.dismount(world, squad, squad.team)
	world.report(
		"Morale: team %d %s breaks (resolve %d)" % [squad.team, squad.def.id, squad.resolve]
	)
	EnemyCaptains.war_cry(world, squad)
	squad.alarm_tick = world.tick
	if world.talk != null:
		world.talk.note(squad, &"panic")
		TalkAwareness.strange(world.talk, world, squad)


## A routed squad out of danger gathers calm; with enough of it the squad rallies
## (the "troops" section of rules.json). [param elapsed] ticks passed since the last call.
static func recover(world: SimWorld, squad: SimSquad, elapsed: int) -> void:
	var troops := world.db.rules.troops
	if not may_rally(world, squad) or _side_lost_in_flight(world, squad.team):
		return
	var centre := gathering_point(squad)
	if _danger_near(world, squad, centre, troops.rally_distance):
		squad.rally_calm = 0
		return
	var supported := _rally_support_near(world, squad, centre)
	var pace := elapsed * (troops.rally_support_pace if supported else 1)
	if squad.team == 1 and world.siege != null:
		pace = pace * troops.attacker_rally_percent / 100
	squad.rally_calm += pace
	if squad.rally_calm >= troops.rally_ticks:
		rally(world, squad)


## Whether [param squad] is routed and may still rally (its side rallies, rallies left, and it
## did not break for good).
static func may_rally(world: SimWorld, squad: SimSquad) -> bool:
	var troops := world.db.rules.troops
	var side_rallies := squad.team == 0 or world.siege == null or troops.rally_attackers != 0
	var limit := troops.rally_limit + _drill_yard(world, squad) + CampWorks.rallies(world, squad)
	if (
		squad.team == 1
		and world.siege != null
		and squad.routed
		and squad.is_alive()
		and (not side_rallies or squad.rallies >= limit)
	):
		# A shield captain near: attackers rally where they would not, or once more.
		var base := limit if side_rallies else 0
		if EnemyCaptains.bulwark_near(world, squad, gathering_point(squad), base):
			side_rallies = true
			limit = base + world.db.rules.captains.bulwark_rallies
	return (
		squad.routed
		and squad.is_alive()
		and side_rallies
		and squad.rallies < limit
		and not squad.broken
		and not squad.def.has_tag(&"undead")
	)


## Extra rallies the barracks' drill yard gives the garrison (0 for the attackers).
static func _drill_yard(world: SimWorld, squad: SimSquad) -> int:
	if squad.team != 0 or not Misfortune.has_building(world, "barracks"):
		return 0
	return world.db.rules.buildings.barracks_rallies


## Whether every fighting squad of [param team] flees and that rout ends the battle once it
## lasts SimWorld.ROUT_VICTORY_TICKS (any side in the field, the attackers of a fortress).
## Calm does not gather then: rally_seconds is shorter than that wait, so a fleeing army
## used to turn round just before its defeat and the battle never ended. A hero's Rally
## still calls fugitives back.
static func _side_lost_in_flight(world: SimWorld, team: int) -> bool:
	return world.routed_for(team, 0) and (world.siege == null or team == 1)


## Where the soldiers of a squad are (their average position): a routed squad's anchor stays
## where it broke while the men run.
## Which way [param squad] faces the enemy: attackers face the wall they come at (the western
## column faces east), defenders the front they hold (on a two-front field the western half
## of the fortress faces west).
static func front(world: SimWorld, squad: SimSquad) -> Vector2:
	if squad.team == 1:
		var west := world.siege != null and world.siege.fortress.west_section(squad.assault_lane)
		return Vector2.RIGHT if west else Vector2.LEFT
	if _two_fronts(world):
		var wall := world.siege.fortress
		var held := squad.post_section if squad.post_section >= 0 else squad.wall_section
		var ground := held < 0 or FieldRamparts.is_field(held)
		if wall.west_section(held) or (ground and squad.anchor.x < world.siege.keep.point.x):
			return Vector2.LEFT
	return Vector2.RIGHT


static func _two_fronts(world: SimWorld) -> bool:
	return world.siege != null and world.siege.fortress.west_field and world.siege.keep != null


static func gathering_point(squad: SimSquad) -> Vector2:
	if squad.members.is_empty():
		return squad.anchor
	var total := Vector2.ZERO
	for unit in squad.members:
		total += unit.pos
	return total / float(squad.members.size())


## The routed [param squad] forms up where its soldiers are, steadied for a while, and heads
## back: up to the wall section it held, or to the spot where it broke.
static func rally(world: SimWorld, squad: SimSquad) -> void:
	var troops := world.db.rules.troops
	squad.routed = false
	squad.rallies += 1
	squad.rally_calm = 0
	squad.shock = 0
	squad.rally_until = maxi(squad.rally_until, world.tick + troops.rally_grace_ticks)
	squad.anchor = world.clamp_to_field(gathering_point(squad))
	squad.prev_anchor = squad.anchor
	squad.facing = front(world, squad)
	squad.turn_to = Vector2.ZERO
	# Defenders hold where they gather; attackers take up the assault again.
	squad.has_hold_point = squad.team == 0
	squad.mode = SimSquad.Mode.HOLD if squad.team == 0 else SimSquad.Mode.ADVANCE
	squad.refresh_formation()
	for unit in squad.members:
		if unit.state == SimUnit.State.ROUTING:
			unit.state = SimUnit.State.IDLE
	if world.talk != null:
		world.talk.note(squad, &"rally")
	if world.siege != null and squad.team == 0:
		_return_to_post(world, squad)
		world.siege.message("A routed squad rallies")
	elif world.siege != null:
		world.siege.message("Enemy troops rally and turn back")
	world.report("Morale: team %d %s rallies" % [squad.team, squad.def.id])


static func _return_to_post(world: SimWorld, squad: SimSquad) -> void:
	var wall := world.siege.fortress
	var section := squad.post_section
	var module := wall.segment(section)
	if module != null and module.hp > 0:
		if not squad.def.has_tag(&"cavalry"):
			world.siege.tasks[squad.id] = SiegeTask.new(SiegeCommand.Action.MOUNT, section)
			return
	if squad.post_point.distance_to(squad.anchor) > squad.def.radius:
		squad.issue(SquadOrder.new(SimSquad.Order.MOVE, squad.post_point, squad.facing), false)


## An unbroken enemy squad within [param reach] of [param point].
static func danger_near(world: SimWorld, squad: SimSquad, point: Vector2, reach: float) -> bool:
	return _danger_near(world, squad, point, reach)


static func _danger_near(world: SimWorld, squad: SimSquad, point: Vector2, reach: float) -> bool:
	for other in world.squads:
		if other.team == squad.team or other.routed or not other.is_alive():
			continue
		if other.anchor.distance_squared_to(point) <= reach * reach:
			return true
	return false


## A friendly hero, banner or drum within morale support range of [param point] (a drum's
## own, longer reach).
static func _rally_support_near(world: SimWorld, squad: SimSquad, point: Vector2) -> bool:
	var rules := world.db.rules.morale
	for other in world.squads:
		if other.team != squad.team or other.routed or other == squad:
			continue
		if _support(rules, other.def) <= 0:
			continue
		var reach := _reach(rules, other.def)
		if other.anchor.distance_squared_to(point) <= reach * reach:
			return true
	return false


## The infirmary's dressing station: a wounded defender falling back is bandaged once a
## second and rejoins the line once patched up to buildings.infirmary_return_percent.
static func _dressing_station(world: SimWorld, unit: SimUnit) -> void:
	if unit.team != 0 or (world.tick + unit.id) % SimWorld.TICK_RATE != 0:
		return
	if not Misfortune.has_building(world, "infirmary"):
		return
	var rules := world.db.rules.buildings
	unit.hp = mini(unit.max_hp, unit.hp + rules.infirmary_heal)
	if unit.hp * 100 >= unit.max_hp * rules.infirmary_return_percent:
		unit.withdrawing = false


func move_fugitive(world: SimWorld, unit: SimUnit, squad: SimSquad) -> void:
	unit.target_id = -1
	if squad.routed:
		unit.state = SimUnit.State.ROUTING
		var west := world.siege != null and world.siege.fortress.west_section(squad.assault_lane)
		var edge := world.bounds.position.x if unit.team == 0 or west else world.bounds.end.x
		var exit := Vector2(edge, unit.pos.y)
		var safe := absf(unit.pos.x - edge) <= EXIT_MARGIN
		if unit.team == 0 and _two_fronts(world):
			# Both field edges are enemy ground: broken defenders take shelter in the keep
			# instead of running out of the western gate into the second column.
			exit = world.siege.keep.point
			safe = unit.pos.distance_to(exit) <= world.siege.keep.radius
		if safe:
			unit.state = SimUnit.State.FLED
			escaped[squad.id] = escaped.get(squad.id, 0) + 1
		else:
			Movement.move_towards(world, unit, exit, 0.0, 1.2)
	else:
		unit.state = SimUnit.State.WITHDRAWING
		_dressing_station(world, unit)
		# A lone General has no back rank. His imaginary rear can land inside a tower
		# even when the player's destination is clear. Keep wound, healing and pace.
		if (
			wounded_routes
			and squad.team == int(world.attacker_controlled)
			and squad.def.id == &"captain"
			and squad.initial_members == 1
		):
			Movement.move_towards(world, unit, squad.anchor, 0.0, 0.9)
			return
		var rear := squad.anchor - squad.facing * (squad.back_extent() + REAR_GAP)
		Movement.move_towards(world, unit, world.clamp_to_field(rear), 8.0, 0.9)


static func track_routs(world: SimWorld, routed_since: Dictionary[int, int]) -> void:
	for team: int in [0, 1]:
		var fighting := false
		var all_routed := true
		for squad in world.squads:
			if squad.team != team or squad.def.has_tag(&"civilian") or not squad.is_alive():
				continue
			fighting = true
			if not squad.routed:
				all_routed = false
				break
		if fighting and all_routed:
			if not routed_since.has(team):
				routed_since[team] = world.tick
		else:
			routed_since.erase(team)
