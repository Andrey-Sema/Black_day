class_name BattleSetup
extends RefCounted
## Reproducible battle setups shared by the sandbox, tests and the balance simulator.
## Armies are Dictionary { unit_id: number_of_squads }.

const FIELD: Rect2 = Rect2(0.0, 0.0, 3200.0, 640.0)
const FRONT_OFFSET: float = 700.0
const LINE_GAP: float = 12.0
const ROW_GAP: float = 30.0
## Length of a night raid (s): 60 before sieges were lengthened by 40%.
const RAID_SECONDS: int = 84
const PATRIARCH_BALANCE: String = "patriarch_balance_v1"
const FROST_RETIRED: String = "frost_retirement_v1"
const RANGED_BALANCE: String = "ranged_balance_v2"
const CASTLE_BALANCE: String = "castle_balance_v1"
## The author's test mode: TestCommand is accepted (SimWorld.trial).
const TRIAL: String = "trial_mode"
const TOUGHER_ENGINES: String = "enemy_engine_durability_v1"

const ARMY_BLUE: Dictionary = {
	&"pikeman": 6, &"swordsman": 4, &"rondashier": 2, &"arquebusier": 6, &"gendarme": 6
}
const ARMY_RED: Dictionary = {
	&"halberdier": 5, &"militia": 8, &"crossbowman": 5, &"archer": 4, &"scout_rider": 6
}


static func sandbox_replay(seed_value: int, has_fortress: bool) -> Replay:
	var replay := Replay.new()
	replay.rng_seed = seed_value
	replay.setup_id = "sandbox_siege" if has_fortress else "sandbox_open_field"
	var left := ARMY_BLUE.duplicate()
	if has_fortress:
		left[&"sapper"] = 3
	replay.setup = {
		"left": army_to_json(left),
		"right": army_to_json(ARMY_RED),
		"left_holds": true,
		"siege": has_fortress,
		"talk": true,
		"allied_walkaround_v1": true,
		BattleMorale.WOUNDED_ROUTES: has_fortress,
		TOUGHER_ENGINES: has_fortress,
		FieldWorks.UNIFIED_WALLS: has_fortress,
		SiegeBattle.AUTO_GUNS: has_fortress,
		SideStats.ARMY_BALANCE: true,
		SideStats.TUNING_V2: true,
		CASTLE_BALANCE: true,
		PATRIARCH_BALANCE: true,
		FROST_RETIRED: true,
		RANGED_BALANCE: true,
	}
	return replay


static func commander_replay(
	seed_value: int, difficulty: int, oaths: int, raid: bool = false
) -> Replay:
	var replay := sandbox_replay(seed_value, true)
	replay.setup_id = "commander_night" if raid else "commander_assault"
	replay.setup["right"] = {}
	replay.setup["commander"] = difficulty
	replay.setup["layout"] = "march"
	replay.setup["oaths"] = oaths
	replay.setup["raid"] = raid
	replay.setup["left"] = {
		"pikeman": 2,
		"swordsman": 2,
		"archer": 2,
		"arquebusier": 1,
		"sapper": 1,
		"standard": 1,
		"drummer": 1,
		"captain": 1,
		"medic": 1
	}
	return replay


static func endless_replay(seed_value: int, difficulty: int, oaths: int) -> Replay:
	var replay := commander_replay(seed_value, difficulty, oaths)
	replay.setup_id = "endless_siege"
	replay.setup["endless"] = true
	return replay


static func open_field(
	db: GameDB,
	rng_seed: int,
	left_army: Dictionary,
	right_army: Dictionary,
	gap: float = FIELD.size.x - 2.0 * FRONT_OFFSET,
	field: Rect2 = FIELD,
	army_balance: bool = false,
	player_attacks: bool = false,
	siege_tuning: bool = false,
) -> SimWorld:
	var world := SimWorld.new(db, rng_seed, field)
	world.army_balance = army_balance
	world.siege_tuning = siege_tuning
	world.attacker_controlled = player_attacks
	deploy(world, 0, left_army, field.get_center().x - gap * 0.5, Vector2.RIGHT)
	deploy(world, 1, right_army, field.get_center().x + gap * 0.5, Vector2.LEFT)
	world.set_team_advance(0, 1.0)
	world.set_team_advance(1, -1.0)
	return world


## Rebuilds the battle a replay was recorded in (setup = {"left", "right", "left_holds"}).
static func from_replay(db: GameDB, replay: Replay) -> SimWorld:
	# The opt-in realized descriptor must not fall through into another battle family.
	if not preload("res://src/sim/story/realized_expedition_spec.gd").route_valid(replay):
		var invalid := SimWorld.new(db, replay.rng_seed, FIELD)
		invalid.set_meta(ScriptedBattle.INVALID, "invalid realized expedition routing")
		invalid.report("invalid realized expedition routing")
		return invalid
	var world := _from_replay(db, replay)
	world.trial = DataConvert.to_bool(replay.setup.get(TRIAL))
	return world


static func _from_replay(db: GameDB, replay: Replay) -> SimWorld:
	if not DataConvert.to_bool(replay.setup.get(PATRIARCH_BALANCE)):
		db = db.for_legacy_patriarch()
	if not DataConvert.to_bool(replay.setup.get(FROST_RETIRED)):
		db = db.for_legacy_frost()
	if not DataConvert.to_bool(replay.setup.get(RANGED_BALANCE)):
		db = db.for_legacy_ranged()
	if DataConvert.to_bool(replay.setup.get("story_assault")) and db.siege != null:
		var expedition := StoryAssault.from_replay(db, replay)
		expedition.allied_walkaround = DataConvert.to_bool(replay.setup.get("allied_walkaround_v1"))
		return expedition
	var left := _army_from_json(replay.setup.get("left", {}))
	var right := _army_from_json(replay.setup.get("right", {}))
	var field := FIELD
	if DataConvert.to_bool(replay.setup.get("siege")) and db.siege != null:
		var config: Variant = replay.setup.get("campaign")
		if config is Dictionary and (config as Dictionary).get("fort") is Dictionary:
			field = CampaignFort.field_for(db, (config as Dictionary)["fort"] as Dictionary)
		elif str(replay.setup.get("layout", "")) == "march":
			field = db.siege.march_field()
	var balance := DataConvert.to_bool(replay.setup.get(SideStats.ARMY_BALANCE))
	var reverse := DataConvert.to_bool(replay.setup.get("player_assault"))
	var world := open_field(
		db,
		replay.rng_seed,
		left,
		right,
		field.size.x - 2.0 * FRONT_OFFSET,
		field,
		balance,
		balance and reverse,
		DataConvert.to_bool(replay.setup.get(SideStats.TUNING_V2))
	)
	world.castle_balance = DataConvert.to_bool(replay.setup.get(CASTLE_BALANCE))
	var holds: Variant = replay.setup.get("left_holds", false)
	if holds is bool and holds:
		world.set_team_advance(0, 0.0)
	if DataConvert.to_bool(replay.setup.get("siege")) and db.siege != null:
		var adaptive := replay.setup.has("commander")
		var stronger := DataConvert.to_bool(replay.setup.get(TOUGHER_ENGINES))
		SiegeSetup.install(world, not adaptive and not reverse, stronger and not reverse)
		world.siege.works.unified_walls = DataConvert.to_bool(
			replay.setup.get(FieldWorks.UNIFIED_WALLS)
		)
		world.siege.shared_ranged_wall_slots = DataConvert.to_bool(
			replay.setup.get(CampaignDeployment.SHARED_RANGED_SLOTS)
		)
		world.siege.auto_guns = DataConvert.to_bool(replay.setup.get(SiegeBattle.AUTO_GUNS))
		world.siege.west_support_v2 = (
			world.siege.fortress.west_field
			and DataConvert.to_bool(replay.setup.get(SiegeBattle.WEST_SUPPORT_V2))
		)
		if reverse:
			AssaultPractice.prepare(world)
		if world.castle_balance and not replay.setup.has("campaign"):
			RingTurrets.install(world.siege)
		if adaptive:
			world.morale = BattleMorale.new(
				DataConvert.to_bool(replay.setup.get(BattleMorale.WOUNDED_ROUTES))
			)
			var raw_raid: Variant = replay.setup.get("raid", false)
			var raid: bool = raw_raid if raw_raid is bool else false
			world.commander = AssaultDirector.new(
				db.rules.director,
				DataConvert.to_int(replay.setup.get("commander")),
				DataConvert.to_int(replay.setup.get("oaths")),
				raid
			)
			if DataConvert.to_bool(replay.setup.get("endless")) and db.factions != null:
				world.commander.make_endless(db.rules.economy, world.siege_tuning)
				if world.castle_balance:
					world.commander.camp.enable_castle_balance()
				world.siege.toggle_night_repair()  # paid automatic repairs are opt-in
				world.siege.incidents = SiegeIncidents.new(db.rules.events, {"friendly_only": true})
				world.front = Battlefront.new(
					db,
					{
						"faction": "barons",
						"weather": "clear",
						"terrain": "plain",
						"objective": "hold"
					},
					false
				)
				world.front.install(world)
			if world.commander.raid:
				world.siege.assault_end = RAID_SECONDS * SimWorld.TICK_RATE
			var campaign: Variant = replay.setup.get("campaign")
			if campaign is Dictionary and CampaignCodec.valid_battle(campaign as Dictionary, db):
				CampaignBattle.install(world, campaign as Dictionary)
				var mission := str((campaign as Dictionary).get("mission", ""))
				CatapultQuota.configure(world, mission)
				if DataConvert.to_bool(replay.setup.get(EnemyNecronomicon.LIMIT_V1)):
					EnemyNecronomicon.configure(world, mission)
			elif campaign is Dictionary:
				world.report("the campaign's battle was not set up: %s" % CampaignCodec.trouble)
			# Waves march in from the field edge: the clock covers that walk. The enemy marches
			# slower than its unit rows say (SideStats): the whole assault takes longer.
			var clock := (
				StoryCatalog.term(campaign as Dictionary, "clock") if campaign is Dictionary else 0
			)
			world.siege.assault_end = (
				clock * SimWorld.TICK_RATE
				if clock > 0
				else SideStats.slow_clock(
					world, world.siege.assault_end + db.rules.director.approach_ticks
				)
			)
	if world.siege != null and world.siege.ring_turrets != null:
		world.siege.ring_turrets.arm(world)
	world.allied_walkaround = DataConvert.to_bool(replay.setup.get("allied_walkaround_v1"))
	install_talk(world, replay)
	return world


## Battle chatter (0.15.0) for replays that ask for it (setup "talk"; older replays do not,
## so they replay as they were recorded). Setup "awareness" false keeps self-awareness lines
## without their effects (a scenario rule, recorded in the replay).
static func install_talk(world: SimWorld, replay: Replay) -> void:
	if not DataConvert.to_bool(replay.setup.get("talk")) or world.db.talk == null:
		return
	if not world.db.talk.errors.is_empty():
		return
	world.talk = BattleTalk.new(world.db.talk, world.db.rules.talk, replay.rng_seed)
	world.talk.awareness_effects = DataConvert.to_bool(replay.setup.get("awareness", true))


## Army as JSON-friendly data ({"pikeman": 4}), the inverse of _army_from_json().
static func army_to_json(army: Dictionary) -> Dictionary:
	var out := {}
	for unit_id: Variant in army:
		out[str(unit_id)] = DataConvert.to_int(army[unit_id])
	return out


static func _army_from_json(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		var data: Dictionary = raw
		for key: Variant in data:
			out[StringName(str(key))] = DataConvert.to_int(data[key])
	return out


## How many squads of [param unit_id] [param gold] buys (at least one; empty if unknown).
static func army_for_gold(db: GameDB, unit_id: StringName, gold: int) -> Dictionary:
	if not db.has_unit(unit_id):
		return {}
	var cost := maxi(1, db.get_unit(unit_id).cost_gold)
	return {unit_id: maxi(1, gold / cost)}


## Deploys like a field army: melee in the front line with cavalry on its flanks, shooters
## in the line behind. Lines wrap into extra rows when wider than the field.
static func deploy(
	world: SimWorld, team: int, army: Dictionary, front_x: float, facing: Vector2
) -> void:
	var ids: Array = army.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var infantry: Array[StringName] = []
	var cavalry: Array[StringName] = []
	var shooters: Array[StringName] = []
	for unit_id: StringName in ids:
		if not world.db.has_unit(unit_id):
			world.report("deploy: unknown unit id '%s' skipped" % unit_id)
			continue
		var def := SideStats.def_for(world, world.db.get_unit(unit_id), team)
		var bucket := (
			shooters if def.is_ranged() else (cavalry if def.has_tag(&"cavalry") else infantry)
		)
		for i in DataConvert.to_int(army[unit_id]):
			bucket.append(unit_id)
	var front: Array[StringName] = []
	var half := cavalry.size() / 2
	front.append_array(cavalry.slice(0, half))
	front.append_array(infantry)
	front.append_array(cavalry.slice(half))
	var depth := _place_line(world, team, front, front_x, facing)
	_place_line(world, team, shooters, front_x - facing.x * (depth + ROW_GAP), facing)


## Places squads side by side along the depth axis; returns the depth used.
static func _place_line(
	world: SimWorld, team: int, line: Array[StringName], front_x: float, facing: Vector2
) -> float:
	var rows: Array[Array] = [[]]
	var row_width := 0.0
	for unit_id in line:
		var def := SideStats.def_for(world, world.db.get_unit(unit_id), team)
		var width := _squad_width(def) + LINE_GAP
		var current: Array = rows.back()
		if row_width + width > world.bounds.size.y and not current.is_empty():
			current = []
			rows.append(current)
			row_width = 0.0
		current.append(unit_id)
		row_width += width
	var x := front_x
	var used := 0.0
	for row in rows:
		if row.is_empty():
			continue
		var total := 0.0
		var row_depth := 0.0
		for unit_id: StringName in row:
			var def := SideStats.def_for(world, world.db.get_unit(unit_id), team)
			total += _squad_width(def) + LINE_GAP
			row_depth = maxf(row_depth, float(def.ranks) * def.radius * SimSquad.SPACING_FACTOR)
		var y := world.bounds.get_center().y - (total - LINE_GAP) * 0.5
		for unit_id: StringName in row:
			var def := SideStats.def_for(world, world.db.get_unit(unit_id), team)
			var width := _squad_width(def)
			world.spawn_squad(unit_id, team, Vector2(x, y + width * 0.5), facing)
			y += width + LINE_GAP
		x -= facing.x * (row_depth + ROW_GAP)
		used += row_depth + ROW_GAP
	return used


static func _squad_width(def: UnitDef) -> float:
	var files := ceili(float(def.squad_size) / float(def.ranks))
	return float(files) * def.radius * SimSquad.SPACING_FACTOR
