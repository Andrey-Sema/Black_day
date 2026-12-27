class_name ExpeditionDirector
extends RefCounted
## One deterministic doctrine per sortie. A preview and an actual assault must buy
## exactly the same defense, without looking at the player's placement or orders.
enum Plan {
	LINE,
	NORTH,
	SOUTH,
	CROSSFIRE,
	BATTERY,
	SNIPERS,
	MARSH,
	REDOUBT,
	PIKES,
	FIRE,
	RESERVE,
	RAID,
	SWEEP,
	BREAKOUT
}
const COUNT := 14
## Named plans are stable story data. The last three plans respond to a previous day's camp
## and remain the director's decision, not an opening option.
const AUTHORED_KEY := "expedition_defense"
const GARRISON_KEY := "expedition_garrison"
const OPENING_PLANS: Dictionary[String, int] = {
	"line": Plan.LINE,
	"north": Plan.NORTH,
	"south": Plan.SOUTH,
	"crossfire": Plan.CROSSFIRE,
	"battery": Plan.BATTERY,
	"snipers": Plan.SNIPERS,
	"marsh": Plan.MARSH,
	"redoubt": Plan.REDOUBT,
	"pikes": Plan.PIKES,
	"fire": Plan.FIRE,
	"reserve": Plan.RESERVE,
}
## Faction slots: line, brace, screen, special and flanker. Strings repeat to the cap.
const ROLES := {"L": "line", "B": "brace", "S": "screen", "R": "special", "F": "flank"}
const DRAFT: Array[String] = [
	"LBRSLR",
	"SBRRBL",
	"BLRSLR",
	"RRLBR",
	"SLSBR",
	"RRSRBL",
	"BBRSR",
	"LSBBLR",
	"BBLBSR",
	"RRSLB",
	"FFBLLR",
	"FBLR",
	"FLRS",
	"BLFR"
]
const BATTERIES: Array[String] = [
	"arrow crossbow cannon",
	"cannon crossbow arrow",
	"ballista arrow cannon",
	"crossbow ballista watch",
	"cannon mortar watch",
	"arquebus crossbow",
	"flame arrow tar",
	"ballista mortar watch",
	"crossbow arrow watch",
	"flame tar mortar watch",
	"ballista watch cannon",
	"cannon crossbow watch",
	"ballista cannon mortar",
	"cannon ballista arrow"
]
const OBSTACLES: Array[String] = [
	"stakes",
	"mine",
	"stakes",
	"caltrops",
	"stakes",
	"moat",
	"moat",
	"caltrops",
	"stakes",
	"tar_pit",
	"mine",
	"caltrops",
	"moat",
	"stakes"
]
const TARGETS: Array[StringName] = [&"workshop", &"warehouse", &"barracks"]
const STEP := StoryAssault.STEP

var policy: int
var purse: int
var spent: Dictionary[String, int] = {}
var patrols: Array[int] = []
var enlisted: Dictionary[int, bool] = {}


func _init(plan: int, gold: int) -> void:
	policy = plan
	purse = gold


static func authored_plan(value: Variant) -> int:
	if not value is String:
		return -1
	return DataConvert.to_int(OPENING_PLANS.get(str(value), -1))


## A draft names existing faction slots. It can repeat up to the normal garrison cap.
## The purse still buys each squad, inherited survivors survive, and patrol policy wins.
static func garrison_valid(value: Variant, db: GameDB, row: Dictionary) -> bool:
	if not value is Array or db.factions == null:
		return false
	var act := DataConvert.to_int(row.get("act"), 0)
	var caps := db.rules.director.story_garrison_squads
	if act < 1 or act > caps.size():
		return false
	var roles := value as Array
	if roles.is_empty() or roles.size() > caps[act - 1]:
		return false
	var faction: Dictionary = db.factions.factions.get(
		str(row.get("faction")), db.factions.factions["barons"]
	)
	for role: Variant in roles:
		if not role is String or role not in ROLES.values():
			return false
		if not db.has_unit(StringName(str(faction.get(role, "")))):
			return false
	return true


static func _opening_plan(state: CampaignState, db: GameDB) -> int:
	var node := db.story.nodes[state.story_id]
	if node.has(AUTHORED_KEY):
		return authored_plan(node[AUTHORED_KEY])
	# The old seeded deal is unchanged for scenes that don't name their plan.
	var ordinal := 0
	for id in db.story.order:
		if id == state.story_id:
			break
		ordinal += int(db.story.is_assault(id))
	var seed_offset := state.seed_value - DataConvert.to_int(node["seed"])
	return posmod(ordinal * 5 + seed_offset, COUNT)


static func select(state: CampaignState, db: GameDB) -> int:
	var opening := _opening_plan(state, db)
	var front := state.expedition_front
	if opening < 0 or front.is_empty():
		return opening
	var previous := DataConvert.to_int(front["policy"])
	if (
		DataConvert.to_int(front["keep_hp"]) < roundi(db.siege.number("keep_hp"))
		and previous != Plan.REDOUBT
	):
		return Plan.REDOUBT
	var camp: Dictionary = front["camp"]
	if not camp.is_empty() and previous < Plan.RAID:
		for i in TARGETS.size():
			if camp.has(String(TARGETS[i])):
				return Plan.RAID + i
		return Plan.SWEEP
	var guards: Array = front["guards"]
	var act := DataConvert.to_int(db.story.nodes[state.story_id]["act"])
	if guards.size() * 2 < db.rules.director.story_garrison_squads[act - 1]:
		return Plan.BATTERY if previous != Plan.BATTERY else Plan.CROSSFIRE
	return posmod(opening + (state.day - 1) * 5, COUNT)


func install(world: SimWorld, row: Dictionary, configuration: Dictionary) -> void:
	var siege := world.siege
	var front: Dictionary = configuration.get("expedition_front", {})
	var economy := world.db.rules.economy
	if front.is_empty():
		# The basic fortress contract includes the ring and gatehouses. Pay for one
		# curtain lane, not each newer subdivision of the very same lane.
		var price := (
			economy.building_cost["castle"]
			+ economy.field_wall_cost * siege.fortress.segments.size() / siege.fortress.lane_stride
		)
		if not _pay("fortress", price):
			world.report("expedition fortress exceeds the daily budget")
			return
	else:
		CampaignFort.restore(siege, front)
		if siege.ring_turrets != null:
			siege.ring_turrets.arm(world)
		siege.keep.level = DataConvert.to_int(front["rank"])
		siege.keep.max_hp = SiegeKeep.capacity(siege.catalog, siege.keep.level)
		siege.keep.hp = DataConvert.to_int(front["keep_hp"])
		if siege.powder_hp == 0:
			world.assault_player.defender_powder = 0
		_repair(world)
	_grow_keep(world)
	_build(world)
	var authored: Array = configuration.get(GARRISON_KEY, [])
	_muster(world, row, front, authored)


func _pay(category: String, price: int) -> bool:
	if price < 1 or purse < price:
		return false
	purse -= price
	spent[category] = spent.get(category, 0) + price
	return true


func _grow_keep(world: SimWorld) -> void:
	var keep := world.siege.keep
	var economy := world.db.rules.economy
	# Do not invoke SiegeKeep.raise: its free guards and full heal are defensive perks.
	while keep.level < world.db.rules.director.expedition_rank[policy]:
		if not _pay(
			"keep", economy.building_cost["castle"] + keep.level * economy.castle_price_step
		):
			break
		keep.level += 1
		var capacity := SiegeKeep.capacity(world.db.siege, keep.level)
		keep.hp += capacity - keep.max_hp
		keep.max_hp = capacity


func _repair(world: SimWorld) -> void:
	var economy := world.db.rules.economy
	var left := world.db.rules.director.expedition_repairs[policy]
	for piece in world.siege.fortress.segments:
		if left <= 0:
			break
		if piece.hp < piece.max_hp and _pay("repair", CampaignFort.repair_price(economy, piece)):
			piece.repair(economy.repair_amount)
			left -= 1


func _lane(wall: SiegeFortress, i: int) -> int:
	# Two gates; a preferred wing concentrates both the initial works and the wall posts.
	var wing := i % 2
	if policy in [Plan.NORTH, Plan.RAID]:
		wing = int(i % 3 == 2)
	elif policy in [Plan.SOUTH, Plan.SWEEP]:
		wing = int(i % 3 != 2)
	var sign_y := 1 if wing == 0 else -1
	var offset := [0, 1, -1, 2, -2, -3, 3]
	var direction: int = offset[(i / 2) % offset.size()]
	return clampi(
		wall.gates[wing].index + sign_y * direction * wall.lane_stride, 0, wall.segments.size() - 1
	)


func _build(world: SimWorld) -> void:
	var siege := world.siege
	var towers := BATTERIES[policy].split(" ")
	if policy == Plan.MARSH and world.db.legacy_frost:
		towers[0] = String(SiegeCatalog.RETIRED_FROST_TOWER)
	var rules := world.db.rules.director
	var obstacle := StringName(OBSTACLES[policy])
	for i in siege.fortress.segments.size():
		var lane := _lane(siege.fortress, i)
		if siege.towers.size() < rules.expedition_towers[policy]:
			var kind := StringName(towers[siege.towers.size() % towers.size()])
			var price := siege.catalog.towers[kind].cost
			var count := siege.towers.size()
			if price <= purse:
				siege.build_tower(lane, kind)
				if siege.towers.size() > count:
					_pay("towers", price)
		if siege.traps.size() < rules.expedition_traps[policy] and not siege.traps.has(lane):
			var price := siege.catalog.traps[obstacle].cost
			if price <= purse:
				siege.build_trap(lane, obstacle)
				if siege.traps.has(lane):
					_pay("traps", price)


func _muster(world: SimWorld, row: Dictionary, front: Dictionary, authored: Array) -> void:
	var faction: Dictionary = world.db.factions.factions.get(
		str(row.get("faction")), world.db.factions.factions["barons"]
	)
	var rules := world.db.rules.director
	var cap := rules.story_garrison_squads[DataConvert.to_int(row["act"]) - 1]
	var guards: Array = front.get("guards", [])
	var draft: String = DRAFT[policy]
	for i in cap:
		var kind: StringName
		var fit := -1
		if i < guards.size():
			var guard: Dictionary = guards[i]
			kind = StringName(str(guard["kind"]))
			fit = DataConvert.to_int(guard["fit"])
		else:
			var role := (
				str(authored[i % authored.size()])
				if not authored.is_empty()
				else str(ROLES[draft[i % draft.length()]])
			)
			if i < rules.expedition_sortie[policy]:
				role = "flank" if policy != Plan.BREAKOUT or i % 2 == 0 else "line"
			kind = StringName(str(faction[role]))
			if not _pay("army", world.db.get_unit(kind).cost_gold):
				continue
		if fit < 0 and world.opening != null and world.opening.defer_garrison(i, cap, kind):
			continue
		place(world, i, kind, fit)


func place(world: SimWorld, i: int, kind: StringName, fit: int = -1) -> void:
	var wall := world.siege.fortress
	var lane := _lane(wall, i)
	var section := wall.segments[lane]
	var at := wall.face(section, 0, STEP * (1 + (i / 8)))
	var patrol := patrols.size() < world.db.rules.director.expedition_sortie[policy]
	if patrol:
		var gate := wall.gates[patrols.size() % 2]
		at = wall.face(gate, 1, STEP * (2 + patrols.size() / 2))
		# Raid and Sweep start outside the curtain on opposite flanks. Breakout
		# keeps both gate roads and sends a mixed column through the front.
		if policy != Plan.BREAKOUT:
			var edge := STEP * (1 + patrols.size() % 2)
			at.y = (
				wall.bounds.position.y + edge if policy == Plan.RAID else wall.bounds.end.y - edge
			)
	elif i == 0 or (policy in [Plan.RESERVE, Plan.REDOUBT] and i % 2 == 0):
		at = world.siege.keep.point + Vector2(STEP * (1 + i / 8), STEP * (i % 8 - 3) * 0.5)
	var squad := world.spawn_squad(kind, 0, at, Vector2.RIGHT, fit)
	enlisted[squad.id] = true
	if patrol:
		patrols.append(squad.id)
		squad.stance = SimSquad.Stance.AGGRESSIVE
		return
	squad.stance = SimSquad.Stance.HOLD_GROUND
	if squad.def.is_ranged() and not squad.def.flyer:
		var plan := WallPlaces.plan(world, squad, lane)
		if not plan.is_empty() and world.siege.mount(world, squad, wall.segments[plan[0]], 0, plan):
			return
	DefenderGround.place(world, squad, at)


func update(world: SimWorld) -> void:
	if patrols.is_empty() or world.tick % world.db.rules.troops.response_ticks != 0:
		return
	for id in patrols:
		var squad := world.get_squad(id)
		if squad == null or not squad.is_alive() or squad.routed:
			continue
		var target := _target(world, squad)
		if target == null:
			continue
		var task: SiegeTask = world.siege.tasks.get(id)
		if task != null and task.target == target.id:
			continue
		squad.finish_order()
		world.siege.tasks[id] = SiegeTask.new(SiegeCommand.Action.ATTACK_ENGINE, target.id)


func _target(world: SimWorld, squad: SimSquad) -> SiegeMachine:
	var preferred := TARGETS[policy - Plan.RAID]
	var closest: SiegeMachine
	var distance := INF
	for machine in world.siege.machines:
		if not machine.active() or machine.expedition_work.is_empty():
			continue
		if machine.expedition_work == preferred:
			return machine
		var square := machine.pos.distance_squared_to(squad.anchor)
		if square < distance:
			closest = machine
			distance = square
	if closest != null:
		return closest
	for engine in world.siege.machines:
		if not engine.active():
			continue
		var square := engine.pos.distance_squared_to(squad.anchor)
		if square < distance:
			closest = engine
			distance = square
	return closest
