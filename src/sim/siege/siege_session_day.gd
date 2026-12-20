extends RefCounted
## Campaign bridge for the opt-in assault owner and isolated defense trials.
## Start from an assault already accepted by CampaignBattle.begin. No live
## SimWorld is stored. The terminal conversion runs only after a finished tick.

const RECEIPT := 2
const DefenseDay = preload("res://src/sim/siege/siege_session_defense_day.gd")
const Logistics = preload("res://src/sim/siege/siege_session_logistics.gd")

var session: SiegeSession
var _db: GameDB
var _original := ""
var _identity := 0
var _generation := 0
var _committed := false


func begin(state: CampaignState, db: GameDB, generation: int, source: SimWorld = null) -> bool:
	if (
		session != null
		or db == null
		or state == null
		or generation <= 0
		or state.phase not in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]
		or (state.story_assault and state.phase == CampaignState.Phase.RAID)
	):
		return false
	# Never infer the ordinary pilot from coincident seeds or a foreign t0
	# world. Only the actual mission rebuilt here can enter that path.
	var rebuilt := source == null
	var pilot := rebuilt and state.story_id in ["cinder_yard", "linden_gate"]
	if source == null:
		source = BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	elif (
		source.db != db
		or source.tick != 0
		or source.rng_seed != CampaignBattle.scenario(state, db).rng_seed
	):
		return false
	const VETERANS := {
		"pale_bridge": Vector2i(1, 5),
		"bellfoundry": Vector2i(1, 6),
		"ash_citadel": Vector2i(2, 7),
		"torch_vale": Vector2i(2, 8),
		"marrow_gate": Vector2i(2, 9),
		"drum_keep": Vector2i(2, 10),
		"needle_fort": Vector2i(2, 11),
		"brass_gate": Vector2i(2, 12),
		"daybreak": Vector2i(2, 13)
	}
	if rebuilt and VETERANS.has(state.story_id):
		var route: Vector2i = VETERANS[state.story_id]
		pilot = (
			state.day == 1
			and source.commander != null
			and source.commander.escalation == route.y
			and source.front == null
			and (
				source.commander.difficulty
				== (
					AssaultDirector.Difficulty.OATHBOUND
					if route.y >= 12
					else AssaultDirector.Difficulty.VETERAN
				)
			)
			and source.siege != null
			and source.siege.ring_turrets != null
			and source.siege.ring_turrets.act_id == route.x
		)
	var empire := {
		"tarn_orchards": 30,
		"tarn_crossroads": 31,
		"last_lock": 32,
		"saltbreak_pier": 20,
		"harbor_refuge": 21,
		"tidevault": 22,
		"shale_beacon": 23,
		"cargo_wall": 24,
		"storm_breakwater": 25,
		"tarn_bridge": 26,
		"ferrymen_bank": 27,
		"tarn_mill": 28,
		"floodgate_watch": 29
	}
	if rebuilt and state.story_id in empire:
		pilot = (
			state.day == 1
			and source.commander != null
			and source.commander.escalation == empire[state.story_id]
			and source.front != null
			and source.front.faction_id == "empire"
			and SiegeSession.Defense.Orchard.company_profile(source)
			and source.siege != null
			and source.siege.ring_turrets != null
			and (
				source.siege.ring_turrets.act_id
				== (
					6
					if (
						state.story_id
						in [
							"tarn_orchards",
							"tarn_crossroads",
							"last_lock",
							"tarn_bridge",
							"ferrymen_bank",
							"tarn_mill",
							"floodgate_watch"
						]
					)
					else 8
				)
			)
		)
	if rebuilt and state.story_id == "orchard_camp":
		pilot = state.day == 1 and SiegeSession.Defense.Baron.fits(source)
	if rebuilt and state.story_id == "hollow_bank":
		pilot = state.day == 1 and SiegeSession.Defense.Orchard.Horde.bank(source)
	var horde := {
		"dawn_outwork": 26,
		"snowbound_road": 27,
		"ashwatch_pass": 29,
		"burnt_gatehouse": 28,
		"hearthward": 30,
		"dawn_citadel": 31
	}
	if rebuilt and state.story_id in horde:
		pilot = (
			state.day == 1
			and source.front != null
			and source.front.faction_id == "horde"
			and source.commander != null
			and source.commander.escalation == horde[state.story_id]
			and SiegeSession.Defense.Orchard.company_profile(source)
			and source.siege != null
			and source.siege.ring_turrets != null
			and source.siege.ring_turrets.act_id == 9
		)
	var hollow := {
		"silt_well": 35,
		"fen_lantern": 33,
		"fen_bell": 36,
		"black_sluice": 37,
		"fen_sunken_road": 38,
		"reed_refuge": 34,
		"crown_gate": 24
	}
	if rebuilt and hollow.has(state.story_id):
		pilot = (
			state.day == 1
			and source.commander != null
			and source.commander.escalation == hollow[state.story_id]
			and SiegeSession.Defense.Orchard.company_profile(source)
			and source.siege != null
			and source.siege.ring_turrets != null
			and source.front != null
			and source.front.faction_id == "undead"
			and source.siege.ring_turrets.act_id == (5 if state.story_id == "crown_gate" else 7)
		)
	if rebuilt and state.story_id in ["river_ash", "troll_causeway"]:
		var sortie := state.story_id == "troll_causeway"
		pilot = (
			state.day == 1
			and source.commander != null
			and source.commander.escalation == (23 if sortie else 22)
			and SiegeSession.Defense.Orchard.company_profile(source)
			and source.front.objective == ("sortie" if sortie else "evacuate")
			and source.siege != null
			and source.siege.ring_turrets != null
			and source.siege.ring_turrets.act_id == 5
		)
	if rebuilt and state.story_id in ["bracken_rise", "silver_quay"]:
		var quay := state.story_id == "silver_quay"
		pilot = (
			state.day == 1
			and source.commander != null
			and source.commander.escalation == (19 if quay else 14)
			and source.front != null
			and source.front.objective == "evacuate"
			and source.siege != null
			and source.siege.ring_turrets != null
			and source.siege.ring_turrets.act_id == (4 if quay else 3)
		)
	if rebuilt and state.story_id == "hushed_gates":
		pilot = (
			state.day == 1
			and source.commander != null
			and source.commander.escalation == 20
			and source.front != null
			and source.front.objective == "commander"
			and source.siege != null
			and source.siege.ring_turrets != null
			and source.siege.ring_turrets.act_id == 4
		)
	if rebuilt and state.story_id in ["iron_pass", "chalk_port"]:
		pilot = (
			state.day == 1
			and source.commander != null
			and source.commander.escalation == (18 if state.story_id == "chalk_port" else 15)
			and source.front != null
			and source.front.terrain == ("port" if state.story_id == "chalk_port" else "pass")
			and source.siege != null
			and source.siege.ring_turrets != null
			and source.siege.ring_turrets.act_id == (4 if state.story_id == "chalk_port" else 3)
		)
	if rebuilt and state.story_id in ["salt_road", "white_mill"]:
		# The two routes differ both in escalation and in whether the barn is guarded.
		var guarded := state.story_id == "white_mill"
		pilot = (
			state.day == 1
			and source.commander != null
			and source.commander.escalation == (2 if guarded else 1)
			and source.siege != null
			and source.siege.incidents != null
			and source.siege.incidents.barn_bandits == guarded
			and source.siege.incidents.barn_gold > 0
		)
	if (
		not state.story_assault
		and source != null
		and source.siege != null
		and source.commander != null
		and SiegeSession.Defense.Town.first(source)
		and (not rebuilt or not SiegeSession.Defense.Town.campaign(state, source))
	):
		return false
	session = (
		SiegeSession.start_expedition(source, generation)
		if state.story_assault
		# Only the listed pilots have end-to-end proofs. Adjacent ordinary
		# maps can share the initial wave but diverge after contact.
		else SiegeSession._begin_defense(source, generation, pilot)
	)
	if session == null:
		return false
	# Older ABI-v22 binaries reconsider trap clearance on non-decision ticks.
	if pilot and state.story_id == "linden_gate" and session.frame().get("defense_revision") != 1:
		session = null
		return false
	_db = db
	_identity = state.get_instance_id()
	_original = CampaignCodec.encode(state)
	_generation = generation
	return true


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
	var result := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	if not _army(result, r) or not _fort(result, r):
		return false
	var supplies := result.supplies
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
	# Single commit point. CampaignBattle handles the normal roster, casualty,
	# XP, budget and victory rules, not a parallel implementation of them.
	_committed = CampaignBattle.settle(state, result)
	return _committed


func _army(world: SimWorld, r: Dictionary) -> bool:
	var squads: PackedInt64Array = r.squads
	var troops: PackedInt64Array = r.troops
	if squads.size() % 5 or troops.size() % 4 or squads.size() < 5 * world.squads.size():
		return false
	var cursor := 0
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
		var s := _slot(world, id, kind, team, count, royal)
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
	return cursor == troops.size() and &"refugees" not in royal


## Rebuild a late paid hire or deferred relief slot only if it was absent at bootstrap.
static func _slot(
	world: SimWorld, id: int, kind: StringName, team: int, count: int, royal: Array[StringName]
) -> SimSquad:
	var s := world.get_squad(id)
	if s != null:
		return s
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
	var keep_hp: Variant = r.get("keep_hp")
	var keep_max_hp: Variant = r.get("keep_max_hp")
	if (
		not keep_hp is int
		or not keep_max_hp is int
		or keep_max_hp != siege.keep.max_hp
		or keep_hp < 0
		or keep_hp > keep_max_hp
	):
		return false
	var wall := siege.fortress
	var walls: PackedInt64Array = r.walls
	if walls.size() != wall.segments.size() + wall.ring.pieces.size():
		return false
	for i in walls.size():
		var part := wall.segment(i)
		if walls[i] < 0 or walls[i] > part.max_hp:
			return false
		part.hp = walls[i]
	var towers: PackedInt64Array = r.towers
	var fixed := siege.ring_turrets
	var count := fixed.towers.size() if fixed != null else 0
	if towers.size() != 3 * (count + siege.towers.size()):
		return false
	for i in range(0, towers.size(), 3):
		var site := towers[i]
		var t: SiegeTower = siege.towers.get(site)
		if t == null:
			var index := RingTurrets.FIRST_SITE - site
			if index < 0 or index >= count:
				return false
			t = fixed.towers[index]
		if t.site != site or towers[i + 1] < 0 or towers[i + 1] > t.max_hp(siege.catalog):
			return false
		t.hp = towers[i + 1]
		t.aim = towers[i + 2]
	var traps: PackedInt64Array = r.traps
	if traps.size() != 2 * siege.traps.size():
		return false
	for i in range(0, traps.size(), 2):
		var trap: SiegeTrap = siege.traps.get(traps[i])
		if trap == null or traps[i + 1] < 0 or traps[i + 1] > trap.profile.hp:
			return false
		trap.hp = traps[i + 1]
		trap.spent = trap.hp == 0
	siege.keep.hp = keep_hp as int
	siege.keep.destroyed = keep_hp == 0
	siege.powder_hp = r.warehouse
	return true
