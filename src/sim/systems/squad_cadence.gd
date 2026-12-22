class_name SquadCadence
extends RefCounted
## When a squad decides and when it only walks on (docs/tasks/SUBTICK_SCHEDULER.md). Every
## tick: the anchor steps, the formation wheels, routs and walks along the wall go on. Every
## SimSchedule.squad_think ticks, or at once when something calls it, the squad decides
## (SquadAI.think); between, it replays what it decided (act). A settled squad also dozes:
## its soldiers are updated on one pass in SimSchedule.doze.

## Ticks without a blow after which the next blow counts as a fresh contact (note_contact).
const CONTACT_LULL: int = SimWorld.TICK_RATE * 3


static func update(world: SimWorld, squad: SimSquad) -> void:
	squad.prev_anchor = squad.anchor
	CrowdSqueeze.update(world, squad)
	if (
		not squad.king_destination.is_finite()
		and not squad.assault_marker.is_finite()
		and squad.march_speed != 1.0
		and (SquadAI.march_reached(world, squad) or SquadAI.any_engaged(squad))
	):
		squad.march_speed = 1.0
	var previous_facing := squad.facing
	if squad.routed:
		squad.mode = SimSquad.Mode.RETREAT
		skip_thinking(world, squad)  # a rallied squad decides afresh
		return
	if (
		not squad.wall_walk_path.is_empty()
		and squad.order in [SimSquad.Order.NONE, SimSquad.Order.ATTACK]
	):
		squad.mode = SimSquad.Mode.HOLD
		WallPlaces.advance_walk(world, squad)
		skip_thinking(world, squad)
		return
	if squad.autonomous_guard and world.siege != null and world.siege.keep.defense != null:
		SquadAI.think(world, squad)
	elif _relieves_keep(world, squad):
		pass
	elif squad.king_destination.is_finite():
		skip_thinking(world, squad)
		squad.mode = SimSquad.Mode.ADVANCE
		SquadAI.move_anchor(world, squad, squad.king_destination, 0.0, 1.0, false)
		if squad.anchor.x >= squad.king_destination.x:
			squad.king_destination = Vector2.INF
			squad.march_speed = 1.0
			squad.finish_order()
	elif _thinks(world, squad):
		SquadAI.think(world, squad)
	else:
		act(world, squad)
	if squad.facing != previous_facing:
		squad.turn_to = squad.facing
	if squad.turn_to != Vector2.ZERO:
		squad.facing = SquadAI.turned(previous_facing, squad.turn_to)
		if squad.facing.is_equal_approx(squad.turn_to):
			squad.facing = squad.turn_to
			squad.turn_to = Vector2.ZERO
	if squad.facing != previous_facing:
		squad.refresh_formation()


## Whether [param squad] decides this tick (SimSchedule.squad_think) or walks on with what it
## decided (act).
static func _thinks(world: SimWorld, squad: SimSquad) -> bool:
	if world.siege_squads != null:
		var decision := world.siege_squads.thinks(world, squad)
		if decision >= 0:
			return decision != 0
	var period := SimSchedule.squad_think
	if (
		squad.think_now
		or squad.thinks_every_tick
		or world.wake_all
		or period <= 1
		or (world.tick + squad.id) % period == 0
	):
		return true
	if squad.target_squad_id == -1:
		return false
	var target := world.get_squad(squad.target_squad_id)
	if target == null or not target.is_alive() or target.routed:
		return true  # the enemy is gone: find another at once
	# Pikes facing horse set against the charge on the tick it comes in range (SquadAI._melee).
	return squad.def.can_brace() and target.def.has_tag(&"cavalry")


## A tick that bypasses the decisions (rout, a walk along the wall, the king's march): the next
## one is made afresh, and tick counters do not count this one twice.
static func _relieves_keep(world: SimWorld, squad: SimSquad) -> bool:
	if world.siege == null or world.siege.keep.relief == null:
		return false
	return world.siege.keep.relief.lead(world, squad)


static func skip_thinking(world: SimWorld, squad: SimSquad) -> void:
	squad.think_now = true
	squad.thought_pass = world.squad_passes


## Squad passes (ticks of the battle proper) since the last decision: counters kept by
## decisions advance by this, so they keep time whatever the cadence.
static func elapsed(world: SimWorld, squad: SimSquad) -> int:
	if world.siege_squads != null and world.siege_squads.has_decision(world, squad):
		return world.siege_squads.elapsed()
	return 1 if squad.thought_pass < 0 else world.squad_passes - squad.thought_pass


## Between decisions: the anchor keeps walking towards the remembered goal.
static func act(world: SimWorld, squad: SimSquad) -> void:
	if not squad.intent_moves:
		return
	var point := squad.intent_point
	if squad.intent_follow != -1:
		var target := world.get_squad(squad.intent_follow)
		if target == null or not target.is_alive():
			squad.think_now = true
			return
		point = SquadAI.contact_point(squad, target) if squad.intent_contact else target.anchor
	var waypoint := (
		SquadAI.travel_waypoint(world, squad, point) if squad.intent_travel else Vector2.INF
	)
	if SquadAI.move_anchor(
		world, squad, point, squad.intent_stop, squad.intent_speed, squad.intent_face, waypoint
	):
		squad.think_now = true  # arrived: the decision that follows (finish the order...)


## The staggered retarget moment of [param squad], or one it slept through since its last
## decision: a squad deciding every few ticks still looks around every
## SquadAI.RETARGET_PERIOD ticks.
static func retarget_due(world: SimWorld, squad: SimSquad) -> bool:
	if world.siege_squads != null and world.siege_squads.has_decision(world, squad):
		return world.siege_squads.retarget_due()
	if SimSchedule.squad_think <= 1:
		return SimSchedule.due(world.tick, squad.retarget_phase, SquadAI.RETARGET_PERIOD)
	return SimSchedule.passed(
		squad.thought_tick, world.tick, squad.retarget_phase, SquadAI.RETARGET_PERIOD
	)


## Updates the soldiers of [param squad] (UnitAI), unless the squad dozes. False when it did:
## nothing of it moved or fought this pass.
static func soldiers(
	world: SimWorld, squad: SimSquad, query: Array[SimUnit], marching: bool
) -> bool:
	var slept := -2
	if world.siege_squads != null:
		slept = world.siege_squads.slept(world, squad, marching)
	if slept == -1 or (slept == -2 and squad.settled and dozes(world, squad, marching)):
		return false
	# Passes slept through: the soldiers' clocks catch up (UnitAI counts the current one).
	var now := world.unit_passes
	if slept == -2:
		slept = now - 1 - squad.updated_pass
	if slept > 0 and squad.updated_pass >= 0:
		for member in squad.members:
			member.cooldown_ticks = maxi(0, member.cooldown_ticks - slept)
			member.engaged_ticks = maxi(0, member.engaged_ticks - slept)
	squad.updated_pass = now
	# Only a squad that could doze checks its soldiers (dozes() asks the rest again).
	var settled := not marching and squad.mode == SimSquad.Mode.HOLD and squad.target_squad_id == -1
	var batch := world.soldier_batch
	if batch != null and not SoldierBatch.fits(world):
		batch = SoldierBatch.retire(world)
	if batch != null and SoldierBatch.takes(world, squad):
		squad.settled = batch.update(world, squad, query, marching, settled)
		return true
	var siege_batch := world.siege_soldiers
	if siege_batch != null and siege_batch.takes(world, squad):
		squad.settled = siege_batch.update(world, squad, query, marching, settled)
		return true
	if not settled:
		for member in squad.members:
			UnitAI.update(world, member, squad, query, marching)
		squad.settled = false
		return true
	for member in squad.members:
		UnitAI.update(world, member, squad, query, marching)
		if settled and (member.pos != member.prev_pos or not UnitAI.at_rest(member)):
			settled = false
	squad.settled = settled
	return true


## A settled squad (everyone idle in place at its last full update) that holds with nobody to
## fight and was not called: its soldiers are updated on one pass in SimSchedule.doze.
static func dozes(world: SimWorld, squad: SimSquad, marching: bool) -> bool:
	return not (
		not squad.settled
		or marching
		or squad.think_now
		or squad.routed
		or squad.mode != SimSquad.Mode.HOLD
		or squad.target_squad_id != -1
		or squad.anchor != squad.prev_anchor
		or SimSchedule.due(world.unit_passes, squad.id, SimSchedule.doze)
	)


## A soldier of squad [param squad_id] has just come to blows: the squad decides afresh and
## all its soldiers are updated on the next pass.
static func note_contact(world: SimWorld, squad_id: int) -> void:
	var squad := world.get_squad(squad_id)
	if squad == null:
		return
	squad.settled = false
	# Only the first blow after a lull: in a running melee the soldiers' own contacts lapse
	# between blows (Combat.ENGAGE_TICKS), which would call the squad every few ticks.
	if squad.contact_until < world.tick:
		squad.think_now = true
	squad.contact_until = world.tick + CONTACT_LULL
