# gdlint: disable=max-file-lines
class_name SiegeSession
extends RefCounted
## Experimental owner ABI v25. Never switch solvers after tick one.
enum Command {
	OPEN = 1,
	CLOSE,
	RAISE,
	LOWER,
	FREE_FIRE,
	HOLD_FIRE,
	TOGGLE_REPAIR,
	MARCH_KEEP,
	MOVE,
	ATTACK,
	ATTACK_MOVE,
	RETREAT,
	VOLLEY,
	HIRE,
	ADVANCE_ENGINE,
	HOLD_ENGINE,
	BUY_ENGINE,
	BUILD_CAMP,
	MOUNT,
	LINE_MOVE,
	LINE_ATTACK,
	SELECT_TARGET,
	SET_RANKS,
	LINE_RETREAT,
	SET_STANCE,
	NEXT_LINE,
	NEXT_ASSAULT,
	NEXT_RETREAT,
	NEXT_TARGET,
	SQUAD_BATCH,
	HERO_RALLY,
	FIRE_GROUP,
	SORTIE_PLAN,
	DRAW_FRONT,
	DEFENDER_ENGINE,
	TURN_BATTERY,
	LIGHT_TAR
}

const ENGINES: Array[StringName] = [&"ram", &"bombard", &"catapult", &"ladder"]
const MAX_UNITS: int = 16000  # NativeSiegeSession MAX_ACTORS
const VERSION: int = 101
const Roster = preload("res://src/sim/siege/siege_session_roster.gd")
const Defense = preload("res://src/sim/siege/siege_session_defense.gd")
const Campaign = preload("res://src/sim/siege/siege_session_campaign.gd")
const Magic = preload("res://src/sim/siege/siege_session_magic.gd")
const Care = preload("res://src/sim/siege/siege_session_morale.gd")
const Water = preload("res://src/sim/siege/siege_session_water.gd")
const Garrison = preload("res://src/sim/siege/siege_session_garrison.gd")
const Ring = preload("res://src/sim/siege/siege_session_ring.gd")
const Towers = preload("res://src/sim/siege/siege_session_towers.gd")
const Field = preload("res://src/sim/siege/siege_session_field.gd")
const ADMITTED: Array[StringName] = [
	&"pavise",
	&"sapper",
	&"harpy",
	&"scout_rider",
	&"gendarme",
	&"winged_hussar",
	&"dragoon",
	&"reiter",
	&"militia",
	&"swordsman",
	&"pikeman",
	&"halberdier",
	&"archer",
	&"crossbowman",
	&"arquebusier",
	&"rondashier",
	&"greatsword",
	&"swordmaster",
	&"spearman",
	&"billman",
	&"guard_pike",
	&"slinger",
	&"musketeer",
	&"routier",
	&"hobelar",
	&"longbowman",
	&"gallowglass",
	&"arbalester",
	&"stradiot",
	&"landsknecht",
	&"janissary",
	&"cuirassier",
	&"wight",
	&"saboteur",
	&"grenadier"
]
# Bits 0–10 are BattleEvents::Tags; 11–17 encode specialty tags, not the internal mask.
const TAGS: Array[StringName] = [
	&"shield",
	&"armored",
	&"cavalry",
	&"infantry",
	&"polearm",
	&"brace",
	&"gunpowder",
	&"elite",
	&"undead",
	&"flyer",
	&"ranged",
	&"sapper",
	&"fast",
	&"wild",
	&"saboteur",
	&"burrower",
	&"fear",
	&"grenade"
]

var _native: Object
var _generation: int
var _tick: int = 0
var _types: Array[StringName] = []
var _quotes: Dictionary[StringName, int] = {}
var _raid_specialists := 0


static func _definition(
	squad: SimSquad, db: GameDB, war_officer := false, marshal := false
) -> PackedFloat64Array:
	var d := squad.def
	if war_officer and (d.id != &"war_captain" or squad.team != 1):
		return PackedFloat64Array()
	if marshal and (d.id not in [&"imperial_marshal", &"baron_general"] or squad.team != 1):
		return PackedFloat64Array()
	var beast := squad.team == 1 and d.id in [&"troll", &"hill_giant", &"wyvern"]
	var table := db.rules.economy.kill_bounty
	var bounty := 0 if table.is_empty() else table[clampi(d.tier - 1, 0, table.size() - 1)]
	var crystals := db.rules.doctrine.mage_crystals if d.has_tag(&"mage") else 0
	if d.flyer:
		crystals = maxi(crystals, db.rules.doctrine.flyer_crystals)
	var tags := 0
	for tag: StringName in d.tags:
		if (
			d.id in [&"standard", &"medic", &"drummer"]
			and tag in [&"healer", &"banner", &"drum", &"specialist"]
		):
			continue
		if d.id == &"shield_captain" and tag in [&"captain", &"bulwark", &"enemy_only"]:
			continue
		if (
			war_officer
			and d.id == &"war_captain"
			and tag in [&"captain", &"warcry", &"enemy_only", &"fear"]
		):
			# FEAR is a living officer's aura only after the independent roll is checked.
			continue
		if d.id == &"drill_captain" and tag in [&"captain", &"drill", &"enemy_only"]:
			continue
		if tag == &"mercenary":
			continue  # Town.configure_work: when a hired company has had enough
		if d.id == &"pavise" and tag == &"pavise":
			continue
		if d.id == &"risen" and tag in [&"raised", &"enemy_only"]:
			continue
		if d.id in Roster.GUARDS and tag == &"enemy_only":
			continue
		if d.id in [&"sapper", &"goblin_sapper", &"grenadier"] and tag == &"specialist":
			continue
		if d.id == &"necromancer" and tag in [&"necromancer", &"mage", &"magic_curse"]:
			continue
		if d.id == &"orc_raider" and tag == &"orc":
			continue
		if d.id == &"refugees" and squad.team == 0 and tag in [&"civilian", &"enemy_only"]:
			continue
		if marshal and Defense.Baron.leader_tag(d.id, tag):
			continue
		if d.id == &"captain" and tag in [&"hero", &"hero_rally", &"champion"]:
			continue
		if beast and tag == &"enemy_only":
			continue
		if d.id == &"harpy" and tag in [&"wild", &"enemy_only"]:
			continue
		if d.id in Magic.ROLES and tag in Magic.TRAITS:
			continue
		var index := TAGS.find(tag)
		if index == -1:
			return PackedFloat64Array()
		tags |= 1 << index
	for tag: StringName in d.bonus_vs:
		if (
			tag
			not in [
				&"armored",
				&"polearm",
				&"cavalry",
				&"specialist",
				&"flyer",
				&"mage",
				&"undead",
				&"infantry",
				&"ranged"
			]
		):
			return PackedFloat64Array()
	if (
		not beast
		and (
			(d.flyer and d.id != &"harpy")
			or (d.charge_bonus != 0 and not d.has_tag(&"cavalry") and not war_officer)
		)
	):
		return PackedFloat64Array()
	return PackedFloat64Array(
		[
			squad.team,
			squad.members[0].max_hp,
			d.armor,
			d.radius,
			d.sight_range,
			d.attack_interval_ticks,
			d.damage,
			d.melee_damage,
			d.projectile,
			d.crit_chance,
			d.armor_pierce,
			d.crit_mult,
			d.spread,
			d.projectile_speed,
			d.attack_range,
			tags,
			squad.projectile_damage_factor,
			squad.drill.guard_percent if squad.drill else 0,
			d.bonus_vs.get(&"armored", 1.0),
			d.bonus_vs.get(&"polearm", 1.0),
			d.speed,
			squad.pace(),
			squad.spacing(),
			maxi(1, d.ranks),
			d.squad_size,
			d.bonus_vs.get(&"flyer", 1.0),
			d.bonus_vs.get(&"cavalry", 1.0),
			d.bonus_vs.get(&"infantry", 1.0),
			d.bonus_vs.get(&"ranged", 1.0),
			0.0 if war_officer else d.charge_bonus,
			bounty,
			crystals
		]
	)


## Closed input language; never serialize arbitrary running worlds as a fresh one.
static func _deployment(world: SimWorld, spawns: Array) -> Array:
	if spawns.is_empty() or spawns.size() > MAX_UNITS:
		return []
	var definitions := PackedFloat64Array()
	var indexes := {}
	var actors := PackedFloat64Array()
	for raw: Variant in spawns:
		if not raw is Array or (raw as Array).size() not in [3, 4]:
			return []
		var row: Array = raw
		if (
			not row[0] is StringName
			or not row[1] is int
			or not row[2] is Vector2
			or (
				row[0] not in ADMITTED
				and not (row[0] == &"imperial_guard" and row[1] == 0)
				and not (
					row[0] in [&"necromancer", &"tunneler"]
					and row[1] == 1
					and world.front != null
					and world.front.terrain == "plain"
					and world.front.layout == "plain"
					and world.siege.fortress.ring == null
				)
				and row[0] not in Care.ROLES.slice(1)
				and row[0] not in Magic.ROLES.slice(1)
			)
			or row[1] not in [0, 1]
		):
			return []
		var count: Variant = row[3] if row.size() == 4 else 1
		if not count is int or count < 1 or count > 128:
			return []
		var pos: Vector2 = row[2]
		if not pos.is_finite() or not world.bounds.has_point(pos):
			return []
		var key := "%s:%d" % [row[0], row[1]]
		if not indexes.has(key):
			var facing := Vector2.RIGHT if row[1] == 0 else Vector2.LEFT
			var squad := world.spawn_squad(row[0] as StringName, row[1] as int, pos, facing, 1)
			if squad == null or squad.members.is_empty():
				return []
			var definition := _definition(squad, world.db)
			if definition.is_empty():
				return []
			indexes[key] = indexes.size()
			definitions.append_array(definition)
		actors.append_array(PackedFloat64Array([indexes[key], pos.x, pos.y, count]))
	if indexes.has("necromancer:1"):
		# Template only: Battlefront chooses whether and when to raise a body.
		var risen := world.spawn_squad(&"risen", 1, Vector2(1550, 300), Vector2.LEFT, 1)
		var extra := _definition(risen, world.db)
		if extra.is_empty():
			return []
		definitions.append_array(extra)
	return [definitions, actors, indexes]


static func _expedition(
	world: SimWorld, roster: Array, works: Dictionary, shop: StoryAssault
) -> PackedFloat64Array:
	if not works.has("expedition"):
		return PackedFloat64Array([0])
	var setup: Variant = works.expedition
	if (
		not setup is Dictionary
		or world.siege.fortress.west_field
		or world.water != null
		or world.front != null
	):
		return PackedFloat64Array()
	var config: Dictionary = setup
	if not Campaign.valid_offers(world, config, ADMITTED):
		return PackedFloat64Array()
	var camp := StoryAssault.camp_area(world.siege.fortress)
	var court := world.siege.fortress.courtyard_bounds()
	var rules := world.db.rules.camp
	var packet := PackedFloat64Array(
		[
			1,
			config.gold,
			config.room,
			StoryAssault.STEP,
			camp.position.x,
			camp.position.y,
			camp.size.x,
			camp.size.y,
			court.position.x,
			court.position.y,
			court.size.x,
			court.size.y,
			rules.infirmary_ticks,
			rules.field_defense_radius,
			rules.field_defense_squads
		]
	)
	if not Campaign.pack_offers(world, roster, config, packet, shop):
		return PackedFloat64Array()
	var wall := world.siege.fortress
	var face := wall.face(wall.segments[wall.gate_index], 1, StoryAssault.CAMP_X)
	packet.append(StoryAssault.REACH_MARGIN)
	for kind in ENGINES:
		var price: int = world.db.rules.director.engine_cost.get(String(kind), 0)
		var model := SiegeMachine.new(0, world.siege.catalog.machines[kind], wall.gate_index, face)
		packet.append(price)
		Towers.append_machine(model, packet)
	var patrols: Array = config.get("patrols", [])
	for id: Variant in patrols:
		if not id is int or id < 1 or id > MAX_UNITS:
			return PackedFloat64Array()
		packet.append(id as int)
	packet.append(world.db.siege.number("melee_engine_damage"))
	packet.append(world.db.rules.troops.response_ticks)
	packet.append(patrols.size())
	return Campaign.encode_camp(world, config, packet, shop)


static func _open() -> Object:
	SiegeRefusal.clear()
	if SiegeRefusal.hit(not NativeBridge.enabled, "admission: native code disabled"):
		return null
	if SiegeRefusal.hit(not NativeBridge.available(), "admission: native library unavailable"):
		return null
	if SiegeRefusal.hit(
		not ClassDB.class_exists(&"NativeSiegeSession"), "admission: native siege owner unavailable"
	):
		return null
	var kernel: Object = ClassDB.instantiate(&"NativeSiegeSession")
	if SiegeRefusal.hit(
		kernel == null or not kernel.has_method(&"owner_version"),
		"admission: native siege owner has no version"
	):
		return null
	var version: Variant = kernel.call(&"owner_version")
	if version != VERSION:
		SiegeRefusal.no("admission: native owner version %s, expected %d" % [version, VERSION])
		return null
	return kernel


## Only accepts the fresh world created by BattleSetup before its first step.
## On success the setup is no longer a solver. No SimWorld is retained.
static func start_expedition(
	source: SimWorld, generation: int, vest_authorized := false
) -> SiegeSession:
	var kernel := _open()
	if kernel == null:
		return null
	var works := Campaign.configuration(source)
	if SiegeRefusal.hit(works.is_empty(), "the expedition's rules (Campaign.configuration)"):
		return null
	var templates := Ring.fresh(source.db, source.rng_seed, source.army_balance, works)
	if SiegeRefusal.hit(templates == null, "the enemy castle"):
		return null
	templates.siege_tuning = source.siege_tuning
	templates.castle_balance = source.castle_balance
	var captured := Roster.capture(source, templates, vest_authorized)
	if SiegeRefusal.hit(captured.is_empty(), "the expedition's roster"):
		return null
	return _launch(kernel, templates, generation, source.siege.assault_end, works, captured, source)


static func start_defense(source: SimWorld, generation: int) -> SiegeSession:
	return _begin_defense(source, generation, false)


static func _begin_defense(source: SimWorld, generation: int, ordinary_trial: bool) -> SiegeSession:
	var kernel := _open()
	if kernel == null:
		return null
	# A battle written out by the author brings its own terms, the first day's included.
	var written := source != null and source.siege != null and source.siege.scripted != null
	var works := Defense.configuration(source, ordinary_trial or written)
	if SiegeRefusal.hit(works.is_empty(), "the day's rules (Defense.configuration)"):
		return null
	var templates := Ring.fresh(source.db, source.rng_seed, source.army_balance, works)
	if SiegeRefusal.hit(templates == null, "the castle"):
		return null
	templates.attacker_controlled = false
	templates.siege_tuning = source.siege_tuning
	templates.castle_balance = source.castle_balance
	# The bow school's tower reload goes to the core in the towers' packet (Towers._batteries).
	templates.siege.tower_rate = source.siege.tower_rate
	var captured := Roster.capture(source, templates)
	if SiegeRefusal.hit(captured.is_empty(), "the garrison's roster"):
		return null
	var extra := preload("res://src/sim/siege/siege_session_director.gd").roster(
		source, templates, captured.roster as Array
	)
	if SiegeRefusal.hit(extra.is_empty(), "the attackers' roster"):
		return null
	captured["wave_templates"] = extra
	var s := _launch(
		kernel, templates, generation, source.siege.assault_end, works, captured, source
	)
	var Raid := preload("res://src/sim/siege/siege_session_raid_hire.gd")
	var Castle := preload("res://src/sim/siege/siege_session_castle.gd")
	var Written := preload("res://src/sim/siege/siege_session_script.gd")
	if (
		s == null
		or SiegeRefusal.hit(
			not Raid.configure(s, source, templates, captured.roster as Array), "companies for hire"
		)
		or SiegeRefusal.hit(
			not preload("res://src/sim/siege/siege_session_keep.gd").configure(
				kernel, generation, source, s._types
			),
			"admission: keep defense or relief"
		)
		or SiegeRefusal.hit(
			not Castle.configure(s, source, templates, captured.roster as Array), "castle events"
		)
		or SiegeRefusal.hit(
			not preload("res://src/sim/siege/siege_session_escort.gd").configure(
				kernel, generation, source
			),
			"admission: escort opening"
		)
		or SiegeRefusal.hit(
			not Written.configure(s, source, templates, captured.roster as Array),
			"the written battle"
		)
		or SiegeRefusal.hit(
			not preload("res://src/sim/siege/siege_session_sides.gd").configure(
				kernel, generation, source
			),
			"admission: side fronts"
		)
		or SiegeRefusal.hit(
			not Defense.Town.configure_work(kernel, generation, source), "the town at work"
		)
		or SiegeRefusal.hit(
			not Raid.configure_specialist(s, source, templates), "medic for the night raid"
		)
	):
		return null
	# A restored raid goes through this same setup before its first replayed tick.
	if (
		not s._quotes.is_empty()
		or source.siege.castle_events != null
		or source.siege.scripted != null
	):
		var factors := Care.raid_matchups(
			templates, s._types, s._quotes, source.siege.scripted != null, s._raid_specialists
		)
		if (
			factors.is_empty()
			or not kernel.has_method(&"raid_matchups")
			or not kernel.call(&"raid_matchups", generation, factors)
		):
			SiegeRefusal.no("admission: raid matchups")
			return null
	return s


static func start(
	db: GameDB,
	seed_value: int,
	generation: int,
	spawns: Array,
	duration: int,
	balanced := false,
	works: Dictionary = {}
) -> SiegeSession:
	var kernel := _open()
	if kernel == null:
		return null
	var world := Ring.fresh(db, seed_value, balanced, works)
	if world == null or not Water.install(world, works):
		return null
	var roster := _deployment(world, spawns)
	if roster.is_empty():
		return null
	return _launch(
		kernel, world, generation, duration, works, {"spawns": spawns, "roster": roster}, world
	)


static func _launch(
	kernel: Object,
	world: SimWorld,
	generation: int,
	duration: int,
	works: Dictionary,
	captured: Dictionary,
	source: SimWorld
) -> SiegeSession:
	var spawns: Array = captured.spawns
	var roster: Array = captured.roster
	var initial: PackedFloat64Array = captured.get("initial", PackedFloat64Array())
	var db := world.db
	var shop := source.assault_player if not initial.is_empty() else null
	var campaign := _expedition(world, roster, works, shop)
	if SiegeRefusal.hit(campaign.is_empty(), "the campaign's packet (_expedition)"):
		return null
	var parameters := preload("res://src/sim/siege/siege_session_rules.gd").encode(source)
	for formation in FormationDef.IDS.size():
		var def := db.formations[formation]
		parameters.append_array(PackedFloat64Array([def.spacing, def.speed, def.projectile_damage]))
	parameters.append(db.rules.troops.loose_resolve_penalty)
	if source.siege.fortress.west_field:
		var archer := db.get_unit(CornerWatch.SHOOTER)
		var origin := SimSquad.new(-1, 0, archer, Vector2.ZERO, Vector2.RIGHT)
		origin.members.append(SimUnit.new(-1, archer, 0, Vector2.ZERO))
		origin.refresh_formation()
		var definitions: PackedFloat64Array = roster[0]
		var window := _definition(origin, db)
		if window.is_empty():
			return null
		definitions.append_array(window)
		roster[0] = definitions
		for key: String in ["corner_archers", "corner_archer_height", "corner_window_reach"]:
			parameters.append(db.siege.number(key))
	var powder: Variant = works.get("powder", -1)
	if not powder is int or powder < -1 or powder > 100000:
		SiegeRefusal.no("admission: starting powder out of range (%s)" % [powder])
		return null
	var combat := db.rules.combat
	var tactics := db.rules.tactics
	parameters.append_array(
		PackedFloat64Array(
			[
				combat.charge_shock,
				combat.charge_shock_cap,
				combat.mounted_guard_factor,
				combat.cavalry_missile_factor,
				db.siege.number("rider_wall_strike_damage"),
				tactics.recharge_min_bonus,
				tactics.recharge_after_ticks,
				tactics.recharge_ticks,
				tactics.recharge_distance,
				tactics.pike_avoid,
				powder,
				db.rules.economy.powder_per_shot,
				db.rules.doctrine.kill_crystal_cap
			]
		)
	)
	Water.append(source if source.commander != null else world, parameters)
	var header := PackedInt64Array(
		[
			VERSION,
			generation,
			source.rng.state,
			duration,
			roundi(db.siege.number("night_seconds") * SimWorld.TICK_RATE),
			SimSchedule.squad_think,
			SimSchedule.doze,
			int(world.army_balance) | (int(source.siege.shared_ranged_wall_slots) << 2),
			source.commander.enemy_tactics if source.commander != null else 0
		]
	)
	var sections := PackedInt64Array()
	for section in source.siege.fortress.segments:
		sections.append(section.hp)
	if source.siege.fortress.ring != null:
		for part in source.siege.fortress.ring.pieces:
			sections.append(part.hp)
	if not initial.is_empty():
		for i in sections.size():
			sections.append(source.siege.fortress.segment(i).max_hp)
	var layout := SiegeLayout.capture(source.siege)
	var spellbook := Magic.encode(world)
	var leader_chain := (
		source.commander != null
		and not source.commander.raid
		and (source.commander.hard or Defense.Hard.fits(source))
	)
	# Templates have no weather. Use the live front for first-tick omen odds.
	var dark := source.front != null and source.front.weather in ["fog", "night"]
	var guild := (
		source.assault_player == null
		and not source.attacker_controlled
		and Misfortune.has_building(source, "guild")
	)
	var omen := source.db.rules.buildings.guild_omen_factor if guild else 1.0
	var taught := DoctrineDrill.cleave(source, 0)
	var care := Care.encode(world, spawns, works, leader_chain, dark, omen, taught)
	var guards := Garrison.encode(world, spawns, works.get("garrison", []))
	var bare := source.siege.fortress.west_field or world.water != null or world.front != null
	var batteries := works.duplicate()
	batteries.erase("powder")
	batteries.erase("expedition")
	batteries.erase("ring")
	batteries.erase("act")
	batteries.erase("morale")
	batteries.erase("wounds")
	var artillery := (
		Towers.encode(world, {} if bare else batteries)
		if initial.is_empty()
		else Towers.capture(source)
	)
	if (
		SiegeRefusal.hit(guards.is_empty(), "the garrison (Garrison.encode)")
		or SiegeRefusal.hit(care.is_empty(), "the morale rules (Care.encode)")
		or SiegeRefusal.hit(spellbook.is_empty(), "the spells (Magic.encode)")
		or SiegeRefusal.hit(artillery.is_empty(), "the towers and engines (Towers)")
		or SiegeRefusal.hit(not Field.offer(kernel, source), "the field works (Field.offer)")
	):
		return null
	var access := preload("res://src/sim/siege/siege_session_access.gd").encode(source)
	var speech := preload("res://src/sim/siege/siege_session_talk.gd").encode(
		source, world if shop != null or captured.has("wave_templates") else null
	)
	var directives := Defense.encode(
		source, captured.get("wave_templates", PackedFloat64Array()) as PackedFloat64Array
	)
	var tracing := SiegeRefusal.capture_native()
	var bootstrapped: bool = kernel.call(
		&"bootstrap",
		header,
		parameters,
		layout,
		sections,
		roster[0],
		roster[1],
		artillery,
		guards,
		care,
		spellbook,
		campaign,
		access,
		initial,
		speech,
		directives
	)
	var checks := SiegeRefusal.finish_native(tracing)
	if not bootstrapped:
		var why := "native bootstrap: rejected the initial battle packet"
		SiegeRefusal.no(why if checks.is_empty() else "%s [%s]" % [why, checks])
		return null
	if (
		source.supplies != null
		and (
			source.supplies.officer_deployment_failed
			or (
				not source.supplies.officer_packet.is_empty()
				and not kernel.call(&"player_officers", generation, source.supplies.officer_packet)
			)
		)
	):
		SiegeRefusal.no("admission: player officer deployment")
		return null
	var session := SiegeSession.new()
	session._native = kernel
	session._generation = generation
	if not initial.is_empty():
		for shape in world.squads:
			session._types.append(shape.def.id)
	if shop != null:
		for kind: StringName in works.expedition.offers:
			session._quotes[kind] = shop.offers.keys().find(kind)
	return session


## Read-only admission capability. A quote index is fixed by the owner at
## bootstrap; gold, deployment room and command phase are checked separately.
func can_quote_hire(kind: StringName) -> bool:
	return DataConvert.to_int(_quotes.get(kind, -1)) >= 0


func hire(kind: StringName) -> bool:
	return _quotes.has(kind) and step(PackedInt64Array([Command.HIRE, _quotes[kind]]))


func step(commands := PackedInt64Array()) -> bool:
	if _native == null or not _native.call(&"step", _generation, _tick + 1, commands):
		return false
	_tick += 1
	return true


## After step() refused a tick with orders: back to the battle before that tick.
func undo() -> bool:
	return _native != null and DataConvert.to_bool(_native.call(&"undo", _generation))


func snapshot() -> PackedInt64Array:
	if _native == null:
		return PackedInt64Array()
	return _native.call(&"snapshot")


func frame() -> Dictionary:
	if _native == null:
		return {}
	return _native.call(&"frame")
