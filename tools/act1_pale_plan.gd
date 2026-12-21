extends RefCounted
## Pale Bridge's late funded rehearsal. This is a benchmark player, not a campaign rule.
## The layout names ordinary player targets on this map. The live campaign supplies every
## squad ID, price, legal position, repair result and outcome.

const Assist = preload("res://tools/act1_bot_assist.gd")
const DAY = preload("res://tools/act1_defense_bot.gd").CampaignDay
const Masonry = preload("res://tools/act1_raid_masonry.gd")
const Positions = preload("res://tools/act1_bot_positions.gd")
const EARLY_NORTH: int = 5
const SCREEN_LIMIT: float = 150.0
const REPAIR_LIMIT: int = 12
const NORTH_POSTS: Array[int] = [59, 11, 17, 63, 13, 4, 49, 2]
const TOWER_SITES: Array[int] = [40, 160, 288, 736, 992, 416, 544]
const COVER_ORDER: Array[int] = [0, 2, 3, 4, 1, 5, 6, 7]
const COVER: Array[Vector2] = [
	Vector2(746, 397),
	Vector2(634, 480),
	Vector2(780, 624),
	Vector2(662, 678),
	Vector2(802, 790),
	Vector2(660, 840),
	Vector2(768, 975),
	Vector2(640, 1010),
]
const ROSTER: Array[StringName] = [
	&"badh_rodakh",
	&"badh_rodakh",
	&"archer",
	&"archer",
	&"archer",
	&"archer",
	&"archer",
	&"archer",
	&"archer",
	&"archer",
	&"crossbowman",
	&"crossbowman",
	&"crossbowman",
	&"rondashier",
	&"crossbowman",
	&"rondashier",
]

var screen: Dictionary[int, Vector2] = {}
var shields: Dictionary[int, PackedInt32Array] = {}


static func handles(state: CampaignState, opted_in: bool) -> bool:
	return (
		opted_in
		and not state.story_assault
		and state.story_id == "pale_bridge"
		and state.duration == 5
		and state.day >= state.duration - 1
		and state.enemy_tactics == 0
		and state.challenge == 0
		and not state.verified
		and state.ledger.test_daily_amount(state.day) >= 0
	)


func prepare_day(db: GameDB, state: CampaignState) -> String:
	if not handles(state, true) or state.phase != CampaignState.Phase.MORNING:
		return "paid bridge preparation has no eligible funded morning"
	var first := state.ledger.entries.size()
	var payout := state.ledger.test_daily_amount(state.day)
	var keep := DataConvert.to_int(state.fort.get("keep_hp"), -1)
	var refusal := _fourth(db, state) if state.day < state.duration else _last(db, state)
	if not refusal.is_empty():
		return refusal
	if (
		state.ledger.test_daily_amount(state.day) != payout
		or DataConvert.to_int(state.fort.get("keep_hp"), -1) != keep
		or not _only_paid(state, first)
	):
		return "paid bridge preparation changed funding, keep health or the ordinary ledger"
	return ""


func prepare_night(db: GameDB, state: CampaignState) -> String:
	if not handles(state, true) or state.phase != CampaignState.Phase.NIGHT:
		return "paid bridge raid has no eligible settled night"
	var first := state.ledger.entries.size()
	var keep := DataConvert.to_int(state.fort.get("keep_hp"), -1)
	var repaired := Masonry.prepare(db, state, true)
	if _open_front_masonry(_fort(db, state), db):
		return "ordinary night repairs could not close the exposed front curtain"
	if not Positions.protect_general(db, state):
		return "no legal protected night position for the General"
	if DataConvert.to_int(state.fort.get("keep_hp"), -1) != keep or not _only_paid(state, first):
		return "night preparation changed the keep or the ordinary ledger"
	print("Act I paid bridge night d%d: repaired %d breaches." % [state.day, repaired.size()])
	return ""


func _fourth(db: GameDB, state: CampaignState) -> String:
	if (
		not CampaignSmithy.staffed(state)
		or state.powder != 0
		or state.building_count("warehouse") != 0
	):
		return "the bridge's powder-free plan needs a staffed forge and a ruined magazine"
	var inherited := _reserve_gunners(db, state)
	if inherited.size() < NORTH_POSTS.size():
		return "not enough surviving ground muskets to garrison the bridge curtain"
	var paid: Array[int] = []
	var refusal := _mend_mechanism(state)
	if refusal.is_empty():
		refusal = _recruit(db, state, paid)
	if refusal.is_empty():
		refusal = _fortify(db, state, inherited)
	if not refusal.is_empty():
		return refusal
	for i in NORTH_POSTS.size():
		if i != EARLY_NORTH:
			refusal = _wall_post(db, state, inherited[i], NORTH_POSTS[i])
			if not refusal.is_empty():
				return refusal
	for i: int in [13, 15]:
		var at := 5 if i == 13 else 7
		var modules := PackedInt32Array([at, at + 1])
		refusal = _wall_post(db, state, paid[i], at, modules)
		if not refusal.is_empty():
			return refusal
		shields[paid[i]] = modules
	return _post_screen(db, state, paid)


func _last(db: GameDB, state: CampaignState) -> String:
	var refusal := _mend_mechanism(state)
	if refusal.is_empty():
		var fort := _fort(db, state)
		refusal = _repair(db, state, fort.fortress.gate_index)
	if not refusal.is_empty():
		return refusal
	var bolt := db.get_unit(&"badh_rodakh")
	if not _powder_free(bolt) or bolt.tier != 5:
		return "the Order's rank-V powder-free archers are unavailable"
	for _attempt in 2:
		var counts := HolyOrders.roster_counts(state)
		if DataConvert.to_int(counts.get(&"badh_rodakh")) >= 2:
			break
		if (
			state.roster.size() >= state.squad_cap()
			or not HolyOrders.hire_lock(db, state, bolt).is_empty()
			or state.gold - state.hire_price(bolt) < db.rules.act1_bot.reserve_gold
		):
			break
		refusal = state.hire(db, bolt.id)
		if not refusal.is_empty():
			return refusal
	DAY.prepare(db, state)
	var report := Assist.reinforce_tactical(db, state, 0)
	if report.is_empty() or DataConvert.to_int(report.get("granted"), -1) != 0:
		return "no native-admissible funded final morning without extra aid"
	if not Positions.protect_general(db, state):
		return "no legal protected final-day position for the General"
	return ""


static func _recruit(db: GameDB, state: CampaignState, paid: Array[int]) -> String:
	for i in ROSTER.size():
		var refusal := _open_room(db, state, i)
		if not refusal.is_empty():
			return refusal
		var kind := ROSTER[i]
		var definition := db.get_unit(kind)
		if (
			definition.id != kind
			or not definition.is_player_offer()
			or definition.has_tag(&"gunpowder")
		):
			return "ordinary powder-free recruitment is unavailable: %s" % kind
		if kind == &"badh_rodakh" and definition.tier != 5:
			return "the paid Order offer is no longer rank V"
		refusal = state.hire(db, kind)
		if not refusal.is_empty():
			return refusal
		var row: Dictionary = state.roster.back()
		var id := DataConvert.to_int(row.get("id"), -1)
		if str(row.get("kind")) != String(kind) or id < 0 or paid.has(id):
			return "the ordinary hire did not deliver a distinct squad"
		paid.append(id)
	for _shipment in 3:
		var refusal := state.stock("metal")
		if not refusal.is_empty():
			return refusal
	return ""


static func _open_room(db: GameDB, state: CampaignState, index: int) -> String:
	var refusal := ""
	match index:
		4:
			refusal = state.build(db, "barracks", Vector2(546, 386))
		8:
			refusal = state.build(db, "barracks", Vector2(594.983459472656, 232.256576538086))
		12:
			refusal = state.build(db, "cathedral", Vector2(283.581634521484, 362.423522949219))
	if not refusal.is_empty():
		return refusal
	if index == 12:
		for _shipment in 2:
			refusal = state.stock("mana")
			if not refusal.is_empty():
				return refusal
		refusal = Doctrine.buy(state, db, "war")
		if not refusal.is_empty():
			return refusal
		if Doctrine.rank(state.doctrine, "war") != 4:
			return "the ordinary doctrine purchase did not reach War IV"
	if index == 12 or index == 14:
		return BarracksUpgrade.raise(state)
	return ""


static func _fortify(db: GameDB, state: CampaignState, inherited: PackedInt32Array) -> String:
	var wall := _fort(db, state).fortress
	var miner: SiegeProfile = db.siege.machines.get(&"miner")
	if miner == null or wall.gate_index != 9 or wall.segment(13) == null:
		return "the bridge repair route is not present on this layout"
	for index in range(3, 14):
		if index == 12:
			continue
		if index == 5:
			var expected := PackedInt32Array([4, 3])
			var post := _wall_post(db, state, inherited[EARLY_NORTH], 4, expected)
			if not post.is_empty():
				return post
		var needed := miner.damage + 1 if index == 10 or index == 11 else 0
		var refusal := _repair(db, state, index, needed)
		if not refusal.is_empty():
			return refusal
	for site in TOWER_SITES:
		var siege := _fort(db, state)
		var section := WallTowerWorks.section_for(siege.fortress, site)
		if section == null or section.hp <= 0 or not siege.tower_blocker(site).is_empty():
			return "no legal crossbow platform at bridge site %d" % site
		var refusal := CampaignFort.change(
			state, db, SiegeCommand.Action.BUILD_TOWER, section.index, &"crossbow", site
		)
		if not refusal.is_empty():
			return refusal
		if site == 416 or site == 544:
			continue
		for _upgrade in 2:
			refusal = CampaignFort.change(
				state, db, SiegeCommand.Action.UPGRADE_POWER, section.index, &"", site
			)
			if not refusal.is_empty():
				return refusal
	return ""


static func _mend_mechanism(state: CampaignState) -> String:
	return CampaignEvents.repair_gate(state) if state.gate_broken else ""


static func _repair(db: GameDB, state: CampaignState, index: int, minimum: int = 0) -> String:
	for work in REPAIR_LIMIT + 1:
		var fort := _fort(db, state)
		var section := fort.fortress.segment(index)
		if section == null:
			return "bridge repair targeted a missing wall section %d" % index
		var target := mini(minimum, section.max_hp) if minimum > 0 else section.max_hp
		if section.hp >= target and (not section.gate or not section.passable()):
			return ""
		var quote := CampaignTowerRepair.section_price(state, fort, section)
		if (
			work == REPAIR_LIMIT
			or quote <= 0
			or not fort.needs_repair(section)
			or state.gold - quote < db.rules.act1_bot.reserve_gold
		):
			break
		var refusal := CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, index, &"")
		if not refusal.is_empty():
			return refusal
	return "ordinary paid repair cannot secure bridge section %d" % index


static func _reserve_gunners(db: GameDB, state: CampaignState) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for row in state.roster:
		var definition := db.get_unit(StringName(str(row.get("kind"))))
		if (
			DataConvert.to_int(row.get("fit")) > 0
			and not row.has(CampaignDeployment.WALL)
			and not row.has(CampaignDeployment.SPOT)
			and definition.is_ranged()
			and definition.has_tag(&"infantry")
			and definition.has_tag(&"gunpowder")
		):
			ids.append(DataConvert.to_int(row.get("id"), -1))
	return ids


static func _wall_post(
	db: GameDB,
	state: CampaignState,
	id: int,
	index: int,
	required: PackedInt32Array = PackedInt32Array()
) -> String:
	var wall := _fort(db, state).fortress
	var part := wall.segment(index)
	if part == null:
		return "bridge post is not a wall section: %d" % index
	var refusal := CampaignDeployment.post(
		state, db, PackedInt32Array([id]), wall.center(part), index
	)
	if not refusal.is_empty():
		return refusal
	for row in state.roster:
		if DataConvert.to_int(row.get("id"), -1) != id:
			continue
		var modules := CampaignDeployment.modules_of(row)
		if modules.has(index) and (required.is_empty() or modules == required):
			return ""
		break
	return "ordinary bridge post cannot cover its wall section %d" % index


func _post_screen(db: GameDB, state: CampaignState, paid: Array[int]) -> String:
	for i in COVER.size():
		var roster_id := paid[COVER_ORDER[i]]
		var world := _preview(db, state)
		if world == null:
			return "native owner would not preview the paid bridge roster"
		var squad := deployed(world, roster_id)
		if squad == null or not squad.is_alive() or not _powder_free(squad.def):
			return "the paid bridge screen was not projected as fit powder-free infantry"
		var point := DefenderGround.find(
			world, squad, COVER[i], CampaignDeployment.well_footprint(world)
		)
		if not point.is_finite() or point.distance_to(COVER[i]) > SCREEN_LIMIT:
			return "the bridge has no legal ground post in screen band %d" % i
		var refusal := CampaignDeployment.post(state, db, PackedInt32Array([roster_id]), point)
		if not refusal.is_empty():
			return refusal
		screen[roster_id] = point
	return ""


static func deployed(world: SimWorld, roster_id: int) -> SimSquad:
	return world.get_squad(DataConvert.to_int(world.supplies.deployment.get(roster_id), -1))


static func _powder_free(definition: UnitDef) -> bool:
	return (
		definition.is_ranged()
		and definition.has_tag(&"infantry")
		and not definition.has_tag(&"gunpowder")
	)


static func _preview(db: GameDB, state: CampaignState) -> SimWorld:
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	if copy == null or not CampaignBattle.begin(copy, false):
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(copy, db))
	var runner := SimRunner.new(world, false)
	return world if runner.begin_defense(copy, 1) else null


static func _fort(db: GameDB, state: CampaignState) -> SiegeBattle:
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := CampaignFort.saved_battle(db, saved)
	CampaignFort.restore(siege, saved)
	return siege


static func _open_front_masonry(fort: SiegeBattle, db: GameDB) -> bool:
	var miner: SiegeProfile = db.siege.machines.get(&"miner")
	if miner == null:
		return true
	for part in fort.fortress.segments:
		if (
			not part.gate
			and part.hp == 0
			and part.max_hp > miner.damage
			and fort.needs_repair(part)
		):
			return true
	return false


static func _only_paid(state: CampaignState, first: int) -> bool:
	for i in range(first, state.ledger.entries.size()):
		var row: Dictionary = state.ledger.entries[i]
		if (
			DataConvert.to_int(row.get("day")) != state.day
			or str(row.get("reason")) not in CampaignLedger.SPENDING
			or DataConvert.to_int(row.get("amount")) >= 0
		):
			return false
	return state.audit().is_empty()
