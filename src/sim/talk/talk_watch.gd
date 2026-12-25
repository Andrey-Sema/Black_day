class_name TalkWatch
extends RefCounted
## What battle chatter notices (0.15.0): the tick's events (deaths, charges, impacts) and a slow
## sweep of each squad's surroundings through the spatial grid. Static helpers of BattleTalk.


static func read_events(talk: BattleTalk, world: SimWorld) -> void:
	talk.killers.clear()
	for event in world.events:
		if event.type == SimEvent.Type.HIT and event.source_id >= 0:
			talk.killers[event.target_id] = event.source_id
	for event in world.events:
		match event.type:
			SimEvent.Type.DIED:
				death(talk, world, event)
			SimEvent.Type.CHARGE:
				charge(talk, world, event)
			SimEvent.Type.IMPACT:
				impact(talk, world, event)


static func death(talk: BattleTalk, world: SimWorld, event: SimEvent) -> void:
	var victim := world.get_unit(event.target_id)
	if victim == null:
		return
	var victim_squad := world.get_squad(victim.squad_id)
	if victim_squad != null:
		if victim_squad.members.all(func(unit: SimUnit) -> bool: return not unit.is_alive()):
			nearest_ally_notes(talk, world, victim_squad, &"ally_down")
			if victim_squad.immortal:
				talk.stats["immortal_fell"] = true
		elif victim_squad.members.size() * 2 <= victim_squad.initial_members:
			if victim_squad.talk_flags & BattleTalk.SAID_LOSSES == 0:
				victim_squad.talk_flags |= BattleTalk.SAID_LOSSES
				talk.note(victim_squad, &"losses")
		elif victim_squad.mode == SimSquad.Mode.ENGAGE:
			# An attack that bleeds: two men lost within five seconds while closing in.
			if world.tick - victim_squad.losses_since > SimWorld.TICK_RATE * 5:
				victim_squad.losses_since = world.tick
				victim_squad.losses_recent = 0
			victim_squad.losses_recent += 1
			if victim_squad.losses_recent == 2:
				talk.note(victim_squad, &"failure")
	var killer_id: int = talk.killers.get(event.target_id, -1)
	var killer := world.get_unit(killer_id)
	if killer == null:
		return
	var squad := world.get_squad(killer.squad_id)
	if squad == null:
		return
	if BattleMorale.is_leader(victim.def) or victim.def.has_tag(&"fear"):
		talk.note(squad, &"big_kill")
		return
	if world.tick - squad.kills_since > SimWorld.TICK_RATE * 5:
		squad.kills_since = world.tick
		squad.kills_recent = 0
	squad.kills_recent += 1
	if squad.kills_recent == 2:
		talk.note(squad, &"success")


static func charge(talk: BattleTalk, world: SimWorld, event: SimEvent) -> void:
	var rider := world.get_unit(event.source_id)
	var target := world.get_unit(event.target_id)
	if rider == null or target == null:
		return
	var target_squad := world.get_squad(target.squad_id)
	# A charge into the flank or the back is the manoeuvre worth boasting about.
	if target_squad != null and target_squad.facing.dot(rider.pos - target.pos) < 0.0:
		talk.note(world.get_squad(rider.squad_id), &"maneuver")


static func impact(talk: BattleTalk, world: SimWorld, event: SimEvent) -> void:
	talk.query.clear()
	world.grid.query_radius(event.to, 90.0, talk.query)
	for unit in talk.query:
		if unit.pos.distance_to(event.to) <= 90.0:
			talk.note(world.get_squad(unit.squad_id), &"bombard")
			return


static func nearest_ally_notes(
	talk: BattleTalk, world: SimWorld, fallen: SimSquad, situation: StringName
) -> void:
	var best: SimSquad = null
	var best_distance := talk.rules.effect_range * talk.rules.effect_range * 4.0
	for squad in world.squads:
		if squad.team != fallen.team or squad == fallen or squad.routed or not squad.is_alive():
			continue
		var distance := squad.anchor.distance_squared_to(fallen.anchor)
		if distance < best_distance:
			best = squad
			best_distance = distance
	var side := BattleTalk.side_of(best, fallen.anchor) if best != null else 0
	talk.note(best, situation, side)


## The slow look around: each tick the squads whose turn it is.
static func sweep(talk: BattleTalk, world: SimWorld) -> void:
	var period := maxi(1, talk.rules.sweep_ticks)
	for squad in world.squads:
		if (world.tick + squad.id) % period != 0 or squad.routed or not squad.is_alive():
			continue
		look_around(talk, world, squad)


static func look_around(talk: BattleTalk, world: SimWorld, squad: SimSquad) -> void:
	var sight := squad.def.sight_range
	var enemy_seen := false
	var dread := false
	for other in world.squads:
		if other.team == squad.team or not other.is_alive() or other.routed:
			continue
		if other.anchor.distance_to(squad.anchor) > sight:
			continue
		enemy_seen = true
		var def := other.def
		dread = dread or def.has_tag(&"fear") or def.has_tag(&"boss") or def.has_tag(&"captain")
	if enemy_seen:
		squad.idle_since = world.tick
		if squad.talk_flags & BattleTalk.SEEN_ENEMY == 0:
			squad.talk_flags |= BattleTalk.SEEN_ENEMY
			if talk.dice.randi_range(0, 99) < 45:
				talk.note(squad, &"approach")
		if dread and squad.talk_flags & BattleTalk.SEEN_DREAD == 0:
			squad.talk_flags |= BattleTalk.SEEN_DREAD
			talk.note(squad, &"dread")
		count_heads(talk, world, squad)
	elif world.tick < SimWorld.TICK_RATE * 40 and squad.talk_flags & BattleTalk.SAID_WAITING == 0:
		squad.talk_flags |= BattleTalk.SAID_WAITING
		if talk.dice.randi_range(0, 99) < 25:
			talk.note(squad, &"waiting")
	if world.siege != null and squad.team == 0 and squad.talk_flags & BattleTalk.SEEN_ENGINE == 0:
		for engine in world.siege.machines:
			if engine.active() and engine.pos.distance_to(squad.anchor) <= BattleTalk.ENGINE_RANGE:
				squad.talk_flags |= BattleTalk.SEEN_ENGINE
				talk.note(squad, &"engines")
				break
	if squad.target_squad_id >= 0 or squad.order != SimSquad.Order.NONE:
		squad.idle_since = world.tick
	elif (
		world.tick - squad.idle_since >= talk.rules.idle_ticks
		and squad.talk_flags & BattleTalk.SAID_IDLE == 0
	):
		squad.talk_flags |= BattleTalk.SAID_IDLE
		talk.note(squad, &"idle")
		if world.tick - squad.idle_since >= talk.rules.idle_ticks * 2:
			TalkAwareness.strange(talk, world, squad)
	if squad.initial_members > 1 and squad.members.size() == 1:
		if squad.survivor_since == 0:
			squad.survivor_since = world.tick
		elif world.tick - squad.survivor_since >= BattleTalk.SURVIVOR_TICKS:
			if squad.talk_flags & BattleTalk.SAID_SURVIVOR == 0:
				squad.talk_flags |= BattleTalk.SAID_SURVIVOR
				TalkAwareness.strange(talk, world, squad)


## Counts friends and foes around [param squad] (the spatial grid, not the whole army).
static func count_heads(talk: BattleTalk, world: SimWorld, squad: SimSquad) -> void:
	talk.query.clear()
	world.grid.query_radius(squad.anchor, BattleTalk.COUNT_RANGE, talk.query)
	var ours := 0
	var theirs := 0
	var sides := 0
	for unit in talk.query:
		if not unit.is_alive() or unit.pos.distance_to(squad.anchor) > BattleTalk.COUNT_RANGE:
			continue
		if unit.team == squad.team:
			ours += 1
			continue
		theirs += 1
		var offset := unit.pos - squad.anchor
		if offset.length() <= BattleTalk.SURROUND_RANGE:
			sides |= (
				1 << (posmod(roundi(SteadyAngle.atan2_steady(offset.y, offset.x) / (PI * 0.5)), 4))
			)
	if theirs >= 6 and ours * 2 <= theirs and squad.talk_flags & BattleTalk.SAID_OUTNUMBERED == 0:
		squad.talk_flags |= BattleTalk.SAID_OUTNUMBERED
		talk.note(squad, &"outnumbered")
	elif ours >= 6 and theirs * 2 <= ours and theirs > 0:
		if squad.talk_flags & BattleTalk.SAID_OUTNUMBER == 0:
			squad.talk_flags |= BattleTalk.SAID_OUTNUMBER
			talk.note(squad, &"outnumber")
	var quarters := 0
	for i in 4:
		quarters += (sides >> i) & 1
	if quarters >= 3 and squad.talk_flags & BattleTalk.SAID_SURROUNDED == 0:
		squad.talk_flags |= BattleTalk.SAID_SURROUNDED
		talk.note(squad, &"surrounded")

# --- speaking -----------------------------------------------------------------------------
