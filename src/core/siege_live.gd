extends RefCounted
## Experimental owner of a campaign battle. Only the scene may opt in,
## before the first tick. SimWorld is exclusively a view after admission.
const Publication = preload("res://src/sim/siege/siege_publication.gd")
const Mirror = preload("res://src/core/siege_projection.gd")
const Orders = preload("res://src/core/siege_live_orders.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")

## Messages of the owner without a place of their own.
const LOSSES: Dictionary[int, String] = {
	SiegeDisplayEvent.FIELD_TOWER_FELL: "A field tower fell",
	SiegeDisplayEvent.TURRET_FELL: "A castle turret fell",
	SiegeDisplayEvent.STORE_FIRE: "Powder store is burning",
	SiegeDisplayEvent.STORE_SPARK: "A stray spark: the powder store is burning",
	SiegeDisplayEvent.STORE_EXPLODED: "Powder store exploded",
}
const SABOTAGE: Dictionary[int, String] = {
	SiegeDisplayEvent.TOWER_BLASTED: "Saboteurs! A tower was blown up (%d damage)",
	SiegeDisplayEvent.TOWER_SILENCED: "Saboteurs! A tower is out of action for %d s",
	SiegeDisplayEvent.CASTLE_BLASTED: "Saboteurs! A blast at the castle (%d damage)",
}
var transaction := Day.new()
var owner: SiegeSession
var stopped: String = ""
var winner := SimWorld.NO_WINNER
var applied := 0
var frames := 0
var dropped := 0  ## ticks whose orders the owner had to take back
var last_drop := ""  ## why, for the log
var display: SiegeDisplay
## Shared, read-only actor records of the last successfully projected frame.
var published_actors := PackedFloat64Array()
var _view := Mirror.new()
var _feed := Publication.new()
var _packet := PackedInt64Array()
var _identity := 0


func open(w: SimWorld, state: CampaignState, generation: int, defense := false) -> bool:
	SiegeRefusal.clear()
	if (
		owner != null
		or state == null
		or defense == state.story_assault
		or state.phase not in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]
		or (not defense and state.phase != CampaignState.Phase.ASSAULT)
	):
		return SiegeRefusal.no("the campaign is in another phase")
	if (
		w == null
		or w.cpp_generation != 0
		or w.cpp_failed
		or w.tick != 0
		or not w._pending.is_empty()
		or (w.assault_player == null) != defense
		or w.siege == null
		or not _view.prepare(w)
	):
		return SiegeRefusal.no("the world is not a fresh siege")
	if defense:
		if not _defense_day(w, state, generation):
			return false
	elif not transaction.begin(state, w.db, generation, w):
		return false
	if not _feed.connect_owner(transaction.session, w):
		return SiegeRefusal.no("the display feed")
	owner = transaction.session
	_identity = w.get_instance_id()
	w.cpp_generation = generation
	w.cpp_owner = owner
	_drop_mirror(w)
	return true


## The native target mirror served the old GDScript battle. Under the C++ owner nobody asks it,
## yet every step queued every soldier for it and wrote the lot out now and then (a hitch of
## 25 ms in a battle of 4900).
static func _drop_mirror(w: SimWorld) -> void:
	w.siege_soldiers = null
	w.grid.target_mirror = null
	for unit in w.units:
		unit.target_mirror = null


## Admit any authored story day whose rules the owner supports: the core and
## Defense.configuration decide by mechanics, not by scene name. Rebuild t0
## from the campaign instead of trusting an arbitrary scene with the same seed.
func _defense_day(w: SimWorld, state: CampaignState, generation: int) -> bool:
	if SiegeRefusal.hit(
		w.units.is_empty(), "nobody on the field: %s" % ", ".join(w.drain_diagnostics())
	):
		return false
	if (
		SiegeRefusal.hit(
			w.commander == null or w.supplies == null or w.siege.incidents == null, "not a defense"
		)
		or SiegeRefusal.hit(
			not w.db.story.nodes.has(state.story_id), "no such scene: '%s'" % state.story_id
		)
		or SiegeRefusal.hit(
			state.seed_value != DataConvert.to_int(w.db.story.nodes[state.story_id]["seed"]),
			"campaign seed %d is not that of %s" % [state.seed_value, state.story_id]
		)
		or SiegeRefusal.hit(
			w.rng_seed != CampaignBattle.scenario(state, w.db).rng_seed, "another battle's seed"
		)
		or SiegeRefusal.hit(not w.supplies.typed_town_matches(state), "town: the authored format")
		or (
			SiegeSession.Defense.Town.first(w)
			and (
				not SiegeSession.Defense.Town.fits(w)
				or SiegeRefusal.hit(not w.supplies.armor_matches(state), "forge: armor")
				or SiegeRefusal.hit(
					w.supplies.smithy_working != CampaignSmithy.staffed(state), "forge: smithy crew"
				)
			)
		)
		or not transaction.begin(state, w.db, generation, null, w)
	):
		return false
	var info := transaction.session.frame()
	if (
		not info.has("first_wave")
		or info.get("defense_revision") != 1
		or info.get("defense_display") != 1
	):
		return SiegeRefusal.no("admission: the owner did not publish a valid defense frame")
	var checked := preload("res://src/core/siege_checked_state.gd").new()
	return (
		info.snapshot == checked.capture(w, generation)
		or SiegeRefusal.no("the owner's first tick differs from the world")
	)


## The actual scene attaches only after admission (or a successfully verified replay).
## The owner and projection never attach a second reader or run another simulation.
func enable_display(w: SimWorld) -> bool:
	if (
		display != null
		or owner == null
		or w.get_instance_id() != _identity
		or w.cpp_generation != owner._generation
		or w.tick != applied
		or not stopped.is_empty()
	):
		return false
	var sink := SiegeDisplay.new()
	if not sink.begin(owner._generation, _feed.acknowledged(), applied):
		return _halt(w, "display generation refused")
	display = sink
	return true


## On the main thread, after the runner is joined. A non-drawing join (save, close)
## leaves the queue alone; the next drawn frame gets it, or the old scene discards it.
func take_display(w: SimWorld) -> Array[SimEvent]:
	var messages: Array[SimEvent] = []
	if display == null or not stopped.is_empty() or w.get_instance_id() != _identity:
		return messages
	var update := display.take()
	var frame := update.frame
	if frame == null:
		return messages
	if frame.generation != w.cpp_generation or frame.tick != w.cpp_ticks:
		_halt(w, "display frame does not match the applied world")
		return messages
	for item in update.events:
		if item.generation != w.cpp_generation:
			continue
		if item.kind == SiegeDisplayEvent.Kind.COMBAT:
			messages.append(item.event)
		else:
			_notice(w, item.notice, item.section)
	return messages


static func _notice(w: SimWorld, kind: int, object_id: int) -> void:
	if kind == SiegeDisplayEvent.BREACH:
		w.siege.message("Breach: %s", [WallNames.of(w.siege.fortress, object_id)])
	elif kind == SiegeDisplayEvent.TUNNEL and object_id >= 0:
		w.siege.message(
			"Tunnel detected: %s", [WallNames.of(w.siege.fortress, object_id)], object_id
		)
	elif kind == SiegeDisplayEvent.RAISED and object_id > 0:
		w.siege.message("The dead are rising")
	elif kind == SiegeDisplayEvent.GATE_OCCUPIED and object_id >= 0:
		w.siege.message("Gate passage occupied")
	elif (
		kind == SiegeDisplayEvent.TAR_IGNITED
		and object_id >= 0
		and w.commander != null
		and w.commander.escalation == 0
		and w.front == null
		and SiegeSession.Defense.Town.first(w)
	):
		w.siege.message("Tar burning: %s", [WallNames.of(w.siege.fortress, object_id)], object_id)
	elif kind == SiegeDisplayEvent.DEFENDER_RALLIED and object_id > 0:
		w.siege.message("A routed squad rallies")
	elif kind == SiegeDisplayEvent.CASTLE_VASSAL:
		w.siege.message("Vassal's Loyalty: two cavalry squads ride for the north gate")
	elif kind == SiegeDisplayEvent.CASTLE_GOLD and object_id > 0:
		w.siege.message("Corrupt official exposed: +%d gold", [object_id])
	elif kind == SiegeDisplayEvent.CASTLE_CAVALRY:
		w.siege.message("Vassal's cavalry assembled at the well")
	elif kind == SiegeDisplayEvent.CASTLE_GUARD:
		w.siege.message("Ferdinand's Guard: reinforcements are rushing to the breach!")
	elif kind == SiegeDisplayEvent.RAID_HIRE_REFUSED:
		var reason := Orders.raid_refusal(object_id)
		w.siege.message(reason)
		w.report("Raid hire not executed: " + reason)
	elif kind == SiegeDisplayEvent.NO_WALL_ROOM:
		w.siege.message("No free wall positions for this squad.")
	elif kind == SiegeDisplayEvent.FIELD_WALL_FELL:
		w.siege.message("A field wall was torn down")
	elif object_id >= 0 and kind == SiegeDisplayEvent.TOWER_FELL:
		w.siege.message("A tower fell: %s", [WallNames.of(w.siege.fortress, object_id)])
	elif object_id >= 0 and kind in SABOTAGE:
		var amount := object_id
		if kind == SiegeDisplayEvent.TOWER_SILENCED:
			amount = ceili(float(object_id) / SimWorld.TICK_RATE)
		w.siege.message(SABOTAGE[kind], [amount])
	elif LOSSES.has(kind):
		w.siege.message(LOSSES[kind])
	elif kind == SiegeDisplayEvent.FIELD_RAMS:
		w.siege.message("Enemy rams roll against your field walls (%d)", [object_id])
	elif kind == SiegeDisplayEvent.SHIELD_BREAK:
		w.siege.message(
			"Pry the Shield! Enemy siege engines and sappers advance: %s",
			[WallNames.of(w.siege.fortress, object_id)]
		)
	elif kind == SiegeDisplayEvent.SIDE_ASSAULT:
		w.siege.message(
			"The enemy comes from another side: %s",
			[WallNames.of(w.siege.fortress, object_id)],
			object_id
		)
	elif kind == SiegeDisplayEvent.SIDE_TURN:
		w.siege.message(
			"A column goes round the castle: %s",
			[WallNames.of(w.siege.fortress, object_id)],
			object_id
		)
	elif kind == SiegeDisplayEvent.QUARRY_FIRES:
		w.siege.message("Quarry workers put out %d fires", [object_id])
	elif kind == SiegeDisplayEvent.MERCENARIES_LEFT:
		w.siege.message("Mercenaries have had enough and leave the field")
	else:
		_written(w, kind, object_id)


## The words of a battle written out by the author (ScriptedBattle).
static func _written(w: SimWorld, kind: int, value: int) -> void:
	if kind == SiegeDisplayEvent.EVACUATE:
		w.siege.message("Bruno: the castle is lost. Lead everyone to the fork in the west!")
	elif kind == SiegeDisplayEvent.SQUAD_AWAY:
		w.siege.message("A squad got away safely")
	elif kind == SiegeDisplayEvent.GENERAL_ARRIVES:
		w.siege.message("The Union's general has arrived with his army")
	elif kind == SiegeDisplayEvent.KEEP_LOST:
		w.siege.message("The keep has fallen! Whoever is on the road has %d seconds", [value])


func queue(w: SimWorld, cmd: SimCommand) -> bool:
	if not stopped.is_empty() or winner != SimWorld.NO_WINNER or _identity != w.get_instance_id():
		Orders.refusal = "the battle is over or stopped"
		return false
	return Orders.queue(w, owner, cmd, _packet)


## Why queue() last said no (for the reports).
static func refusal() -> String:
	return Orders.refusal


func _halt(w: SimWorld, reason: String) -> bool:
	w.cpp_failed = true
	stopped = "Native siege stopped at tick %d: %s" % [owner._tick, reason]
	w.report(stopped)
	return false


## The orders of this tick broke it: the owner takes the tick back and plays it without them.
## They cost the player one pause of orders instead of the battle. The same orders in a replay
## or a saved battle fail and are dropped in the same way.
func _go_on_without_orders(w: SimWorld) -> bool:
	if _packet.is_empty():
		return false
	var reason := SiegeRefusal.native()
	if not owner.undo() or not owner.step():
		return false
	dropped += 1
	last_drop = "tick %d: %s" % [owner._tick, reason]
	w.report("orders dropped: %s" % reason)
	return true


## No world snapshot in this path. Commit presentation only at end of a worker job.
func advance(w: SimWorld) -> bool:
	if not stopped.is_empty() or winner != SimWorld.NO_WINNER:
		return false
	if w.get_instance_id() != _identity or owner._generation != w.cpp_generation:
		return _halt(w, "world generation mismatch")
	if not owner.step(_packet) and not _go_on_without_orders(w):
		return _halt(w, "command batch or simulation refused: %s" % SiegeRefusal.native())
	if not _packet.is_empty():
		_packet.clear()
		w._pending.clear()
	winner = owner._native.call(&"published_winner", owner._generation)
	if winner not in [SimWorld.NO_WINNER, 0, 1]:
		return _halt(w, "invalid owner state")
	return true


func present(
	w: SimWorld, events: Array[SimEvent], silent: bool = false, observe: Callable = Callable()
) -> bool:
	if not stopped.is_empty():
		return false
	var p := _feed.state()
	var batch := _feed.pending()
	if (
		w.cpp_generation != owner._generation
		or p.is_empty()
		or batch.is_empty()
		or p.through != batch.through
		or p.winner != winner
		or w.get_instance_id() != _identity
	):
		return _halt(w, "invalid state or event cursor")
	if not _view.project(w, owner._types, p, owner._quotes):
		return _halt(w, "presentation refused")
	w.events.clear()
	if silent and observe.is_valid():
		observe.call(w, batch.events)
	if not silent:
		var messages: Array[SimEvent] = batch.events
		for item: Array in batch.order:
			if item[2] == &"notice":
				if display == null:
					_notice(w, item[3] as int, item[4] as int)
			elif item[1] == w.tick:
				w.events.append(messages[item[3]])
		if display == null:
			events.append_array(messages)
		elif (
			display.publish_stream(p, batch) != SiegeDisplay.Result.ACCEPTED
			or display.cursor() != batch.through
		):
			return _halt(w, "display refused the event batch")
	if not _feed.acknowledge(owner._generation, batch.through as int):
		return _halt(w, "acknowledgement refused")
	w.cpp_ticks = owner._tick
	applied = owner._tick
	published_actors = p.actors as PackedFloat64Array
	frames += 1
	return true


## On a private tick-zero candidate only. Rebuild from the original inputs,
## not a projected frame. Publish at command boundaries (for validation)
## and regularly to drain the bounded event queue. Do not replay old effects.
func restore(
	w: SimWorld,
	target_tick: int,
	orders: Array[SimCommand],
	checksum: String,
	observe: Callable = Callable()
) -> bool:
	if (
		owner == null
		or w.tick != 0
		or applied != 0
		or target_tick < 0
		or target_tick > w.siege.assault_end
	):
		return false
	var next := 0
	while true:
		while next < orders.size() and orders[next].queued_at <= w.tick:
			var order := orders[next]
			if order.queued_at != w.tick or order.queued_order != next:
				return false
			if not queue(w, order):
				# Historical incorrectly repriced raid requests cannot become a
				# newly authorized full-price purchase during exact replay.
				return (
					SiegeRefusal.no(
						"saved raid hire cannot replay at its recorded quote: " + Orders.refusal
					)
					if order is RaidHireCommand
					else false
				)
			next += 1
		if w.tick == target_tick:
			break
		var end := mini(w.tick + 32, target_tick)
		if next < orders.size():
			end = mini(end, orders[next].queued_at)
		for i in end - w.tick:
			if not advance(w):
				return false
		var discarded: Array[SimEvent] = []
		if not present(w, discarded, true, observe) or w.tick != end:
			return false
	w.events.clear()
	return next == orders.size() and preload("res://src/core/siege_proof.gd").claim(w) == checksum


func settle(state: CampaignState, w: SimWorld) -> bool:
	if (
		winner == SimWorld.NO_WINNER
		or not stopped.is_empty()
		or w.get_instance_id() != _identity
		or w.tick != applied
	):
		return false
	return transaction.settle(state, owner._generation)
