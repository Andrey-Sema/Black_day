# gdlint: disable=max-file-lines
class_name CampaignBattle
extends RefCounted

enum Rating { NORMAL, GOOD, EXCELLENT }

const Realized = preload("res://src/sim/story/realized_expedition_spec.gd")
const RANSOM_LIMIT: int = 12
const MAX_RENT_KILLS: int = 600
const RATING_TITLES: Array[String] = ["Normal", "Good", "Excellent"]
const STORY_WAVES: int = 2
const MAX_WAVES: int = 6
const MAX_EXTRA_SQUADS: int = 40
const MAX_EXTRA_LADDERS: int = 10
const MIN_PRESSURE: int = StoryCatalog.MIN_BUDGET
const MIN_DEADLINE: int = StoryCatalog.MIN_SECONDS
const MAX_DEADLINE: int = StoryCatalog.MAX_SECONDS * RulesCatalog.MAX_DEADLINE_PERCENT / 100


static func scenario(state: CampaignState, db: GameDB = null) -> Replay:
	var raid := state.phase == CampaignState.Phase.RAID
	# A written battle takes its weight from its own columns (SceneCalendar.configure).
	var written := not state.calendar.is_empty()
	var keep_armor := KeepWorks.armor(state.keep_rules, state.keep) if state.keep_rules else 0
	var hard := CampaignEvents.hard(state) and not written
	var replay := BattleSetup.commander_replay(
		state.seed_value + state.day * 137 + int(raid) * 71,
		0 if written else clampi(state.difficulty + state.challenge, 0, 2),
		state.oaths | (AssaultDirector.HARD_OATHS if hard else 0),
		raid
	)
	# Rebuilding an archived campaign proposal must not add a current balance marker;
	# the canonical authored operation identity includes the whole original setup.
	if db != null and db.ranged_balance_version == GameDB.LEGACY_RANGED_BALANCE:
		replay.setup.erase(BattleSetup.RANGED_BALANCE)
	replay.setup["left"] = {}
	replay.setup[CampaignDeployment.SHARED_RANGED_SLOTS] = not state.story_assault
	replay.setup["campaign"] = {
		"day": state.day,
		"gold": state.gold,
		"assault_intel": state.assault_intel.duplicate(true),
		"powder": state.powder,
		"mana": state.mana,
		"armor": (2 if CampaignSmithy.full(state) else 0) + keep_armor,
		"fort":
		(CampaignBuildings.ready_fort(state, db) if db != null else state.fort).duplicate(true),
		"castle": state.building_count("castle"),
		"hard": hard,
		"gate_broken": state.gate_broken,
		"smithy_working": CampaignSmithy.staffed(state),
		"traitor_bonus": state.traitor_bonus,
		"sabotage": _sabotage_targets(state),
		"roster": CampaignCasualties.roster_for_battle(state, raid),
		CampaignCasualties.RAID_DUTY: raid,
		CampaignDeployment.WELL_MUSTER: not state.story_assault,
		CampaignDeployment.MANUAL_GROUND_FACING: not state.story_assault,
		"sealed_gate": state.has_trial(CampaignState.Trial.IRON_GATE),
		"buildings": state.buildings.keys(),
		"quarry_workers": Settlement.quarry_workers(state),
		"school": state.working("school"),
		"barracks_drill": state.working("barracks"),
		Tiltyard.ACTIVE: not state.story_assault and state.working(Settlement.TILTYARD),
		"hungry": state.hungry,
		"books": state.books.duplicate(true),
		"doctrine": Doctrine.battle_effects(state),
		"enemy_camp": state.enemy_camp.duplicate(true),
		"raid_room": raid_room(state) if raid else 0,
		"barn": {} if raid or SceneCalendar.errand(state) else barn_today(state),
	}
	if db != null and not state.story_assault and DataConvert.to_bool(state.fort.get("west_field")):
		replay.setup[SiegeBattle.WEST_SUPPORT_V2] = true
	var works: Dictionary = replay.setup["campaign"]
	# Preserve old replay packets when there is no independently purchased armor.
	if keep_armor > 0:
		works[BattleSupplies.KEEP_ARMOR] = keep_armor
	if state.phase == CampaignState.Phase.ASSAULT:
		if state.battle_typed_town:
			works[BattleSupplies.TYPED_STORELESS_DAY_TWO] = true
		if state.battle_staffed_gate_work:
			works[BattleSupplies.STAFFED_GATE_WORK] = true
	TownLife.project_sanctuary(state, works)
	PlayerCaptainDeployment.capture(state, works)
	BowSchool.prepare(state, db, works)
	if raid and db != null:
		works["raid_offers"] = _raid_offers(state, db)
		works["raid_kits"] = state.kits
	if state.keep_rules != null and not state.keep.is_empty():
		works["wall_guard"] = KeepWorks.wall_guard(state.keep_rules, state.keep)
		works["tower_damage"] = KeepWorks.tower_damage(state.keep_rules, state.keep)
		works["tower_reach"] = KeepWorks.tower_reach(state.keep_rules, state.keep)
	works[KeepRelief.ACTIVE] = not state.story_assault
	if not state.story_assault and state.building_count("castle") >= 1:
		works["keep_defense"] = true
	if state.progress_rules != null and "armor" in state.boons:
		var guard := StoryBoons.wall_guard(state.progress_rules, state.boons)
		works["wall_guard"] = DataConvert.to_int(works.get("wall_guard")) + guard
	if db != null and not raid and db.rules.director.siege_seconds > 0:
		works["clock"] = db.rules.director.siege_seconds
	if db != null and not state.story_id.is_empty():
		var mission := db.story.nodes[state.story_id]
		var settings: Dictionary = replay.setup["campaign"]
		var director := db.rules.director
		if not raid and not state.story_assault:
			replay.setup[EnemyNecronomicon.LIMIT_V1] = true
		var time_share := director.by_challenge(
			director.challenge_deadline_percent, state.challenge
		)
		var share := scene_share(director, state)
		StoryEnemyBudget.configure(state, db, raid, settings)
		settings["mission"] = state.story_id
		settings["opening"] = state.story_id == db.story.start
		settings["escalation"] = state.days_before
		settings["challenge"] = state.challenge
		if state.enemy_tactics and not state.story_assault:
			settings["enemy_tactics"] = state.enemy_tactics
		settings["deadline"] = DataConvert.to_int(mission["seconds"]) * time_share / 100
		settings["waves"] = director.by_challenge(director.challenge_waves, state.challenge)
		settings["extra_squads"] = (
			director.by_challenge(director.challenge_extra_squads, state.challenge) * share / 100
		)
		settings["extra_ladders"] = director.by_challenge(
			director.challenge_extra_ladders, state.challenge
		)
		settings["palette"] = mission["palette"]
		if not raid:
			for key: String in StoryCatalog.BATTLE_TERMS:
				if mission.has(key):
					settings[key] = mission[key]
			SceneCalendar.configure(state, db, settings)
			if not state.evacuation_cargo.is_empty() and settings.has(ScriptedBattle.KEY):
				settings[ScriptedBattle.KEY][StoryOperationCargo.KEY] = StoryOperationCargo.load_of(
					state.evacuation_cargo
				)
		if mission.has("faction"):
			for key: String in ["faction", "weather", "terrain", "objective", "boss"]:
				settings[key] = mission.get(key, false)
			for key: String in ["boss_id", "layout"]:
				if mission.has(key):
					settings[key] = mission[key]
		# An invalid calendar row leaves an explicit empty script, never an ordinary siege.
		if (
			not settings.has(ScriptedBattle.KEY)
			or not (settings[ScriptedBattle.KEY] as Dictionary).is_empty()
		):
			StoryOpening.configure(state, db, replay)
	if db != null and state.story_assault:
		StoryAssault.configure(state, db, replay)
	elif state.building_count("castle") >= 2:
		works[CastleEventRecord.KEY] = state.castle_event_record.write()
		works["vassal_room"] = maxi(0, state.squad_cap() - state.roster.size())
	state.ledger.stamp(replay)
	Realized.stamp(state, db, replay)
	return replay


static func scene_share(director: RulesCatalog.Director, state: CampaignState) -> int:
	if state.duration <= 1:
		return 100
	var first := director.scene_first_day_percent
	var last := director.scene_last_day_percent
	var way := float(clampi(state.day, 1, state.duration) - 1) / (state.duration - 1)
	return first + roundi((last - first) * way * way)


static func install(world: SimWorld, configuration: Dictionary) -> void:
	world.supplies = BattleSupplies.new(configuration, world.db.rules.economy, world.siege_tuning)
	ArmyGear.install(world, configuration)
	StoryOpening.install(world, configuration)
	var fort: Dictionary = configuration["fort"]
	CampaignFort.restore(world.siege, fort, world.castle_balance)
	var saved := (fort.get("buildings", []) as Array).size()
	var standing := world.siege.works.buildings.size()
	if standing != saved:
		world.report("%d of %d saved buildings were restored" % [standing, saved])
	world.siege.gate_sealed = DataConvert.to_bool(configuration.get("sealed_gate"))
	var doctrine := world.supplies.doctrine
	var guard := (
		DataConvert.to_int(configuration.get("wall_guard"))
		+ Doctrine.amount(doctrine, "wall_guard")
	)
	world.siege.wall_guard = clampi(guard, 0, 90)
	var punch := DataConvert.to_int(configuration.get("tower_damage"))
	world.siege.tower_damage = clampi(punch + Doctrine.amount(doctrine, "tower_damage"), 0, 200)
	var reach := DataConvert.to_int(configuration.get("tower_reach"))
	world.siege.tower_reach = clampi(reach + Doctrine.amount(doctrine, "tower_reach"), 0, 100)
	world.siege.tower_health = clampi(Doctrine.amount(doctrine, "tower_health"), 0, 200)
	world.siege.keep.raise(
		world,
		DataConvert.to_int(configuration.get("castle")),
		DataConvert.to_bool(configuration.get("keep_defense"))
	)
	if fort.has("keep_hp"):
		world.siege.keep.hp = clampi(
			DataConvert.to_int(fort["keep_hp"]), 1, world.siege.keep.max_hp
		)
	DoctrineDrill.fortify(world)  # after the keep's health carried from the last battle
	world.siege.incidents = SiegeIncidents.new(world.db.rules.events, configuration)
	var fate := 100
	if configuration.has("mission"):
		var level := clampi(DataConvert.to_int(configuration.get("challenge")), -1, 1) + 1
		fate = world.db.rules.events.challenge_event_percent[level]
	world.siege.incidents.traitor_frequency_percent = (
		(70 if world.castle_balance else 100) * fate / 100
	)
	world.siege.incidents.sabotage_percent = fate
	KeepRelief.install(world, configuration)
	CampaignCamp.install(world, configuration)
	world.siege.incidents.install(world)
	var has_front := (
		world.db.factions != null
		and world.db.factions.mission_valid(configuration, world.siege.catalog)
	)
	if has_front:
		world.front = Battlefront.new(world.db, configuration, world.commander.raid)
	var roster := CampaignRangedPosts.reconcile(world, configuration["roster"] as Array)
	var barracks_drill := PackedInt32Array()
	if DataConvert.to_bool(configuration.get("barracks_drill")):
		barracks_drill = BarracksDrill.select_squads(world.db, roster)
	var yard_drill := PackedInt32Array()
	if DataConvert.to_bool(configuration.get(Tiltyard.ACTIVE)):
		yard_drill = Tiltyard.training(world.db, roster)
	var wall := world.siege.fortress
	var pending: Array[int] = []
	pending.resize(wall.segments.size())
	var stride := wall.lane_stride
	var span := mini(5, wall.segments.size() / stride)
	var center := wall.segments.size() / 2 if wall.ring != null else wall.gate_index
	var first := center - (span / 2) * stride
	var next_section := first
	var auto_posts: Dictionary[int, int] = {}
	var legacy_posts: Dictionary[int, PackedInt32Array] = {}
	if wall.ring == null:
		legacy_posts = _legacy_wall_posts(world, roster)
	var posts_short := false
	var at_well := world.supplies.well_mustering and wall.ring != null
	var unposted := 0
	var well_space := CampaignDeployment.muster_clearance(world) if at_well else Rect2()
	# Without a muster, every third reserve mirrors the default archers on the west wall.
	var west_reserve := (
		wall.west_field and not at_well and (world.commander == null or not world.commander.raid)
	)
	var reserves := 0
	var west_pending: Dictionary[int, int] = {}
	for row: Dictionary in roster:
		var fit := DataConvert.to_int(row["fit"])
		if fit <= 0:
			continue
		var kind := StringName(str(row["kind"]))
		var unit_def := SideStats.def_for(world, world.db.get_unit(kind), 0)
		var post := CampaignDeployment.wall_of(row, wall, unit_def)
		var spot := CampaignDeployment.spot_of(row, wall)
		var on_wall := post >= 0 and unit_def.has_tag(&"infantry")
		on_wall = on_wall and not row.has(CampaignRangedPosts.OVERFLOW)
		if wall.ring == null and on_wall:
			var assigned: PackedInt32Array = legacy_posts.get(post, PackedInt32Array())
			on_wall = DataConvert.to_int(row["id"]) in assigned
		var section := wall.segment(post) if on_wall else wall.segments[next_section]
		var anchor := spot
		if not spot.is_finite():
			var pending_lane := section.index if wall.ring == null else next_section
			anchor = wall.face(section, 0, 104.0 + pending[pending_lane] * 118.0)
		var to_west := false
		if west_reserve and not spot.is_finite() and not on_wall:
			if not unit_def.is_ranged() and kind != &"captain":
				to_west = reserves % 3 == 1
				reserves += 1
		if to_west:
			var rear := wall.ring.rear_section_at(section.center())
			var queued: int = west_pending.get(rear.index, 0)
			anchor = wall.face(rear, 0, 104.0 + queued * 118.0)
			west_pending[rear.index] = queued + 1
		var front := CampaignDeployment.ground_facing(wall, spot, to_west, configuration)
		var squad := world.spawn_squad(kind, 0, anchor, front, fit)
		world.supplies.deployment[DataConvert.to_int(row["id"])] = squad.id
		var progress := world.db.rules.progress
		HeroProgress.configure(squad, row, progress)
		if DataConvert.to_int(row["id"]) in yard_drill:
			Tiltyard.equip(world, squad)
		if (
			not configuration.has(Tiltyard.ACTIVE)
			or str(row.get(Settlement.DRILL, "")) != Settlement.TILTYARD
		):
			Settlement.equip(world, squad, row)
		BattleSupplies.drill_garrison(world, squad)
		if DataConvert.to_int(row["id"]) in barracks_drill:
			BarracksDrill.apply(world.db.rules.buildings, squad)
		if row.has("name"):
			var grade := HeroProgress.level(DataConvert.to_int(row.get("xp")), progress) - 1
			squad.veteran_grade = mini(3, grade)
		CampaignCasualties.restore_general_health(world, squad, row)
		squad.awareness = clampi(DataConvert.to_int(row.get("aware", 0)), 0, 3)  # kept by veterans
		squad.stance = SimSquad.Stance.HOLD_GROUND
		if on_wall and CampaignDeployment.mount_post(world, squad, section, row):
			continue
		if post >= 0 and wall.ring != null:
			posts_short = true
		if at_well and not spot.is_finite():
			var muster := CampaignDeployment.well_muster(world, unposted)
			unposted += 1
			if not DefenderGround.place(world, squad, muster, well_space):
				DefenderGround.place(world, squad, anchor, well_space)
			continue
		CampaignDeployment.muster(world, squad, anchor, spot, wall.face(section, 0, 104.0))
		if spot.is_finite() or to_west:
			continue
		pending[next_section] += 1
		next_section = first + (next_section - first + stride) % (span * stride)
		if squad.def.is_ranged():
			if wall.ring == null:
				CampaignArchers.place(world, squad, section.index, legacy_posts)
			elif post < 0:
				auto_posts[squad.id] = section.index
	CampaignArchers.deploy(world, auto_posts)
	PlayerCaptainDeployment.install(world, configuration)
	if world.siege.keep.level == 2 and configuration.has(CastleEventRecord.KEY):
		var record := CastleEventRecord.read(
			configuration[CastleEventRecord.KEY], DataConvert.to_int(configuration.get("day"), 1)
		)
		if record != null:
			world.siege.castle_events = CastleSiegeEvents.new(
				record,
				DataConvert.to_int(configuration.get("day"), 1),
				DataConvert.to_int(configuration.get("vassal_room")),
				world.siege
			)
	if posts_short:
		world.siege.message("No free wall positions for this squad.")
	if has_front:
		world.front.install(world)
	var day := clampi(DataConvert.to_int(configuration.get("day"), 1), 1, CampaignState.MAX_DAYS)
	if day > 1:
		var observations := AssaultIntel.read(
			configuration.get("assault_intel"), wall.segments.size()
		)
		if not observations.lanes.is_empty():
			world.commander.intel = observations
	if not world.commander.raid:
		if configuration.has("story_budget") or configuration.has("pressure"):
			world.commander.wave_count = clampi(
				DataConvert.to_int(configuration.get("waves"), STORY_WAVES), 1, MAX_WAVES
			)
			world.commander.extra_squads = clampi(
				DataConvert.to_int(configuration.get("extra_squads"), 0), 0, MAX_EXTRA_SQUADS
			)
			world.commander.extra_ladders = clampi(
				DataConvert.to_int(configuration.get("extra_ladders"), 0), 0, MAX_EXTRA_LADDERS
			)
			world.siege.assault_end = (
				clampi(
					DataConvert.to_int(configuration.get("deadline")), MIN_DEADLINE, MAX_DEADLINE
				)
				* SimWorld.TICK_RATE
			)
		if configuration.has("wave_gap"):
			world.commander.wave_gap_ticks = (
				StoryCatalog.term(configuration, "wave_gap") * SimWorld.TICK_RATE
			)
		world.commander.purse_hidden = (
			DataConvert.to_bool(configuration.get("hidden_purse"))
			and Doctrine.amount(doctrine, "enemy_purse") == 0
		)
	if not _install_script(world, configuration):
		return
	if DataConvert.to_bool(configuration.get("hard")):
		world.commander.hard = true
		world.commander.oaths |= AssaultDirector.HARD_OATHS
	if not StoryEnemyBudget.install(world, configuration):
		_legacy_enemy_budget(world, configuration, day)
	if DataConvert.to_bool(configuration.get("opening")) and not world.commander.raid:
		world.commander.extra_squads = mini(
			world.commander.extra_squads, world.db.rules.director.opening_extra_squads
		)
	DoctrineDrill.deceive(world)


## No key means an ordinary siege. A malformed written battle is not an ordinary siege.
static func _install_script(world: SimWorld, configuration: Dictionary) -> bool:
	if not configuration.has(ScriptedBattle.KEY):
		return true
	var raw: Variant = configuration[ScriptedBattle.KEY]
	var script := ScriptedBattle.read(raw, world)
	if (
		script != null
		and not world.commander.raid
		and (
			script.cargo.is_empty()
			or StoryOperationCargo.is_mission(str(configuration.get("mission", "")))
		)
	):
		world.siege.scripted = script
		return true
	var problem := ScriptedBattle.setting_problem(raw, world.db)
	if problem.is_empty():
		problem = (
			"the script cannot run during a raid"
			if world.commander.raid
			else "the goal or exit does not fit this field"
		)
	world.report("the scripted battle was not set up: %s" % problem)
	world.set_meta(ScriptedBattle.INVALID, problem)
	world.siege.phase = SiegeBattle.Phase.FINISHED
	return false


static func _legacy_enemy_budget(world: SimWorld, configuration: Dictionary, day: int) -> void:
	var director := world.db.rules.director
	if not world.commander.raid and configuration.has("pressure"):
		var pressure := DataConvert.to_int(configuration["pressure"])
		world.commander.budget = (
			clampi(pressure, MIN_PRESSURE, director.max_pressure)
			+ director.assault_bonus_gold
			+ director.enemy_bonus_gold
		)
	if DataConvert.to_bool(configuration.get("hard")):
		world.commander.budget += world.db.rules.events.hard_enemy_gold
	var growth := director.day_budget_growth
	for previous_day in range(1, day):
		world.commander.budget += roundi(world.commander.budget * growth / 100.0)
	if world.commander.raid:
		var shares := world.db.rules.director.raid_percent
		var share := shares[clampi(world.commander.difficulty, 0, shares.size() - 1)]
		world.commander.budget = world.commander.budget * share / 100
	if DataConvert.to_bool(configuration.get("opening")) and not world.commander.raid:
		world.commander.budget = world.commander.budget * director.opening_percent / 100


static func _legacy_wall_posts(world: SimWorld, roster: Array) -> Dictionary[int, PackedInt32Array]:
	var posts: Dictionary[int, PackedInt32Array] = {}
	var taken: Dictionary[int, int] = {}
	var wall := world.siege.fortress
	for row: Dictionary in roster:
		var index := CampaignDeployment.wall_of(row, wall)
		if index < 0 or wall.segments[index].hp == 0:
			continue
		var fit := DataConvert.to_int(row["fit"])
		var count: int = taken.get(index, 0)
		if fit <= 0 or fit + count > world.siege.works.rampart_capacity(wall.segments[index]):
			continue
		var kind := StringName(str(row["kind"]))
		if CampaignDeployment.can_replay_wall_post(world, kind):
			var ids: PackedInt32Array = posts.get(index, PackedInt32Array())
			ids.append(DataConvert.to_int(row["id"]))
			posts[index] = ids
			taken[index] = count + fit
	return posts


static func begin(state: CampaignState, enemy_raid: bool) -> bool:
	if (
		state.strategic_prologue
		and StoryOperationCargo.is_mission(state.story_id)
		and state.day == state.duration
		and state.evacuation_cargo.is_empty()
	):
		return false  # final morning needs an explicit load (zero is a valid choice)
	if enemy_raid:
		if state.story_assault or state.phase != CampaignState.Phase.NIGHT or state.raided:
			return false
		state.raided = true
		state.phase = CampaignState.Phase.RAID
	else:
		if (
			state.phase != CampaignState.Phase.MORNING
			or state.fit_count() == 0
			or SceneCalendar.quiet(state)
		):
			return false
		state.phase = CampaignState.Phase.ASSAULT
		if not state.story_assault:
			state.fort_plan = CampaignFort.plan_of(state.fort)
	state.battle_sanctuary = TownLife.sanctuary(state)
	# New preparations select the complete town contract even with no purchased
	# armor or gear. An archived active fight is decoded, not begun again.
	state.battle_typed_town = (
		not enemy_raid
		and not state.story_assault
		and state.day == 2
		and state.building_count("warehouse") == 0
	)
	# Mark only a newly begun defense with both sites and a real forge crew.
	# Active saves and archived replays never acquire the new flag retroactively.
	state.battle_staffed_gate_work = (
		not enemy_raid and not state.battle_typed_town and CampaignSmithy.staffed(state)
	)
	return true


static func raid_due(state: CampaignState) -> bool:
	return not state.story_assault and defense_raid_due(state)


static func defense_raid_due(state: CampaignState) -> bool:
	if state.raided or state.day >= state.duration or not state.calendar.is_empty():
		return false
	# Even nights bring a raid; the oath brings one every night.
	return (state.oaths & AssaultDirector.Oath.NIGHT_RAIDS) != 0 or state.day % 2 == 0


static func barn_today(state: CampaignState) -> Dictionary:
	var rules := state.event_rules
	if rules == null or state.barn_found:
		return {}
	if posmod(hash([state.seed_value, state.day, "barn"]), 10000) >= rules.barn_chance:
		return {}
	var spread := rules.barn_gold_max - rules.barn_gold_min + 1
	return {
		"gold": rules.barn_gold_min + posmod(hash([state.seed_value, state.day, "purse"]), spread),
		"bandits":
		posmod(hash([state.seed_value, state.day, "bandits"]), 10000) < rules.barn_bandit_chance,
	}


static func raid_room(state: CampaignState) -> int:
	return clampi(state.squad_cap() - state.roster.size(), 0, state.economy.raid_hires)


## A live raid carries the campaign's eligible hires and both prices into deterministic replays.
static func _raid_offers(state: CampaignState, db: GameDB) -> Dictionary:
	var offers: Dictionary = {}
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if (
			not def.is_player_offer()
			or def.has_tag(&"mercenary")
			or not raid_refusal(state, def).is_empty()
		):
			continue
		offers[String(id)] = [
			state.hire_price(def, false),
			state.hire_price(def) if TownLife.uses_kit(state, def) else -1
		]
	return offers


static func raid_refusal(state: CampaignState, def: UnitDef) -> String:
	var lock := CampaignEvents.hire_lock(state, def)
	if not lock.is_empty():
		return lock
	if state.has_trial(CampaignState.Trial.ARCHERS_ONLY) and not def.is_ranged():
		return "Challenge: only shooters may be hired."
	return ""


## Raid hires pay immediately from starting gold. Their survivors join the roster.
static func _enlist_raid_hires(state: CampaignState, world: SimWorld) -> void:
	var supplies := world.supplies
	for i in supplies.raid_squads.size():
		var kind := StringName(supplies.raid_kinds[i])
		if not world.db.has_unit(kind):
			continue
		var price := supplies.raid_prices[i]
		if price > state.gold:
			continue
		state.pay("hire", price)
		supplies.deployment[state.next_id] = supplies.raid_squads[i]
		state.reinforce(world.db.get_unit(kind))
	state.kits = maxi(0, state.kits - supplies.raid_kits_used)


static func settle(state: CampaignState, world: SimWorld, owner_receipt := false) -> bool:
	if state.phase not in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]:
		return false
	if world.has_meta(ScriptedBattle.INVALID):
		return false  # bad mission data is not a campaign result
	if SceneCalendar.terms(state, state.day).has(ScriptedBattle.EXACT_KEY) and not owner_receipt:
		return false  # no GDS fallback can truthfully deploy or settle the exact army
	if (
		world.get_winner() == SimWorld.NO_WINNER
		or not PlayerCaptainDeployment.settle(state, world, owner_receipt)
	):
		return false
	if state.story_assault:
		return StoryAssault.settle(state, world)
	var raid := state.phase == CampaignState.Phase.RAID
	if state.drill:
		SceneCalendar.settle_drill(state, world.get_winner() == 0)
		return true
	if world.get_winner() != 0:
		state.phase = CampaignState.Phase.DEFEAT
		var script := world.siege.scripted
		if world.player_captain_fell:
			state.summary = "The General fell. Load a checkpoint to retry."
		elif (
			state.story_id == StoryCatalog.SECOND_WOYENS
			and script != null
			and not script.exact_plan.is_empty()
			and script.plan_paid < script.gold
			and world.siege.keep.hp > 0
			and world.tick >= world.siege.assault_end
		):
			state.summary = "The full army had not arrived before the siege ended. Retry the battle."
		elif script != null and script.goal != ScriptedBattle.Goal.STAND:
			state.summary = script.failure()
		else:
			state.summary = "The keep fell. Load a checkpoint to retry."
		return true
	var task := world.siege.scripted
	if task != null and task.goal != ScriptedBattle.Goal.STAND:
		SceneCalendar.settle_errand(state)
		return true
	state.phase = CampaignState.Phase.NIGHT
	if task != null:
		state.scene_end = task.ending()
	if not raid and state.day < state.duration:
		state.assault_intel = AssaultIntel.observe(world, state.fort).write()
	state.fort = CampaignFort.snapshot(world.siege)
	state.fort["keep_hp"] = DoctrineDrill.plain_keep_hp(world)
	CampaignBuildings.carry_damage(state, world.siege)
	_carry_incidents(state, world.siege.incidents)
	if not raid and state.day < state.duration:
		state.masons_due = SiegeIncidents.roll(world, world.db.rules.events.mason_chance)
	var sample := PowderForecast.measure(world)
	if raid:
		state.powder_raid_sample = sample
	else:
		state.powder_assault_sample = sample
	state.powder = world.supplies.powder
	state.mana = world.supplies.mana
	if not raid:
		StoryOpening.finish(state, world)
	if world.supplies.warehouse_lost:
		state.buildings.erase("warehouse")
		state.powder = mini(state.powder, state.powder_cap())
	var economy := state.economy
	var loot := world.supplies.salvage(state, raid, world.db.story)
	var prisoners := _prisoners(world)
	state.prisoners = mini(RANSOM_LIMIT, state.prisoners + prisoners)
	var recovered_gold := 0
	if world.siege.castle_events != null:
		recovered_gold = world.siege.castle_events.settle(state, world)
	_enlist_raid_hires(state, world)
	var squads_before := state.roster.size()
	var rescued := CampaignCasualties.update_after_battle(state, world)
	var grade := rating(economy, squads_before - state.roster.size())
	var base := economy.raid_reward if raid else economy.assault_reward
	var amount := (base + loot) * reward_percent(economy, grade) / 100
	amount = amount * StoryBoons.reward_percent(world.db.rules.progress, state.boons) / 100
	amount += amount * Doctrine.value(state, "reward_percent") / 100
	amount += world.supplies.found_gold + world.supplies.kill_bonus()
	if world.castle_balance:
		amount += CampaignRating.gold(grade)
	var reward := state.earn("raid" if raid else "assault", amount)
	reward += recovered_gold + CampaignCamp.settle(state, world)
	if world.supplies.shooter_gold > 0:
		reward += state.earn(
			"school_raid" if raid else "school_assault", world.supplies.shooter_gold
		)
	var rent_gold := rent(state, world.supplies.kills, world.siege_tuning)
	if rent_gold > 0:
		reward += state.earn("rent", rent_gold)
	var treasury := Doctrine.value(state, "battle_gold")
	if treasury > 0:
		reward += state.earn("treasury", treasury)
	var boss := _boss_scene(state, world.db) and state.day == state.duration and not raid
	var crystals := Doctrine.victory(state, grade, boss, world.supplies.crystals)
	DoctrineDrill.train_heroes(state, world.db)
	state.last_rating = grade
	state.check_integrity()
	var heading := "Raid repelled" if raid else "Day %d survived" % state.day
	state.summary = (
		"%s · %s · +%d gold · %d prisoners" % [heading, RATING_TITLES[grade], reward, prisoners]
	)
	if world.supplies.warehouse_lost:
		state.summary += " · warehouse lost"
	if crystals > 0:
		state.summary += "\n" + "+%d mana crystals" % crystals
	if rescued > 0:
		state.summary += "\n" + "Infirmary: %d soldiers due back at dawn" % rescued
	return true


static func _boss_scene(state: CampaignState, db: GameDB) -> bool:
	if state.story_id.is_empty() or db.story == null or not db.story.nodes.has(state.story_id):
		return false
	return DataConvert.to_bool(db.story.nodes[state.story_id].get("boss"))


## Keep buildings saboteurs may strike: those whose function a day without them costs.
static func _sabotage_targets(state: CampaignState) -> Array:
	var targets: Array = []
	for kind: String in ["market", "tenement", "smithy", "guild", "infirmary"]:
		if state.buildings.has(kind):
			targets.append(kind)
	return targets


## Lasting battle effects: broken gates, betrayal risk and sabotaged buildings.
static func _carry_incidents(state: CampaignState, incidents: SiegeIncidents) -> void:
	if incidents == null or state.event_rules == null:
		return
	var rules := state.event_rules
	state.gate_broken = incidents.gate_broken
	state.barn_found = state.barn_found or incidents.barn_taken
	var fallen_weight := incidents.fallen * rules.traitor_death_bonus
	fallen_weight -= fallen_weight * TownLife.betrayal_ward(state, state.battle_sanctuary < 0) / 100
	state.traitor_bonus = mini(rules.traitor_chance_cap, state.traitor_bonus + fallen_weight)
	for kind in incidents.sabotaged:
		state.idle_buildings[kind] = state.day + 1


static func rent(state: CampaignState, kills: int, siege_tuning: bool = true) -> int:
	var paid_kills := kills if siege_tuning else mini(kills, MAX_RENT_KILLS)
	return paid_kills * state.economy.tenement_kill_gold * Settlement.paying_tenements(state)


## How well a won battle went: no squad wiped out, at most light_loss_squads, or more.
static func rating(economy: RulesCatalog.Economy, squads_lost: int) -> Rating:
	if squads_lost <= 0:
		return Rating.EXCELLENT
	return Rating.GOOD if squads_lost <= economy.light_loss_squads else Rating.NORMAL


## Share of the battle reward (base + loot) paid for [param grade], in percent.
static func reward_percent(economy: RulesCatalog.Economy, grade: Rating) -> int:
	match grade:
		Rating.EXCELLENT:
			return economy.flawless_reward_percent
		Rating.GOOD:
			return economy.light_loss_reward_percent
	return 100


static func _prisoners(world: SimWorld) -> int:
	var count := 0
	for squad in world.squads:
		if squad.team == 1 and not squad.def.has_tag(&"undead"):
			for unit in squad.members:
				if unit.hp * 2 < unit.max_hp:
					count += 1
	return mini(6, count)
