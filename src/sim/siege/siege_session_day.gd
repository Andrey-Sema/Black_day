extends RefCounted
## Campaign bridge for the opt-in assault owner and isolated defense trials.
## Start from an assault already accepted by CampaignBattle.begin. No live
## SimWorld is stored. The terminal conversion runs only after a finished tick.

const RECEIPT := 2
const DefenseDay = preload("res://src/sim/siege/siege_session_defense_day.gd")
const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const Logistics = preload("res://src/sim/siege/siege_session_logistics.gd")
const Castle = preload("res://src/sim/siege/siege_session_castle.gd")
const Realized = preload("res://src/sim/story/realized_expedition_spec.gd")
const Written = preload("res://src/sim/siege/siege_session_script.gd")

var session: SiegeSession
var _db: GameDB
var _original := ""
var _identity := 0
var _generation := 0
var _committed := false
var _frozen_proposal := ""
var _written_proposal: Replay
var _report_operation := false
var _operation_evidence: StoryOperationEvidence
var _return_manifest: Dictionary = {}
var _return_capture: StoryOperationReturnCapture


func _input_refusal(state: CampaignState, db: GameDB, generation: int) -> String:
	if session != null:
		return "admission: this transaction already owns a battle"
	if db == null or state == null:
		return "admission: campaign or database missing"
	if generation <= 0:
		return "admission: invalid generation %d" % generation
	if (
		state.phase not in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]
		or (state.story_assault and state.phase == CampaignState.Phase.RAID)
	):
		return "admission: the campaign is in another phase"
	if Realized.state_has_vest(state) and not state.audit().is_empty():
		return "expedition vest: the campaign ledger does not reconcile"
	return ""


## A provided world must be the fresh proposal for this exact campaign battle.
static func _source_refusal(source: SimWorld, state: CampaignState, db: GameDB) -> String:
	if source.db != db:
		return "admission: the world uses another database"
	if source.tick != 0:
		return "admission: the world is already at tick %d" % source.tick
	if source.rng_seed != CampaignBattle.scenario(state, db).rng_seed:
		return "admission: the world belongs to another battle"
	return ""


func begin(
	state: CampaignState,
	db: GameDB,
	generation: int,
	source: SimWorld = null,
	presentation: SimWorld = null
) -> bool:
	SiegeRefusal.clear()
	var invalid := _input_refusal(state, db, generation)
	if not invalid.is_empty():
		return SiegeRefusal.no(invalid)
	# Never infer the ordinary pilot from coincident seeds or a foreign t0
	# world. Only the actual mission rebuilt here can enter that path.
	var rebuilt := source == null
	# Admission is by mechanics: every rule the trial flag opens is still checked
	# by Defense.configuration and the owner, so any rebuilt day may try it.
	var pilot := rebuilt
	var proposal: Replay
	var frozen := ""
	var vest_authorized := false
	if source == null:
		proposal = CampaignBattle.scenario(state, db)
		source = BattleSetup.from_replay(db, proposal)
	else:
		var mismatch := _source_refusal(source, state, db)
		if not mismatch.is_empty():
			return SiegeRefusal.no(mismatch)
	if Realized.needs_binding(state, db, source):
		if proposal == null:
			proposal = CampaignBattle.scenario(state, db)
		var canonical := Realized.canonical_source(source, db, proposal)
		if canonical == null:
			return SiegeRefusal.no("realized expedition: different campaign proposal or topology")
		source = canonical
		frozen = proposal.to_json()
		vest_authorized = Realized.state_has_vest(state)
	if (
		not _bind_written(state, db, source, proposal, presentation)
		or (
			not state.story_assault
			and source.siege != null
			and source.commander != null
			and SiegeSession.Defense.Town.first(source)
			and SiegeRefusal.hit(
				not rebuilt or not SiegeSession.Defense.Town.campaign(state, source),
				"the campaign's town"
			)
		)
	):
		return false
	session = (
		SiegeSession.start_expedition(source, generation, vest_authorized)
		if state.story_assault
		else SiegeSession._begin_defense(source, generation, pilot)
	)
	if session == null:
		# The raw native trail is process-wide. A GDScript guard may have rejected
		# this launch before the owner ran, so report only this attempt's notes.
		return (
			false if SiegeRefusal.noted() else SiegeRefusal.no("admission: the owner did not start")
		)
	_db = db
	_identity = state.get_instance_id()
	_original = CampaignCodec.encode(state)
	_generation = generation
	_frozen_proposal = frozen
	return true


func _bind_written(
	state: CampaignState, db: GameDB, source: SimWorld, proposal: Replay, presentation: SimWorld
) -> bool:
	_written_proposal = null
	if not Written.matches(source, presentation):
		return SiegeRefusal.no("written battle: different clock, goal or columns")
	var written := source.siege != null and source.siege.scripted != null
	var authored := not state.story_assault and not SceneCalendar.terms(state, state.day).is_empty()
	if not written and (proposal != null or not authored):
		return true
	if proposal == null:
		proposal = CampaignBattle.scenario(state, db)
		if not Written.matches(BattleSetup.from_replay(db, proposal), source):
			return SiegeRefusal.no("written battle: different campaign proposal")
	if not written:
		return true
	# Retain the validated input, not the mutable scene calendar or a live world.
	_written_proposal = Replay.from_dict(proposal.to_dict().duplicate(true))
	return _written_proposal != null


## The isolated story bridge opts into the extra terminal summary. The ordinary battle
## owner does not count receipt slots a second time.
func report_operation(manifest: Dictionary = {}) -> void:
	_report_operation = true
	_return_manifest = manifest.duplicate(true)


func operation_return(before: Array, state: CampaignState) -> StoryOperationReturn:
	if not _committed or _return_capture == null:
		return null
	return _return_capture.finish(before, state)


func operation_day_return(before: Array, state: CampaignState) -> Dictionary:
	if not _committed or _return_capture == null:
		return {}
	return _return_capture.daily(before, state)


func operation_evidence() -> StoryOperationEvidence:
	if _operation_evidence == null:
		return null
	return StoryOperationEvidence.read(_operation_evidence.write())


## Guard both the battle identity and the exact pre-day economy. An out-of-date
## delivery never consumes a result. All conversion below is on a private object.
func settle(state: CampaignState, generation: int) -> bool:
	if (
		_committed
		or session == null
		or state == null
		or generation != _generation
		or state.get_instance_id() != _identity
		or state.phase not in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]
		or CampaignCodec.encode(state) != _original
	):
		return false
	var r: Dictionary = session._native.call(&"receipt", generation, session._tick)
	if (
		r.get("version") != RECEIPT
		or r.generation != generation
		or r.tick != session._tick
		or r.winner not in [0, 1]
		or session._tick <= 0
	):
		return false
	# Immutable mission data (tower profiles, campaign roster IDs, prices) is
	# reconstructed once. This world is not stepped, rendered or saved.
	var result := _settlement_world(state)
	if (
		result == null
		or not _army(result, r)
		or not _fort(result, r)
		or not _castle(result, r)
		or not _written(result, r)
		or not _capture_return(state, result, r)
	):
		return false
	var supplies := result.supplies
	var powder_before := supplies.powder
	var gold_before := state.gold
	supplies.powder = r.powder
	supplies.powder_spent = r.powder_spent
	supplies.warehouse_lost = r.warehouse_lost
	supplies.kills = r.kills
	supplies.bounty = r.bounty
	supplies.crystals = r.crystals
	supplies.shooter_gold = r.shooter_gold
	if state.story_assault:
		if not Logistics.restore(result, r):
			return false
		result.assault_player.defender_powder = r.defender_powder
		result.assault_player.spent = r.spent
		result.assault_player.field_camp.spent = r.camp_spent
		result.assault_player.engine_purchases = r.engines
	elif not DefenseDay.restore(result, r, session._types):
		return false
	result.tick = r.tick
	result.siege.phase = SiegeBattle.Phase.FINISHED
	result.siege.winner = r.winner
	if r.has("trial_purse") and state.ledger.is_trial():
		result.supplies.powder = mini(result.supplies.powder, state.powder_cap())
		state.earn(CampaignLedger.TRIAL_REASON, r.trial_purse as int)
	# An optional exact evacuation manifest for the experimental prologue route.
	# The ordinary day's result is not changed, even if export cannot be represented.
	var prologue := (
		StoryOperationPrologue.capture(state, result, r, session._types, session.snapshot())
		if StoryOperationPrologue.is_mission(state.story_id) and state.day == state.duration
		else {}
	)
	# Single commit point. CampaignBattle handles the normal roster, casualty,
	# XP, budget and victory rules, not a parallel implementation of them.
	_committed = CampaignBattle.settle(state, result, true)
	if _committed and not prologue.is_empty():
		state.set_meta(StoryOperationPrologue.META, prologue)
	if _committed and _report_operation and result.siege.scripted != null:
		_operation_evidence = StoryOperationEvidence.from_receipt(
			r, result.db, session._types, powder_before, gold_before
		)
	return _committed


func _capture_return(state: CampaignState, result: SimWorld, receipt: Dictionary) -> bool:
	if _return_manifest.is_empty():
		return true
	_return_capture = StoryOperationReturnCapture.observe(
		state, result, receipt, session._types, _return_manifest
	)
	if _return_capture == null:
		return SiegeRefusal.no("operation return: roster or native stock did not reconcile")
	return true


func _settlement_world(state: CampaignState) -> SimWorld:
	if _written_proposal != null:
		var written := BattleSetup.from_replay(_db, _written_proposal)
		return written if written.siege != null and written.siege.scripted != null else null
	if _frozen_proposal.is_empty():
		return BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var proposal := Replay.from_json(_frozen_proposal)
	if proposal == null or not Realized.still_authored(_db, proposal):
		SiegeRefusal.no("realized expedition: author changed since admission")
		return null
	var result := BattleSetup.from_replay(_db, proposal)
	if result.siege == null or result.assault_player == null:
		SiegeRefusal.no("realized expedition: frozen proposal no longer constructs")
		return null
	return result


func _army(world: SimWorld, r: Dictionary) -> bool:
	var squads: PackedInt64Array = r.squads
	var troops: PackedInt64Array = r.troops
	if squads.size() % 5 or troops.size() % 4 or squads.size() < 5 * world.squads.size():
		return false
	var cursor := 0
	var castle := Castle.spawned(r.get("castle", PackedInt64Array()) as PackedInt64Array)
	var royal: Array[StringName] = []
	if r.get("king_arrived", false):
		royal.assign([&"guard_pike", &"guard_pike", &"winged_hussar"])
	if world.front != null and world.front.objective == "evacuate":
		royal.push_front(&"refugees")
		royal.push_front(&"refugees")
	for i in range(0, squads.size(), 5):
		var id := 1 + i / 5
		var team := squads[i]
		var count := squads[i + 1]
		if team not in [0, 1] or count < 1 or cursor + count * 4 > troops.size():
			return false
		var type := troops[cursor + 1]
		if type < 0 or type >= session._types.size():
			return false
		var kind := session._types[type]
		var s := _slot(world, id, kind, team, count, royal, castle)
		if s == null or s.team != team or s.def.id != kind or s.members.size() != count:
			return false
		s.routed = bool(squads[i + 2])
		if squads[i + 3]:
			world.morale.escaped[id] = squads[i + 3]
		s.awareness = squads[i + 4]
		for member in s.members:
			var health := troops[cursor + 2]
			var cap := troops[cursor + 3]
			if (
				troops[cursor] != id
				or troops[cursor + 1] != type
				or cap <= 0
				or health < 0
				or health > cap
			):
				return false
			member.max_hp = cap
			member.hp = health
			if not health:
				member.state = SimUnit.State.DEAD
			cursor += 4
	world._remove_dead()
	return (
		cursor == troops.size()
		and &"refugees" not in royal
		and Raid.ledger_fits(world, session._types, session._quotes, r.get("raid_hires_v1"))
	)


## Rebuild a late paid hire, a castle's spawn ([param castle], id -> kind) or a deferred
## relief slot only if it was absent at bootstrap.
static func _slot(
	world: SimWorld,
	id: int,
	kind: StringName,
	team: int,
	count: int,
	royal: Array[StringName],
	castle: Dictionary = {}
) -> SimSquad:
	var s := world.get_squad(id)
	if s != null:
		return s
	if castle.has(id):
		# CastleSiegeEvents: the vassal's riders and Ferdinand's Guard, garrison-drilled.
		if (
			world.siege.castle_events == null
			or team != 0
			or castle[id] != kind
			or count != world.db.get_unit(kind).squad_size
		):
			return null
		s = world.spawn_squad(kind, 0, world.bounds.get_center(), Vector2.RIGHT, count)
		if s == null or s.id != id:
			return null
		BattleSupplies.drill_garrison(world, s)
		return s
	if Written.resident(world, kind, team):
		s = world.spawn_squad(kind, 0, world.bounds.get_center(), Vector2.LEFT, count)
		return s if s != null and s.id == id else null
	if (
		kind == &"refugees"
		and (team != 0 or world.front == null or world.front.objective != "evacuate")
	):
		return null
	if (
		world.assault_player == null
		and team == 0
		and kind not in royal
		and _raid(world, kind, count)
	):
		# A night-raid hire (RaidHireCommand): the campaign pays it from this record.
		s = world.spawn_squad(kind, 0, world.bounds.get_center(), Vector2.RIGHT, count)
		if s == null or s.id != id:
			return null
		BattleSupplies.drill_garrison(world, s)
		world.supplies.record_raid_hire(s, world.supplies.raid_price(kind))
		return s
	if world.assault_player == null and team == 0:
		if not royal.is_empty() and royal[0] == &"refugees" and kind != royal[0]:
			return null
		# Muster skips any formation that cannot land. Never accept extra,
		# reordered or partial relief squads from a terminal receipt.
		while not royal.is_empty() and royal[0] != kind:
			royal.pop_front()
		if royal.is_empty() or count != world.db.get_unit(kind).squad_size:
			return null
		royal.pop_front()
	elif world.assault_player != null and team == 1 and not world.assault_player.offers.has(kind):
		return null
	s = world.spawn_squad(kind, team, world.bounds.get_center(), Vector2.RIGHT, count)
	if s == null or s.id != id:
		return null
	if world.assault_player == null:
		return s
	if team == 0:
		world.assault_player.director.enlisted[id] = true
	else:
		world.assault_player.hired.append(s)
	return s


static func _written(world: SimWorld, r: Dictionary) -> bool:
	var script := world.siege.scripted
	if script == null or not r.has("script"):
		return script == null and not r.has("script") and not r.has(ScriptedBattle.PLAN_RECORD)
	return (
		script.mirror(r.script as PackedInt64Array)
		and script.mirror_plan(r.get(ScriptedBattle.PLAN_RECORD))
	)


## The castle's events of the day (CastleSiegeEvents.settle pays and enlists from them).
static func _castle(world: SimWorld, r: Dictionary) -> bool:
	var e := world.siege.castle_events
	if e == null or not r.has("castle"):
		return e == null and not r.has("castle")
	if not Castle.mirror(e, r.castle as PackedInt64Array):
		return false
	world.supplies.starting_gold += e.corruption_gold
	return true


static func _raid(world: SimWorld, kind: StringName, count: int) -> bool:
	var p := world.supplies
	return (
		world.commander != null
		and world.commander.raid
		and p != null
		and p.raid_squads.size() < p.raid_room
		and p.raid_price(kind) > 0
		and world.db.has_unit(kind)
		and count == world.db.get_unit(kind).squad_size
	)


static func _fort(world: SimWorld, r: Dictionary) -> bool:
	var siege := world.siege
	if not _fort_header(siege, r):
		return false
	var wall := siege.fortress
	var walls: PackedInt64Array = r["walls"]
	var towers: PackedInt64Array = r["towers"]
	var traps: PackedInt64Array = r["traps"]
	if (
		not _walls_fit(wall, walls)
		or not _towers_fit(siege, towers)
		or not _traps_fit(siege, traps)
		or not SiegeSession.Field.settle(siege.works, r)
	):
		return false
	# All row identities and health values now fit. Never apply part of a rejected
	# receipt (Field.settle itself validates all its rows before changing any wall).
	for i in walls.size():
		wall.segment(i).hp = walls[i]
	var footprint_changed := false
	for i in range(0, towers.size(), 3):
		var t := SiegeSession.Towers.tower_of(siege, towers[i])
		var hp := towers[i + 1]
		if t.on_field() and not t.ring_turret and (t.hp == 0) != (hp == 0):
			footprint_changed = true
		t.hp = hp
		t.aim = towers[i + 2]
	if footprint_changed:
		siege.works.revision += 1
	for i in range(0, traps.size(), 2):
		var trap := SiegeSession.Towers.trap_of(siege, traps[i])
		trap.hp = traps[i + 1]
		trap.spent = trap.hp == 0
	siege.keep.hp = r["keep_hp"] as int
	siege.keep.destroyed = siege.keep.hp == 0
	siege.powder_hp = r["warehouse"] as int
	return true


static func _fort_header(siege: SiegeBattle, r: Dictionary) -> bool:
	var keep_hp: Variant = r.get("keep_hp")
	var keep_max_hp: Variant = r.get("keep_max_hp")
	var warehouse: Variant = r.get("warehouse")
	return (
		keep_hp is int
		and keep_max_hp is int
		and keep_max_hp == siege.keep.max_hp
		and keep_hp >= 0
		and keep_hp <= keep_max_hp
		and warehouse is int
		and warehouse >= 0
		and warehouse <= roundi(siege.catalog.number("powder_hp"))
		and r.get("walls") is PackedInt64Array
		and r.get("towers") is PackedInt64Array
		and r.get("traps") is PackedInt64Array
	)


static func _walls_fit(wall: SiegeFortress, walls: PackedInt64Array) -> bool:
	if wall.ring == null or walls.size() != wall.segments.size() + wall.ring.pieces.size():
		return false
	for i in walls.size():
		var part := wall.segment(i)
		if part == null or walls[i] < 0 or walls[i] > part.max_hp:
			return false
	return true


static func _towers_fit(siege: SiegeBattle, towers: PackedInt64Array) -> bool:
	var fixed := siege.ring_turrets
	var count := fixed.towers.size() if fixed != null else 0
	if towers.size() != 3 * (count + siege.towers.size() + siege.works.towers.size()):
		return false
	var seen: Dictionary[int, bool] = {}
	for i in range(0, towers.size(), 3):
		var site := towers[i]
		var tower := SiegeSession.Towers.tower_of(siege, site)
		if (
			tower == null
			or tower.site != site
			or seen.has(site)
			or towers[i + 1] < 0
			or towers[i + 1] > tower.max_hp(siege.catalog)
			or towers[i + 2] < -180
			or towers[i + 2] > 180
		):
			return false
		seen[site] = true
	return true


static func _traps_fit(siege: SiegeBattle, traps: PackedInt64Array) -> bool:
	if traps.size() != 2 * (siege.traps.size() + siege.works.traps.size()):
		return false
	var seen: Dictionary[int, bool] = {}
	for i in range(0, traps.size(), 2):
		var id := traps[i]
		var trap := SiegeSession.Towers.trap_of(siege, id)
		if trap == null or seen.has(id) or traps[i + 1] < 0 or traps[i + 1] > trap.profile.hp:
			return false
		seen[id] = true
	return true
