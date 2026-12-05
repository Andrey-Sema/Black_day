class_name CampaignBattle
extends RefCounted

enum Rating { NORMAL, GOOD, EXCELLENT }

const RANSOM_LIMIT: int = 12
## Kills that pay rent in one battle at most (keeps the ledger check bounded).
const MAX_RENT_KILLS: int = 600
const RATING_TITLES: Array[String] = ["Normal", "Good", "Excellent"]
## Waves of a story mission recorded before replays stored their own count.
const STORY_WAVES: int = 2
## Sanity bounds for values read back from a replay (rules.json sets the real numbers).
const MAX_WAVES: int = 6
const MAX_EXTRA_SQUADS: int = 40
const MAX_EXTRA_LADDERS: int = 10
## Smallest enemy budget a story battle can have (the story validator's lower bound).
const MIN_PRESSURE: int = StoryCatalog.MIN_BUDGET
## Assault length bounds (seconds): the longest mission at the largest challenge share.
const MIN_DEADLINE: int = StoryCatalog.MIN_SECONDS
const MAX_DEADLINE: int = StoryCatalog.MAX_SECONDS * RulesCatalog.MAX_DEADLINE_PERCENT / 100


static func scenario(state: CampaignState, db: GameDB = null) -> Replay:
	var raid := state.phase == CampaignState.Phase.RAID
	var replay := BattleSetup.commander_replay(
		state.seed_value + state.day * 137 + int(raid) * 71,
		clampi(state.difficulty + state.challenge, 0, 2),
		state.oaths | (AssaultDirector.HARD_OATHS if CampaignEvents.hard(state) else 0),
		raid
	)
	replay.setup["left"] = {}
	replay.setup["campaign"] = {
		"day": state.day,
		"gold": state.gold,
		"assault_intel": state.assault_intel.duplicate(true),
		"powder": state.powder,
		"mana": state.mana,
		"armor":
		(
			(2 if state.working("smithy") else 0)
			+ (KeepWorks.armor(state.keep_rules, state.keep) if state.keep_rules != null else 0)
		),
		"fort":
		(CampaignBuildings.ready_fort(state, db) if db != null else state.fort).duplicate(true),
		"castle": state.building_count("castle"),
		"hard": CampaignEvents.hard(state),
		"gate_broken": state.gate_broken,
		"traitor_bonus": state.traitor_bonus,
		"sabotage": _sabotage_targets(state),
		"roster": state.roster.duplicate(true),
		"sealed_gate": state.has_trial(CampaignState.Trial.IRON_GATE),
		"buildings": state.buildings.keys(),
		"quarry_workers": Settlement.quarry_workers(state),
		"school": state.working("school"),
		"hungry": state.hungry,
		"books": state.books.duplicate(true),
		"doctrine": Doctrine.battle_effects(state),
		"enemy_camp": state.enemy_camp.duplicate(true),
		"raid_room": raid_room(state) if raid else 0,
		"barn": {} if raid else barn_today(state),
	}
	var works: Dictionary = replay.setup["campaign"]
	if raid and db != null:
		works["raid_offers"] = _raid_offers(state, db)
		works["raid_kits"] = state.kits
	if state.keep_rules != null and not state.keep.is_empty():
		works["wall_guard"] = KeepWorks.wall_guard(state.keep_rules, state.keep)
		works["tower_damage"] = KeepWorks.tower_damage(state.keep_rules, state.keep)
		works["tower_reach"] = KeepWorks.tower_reach(state.keep_rules, state.keep)
	if state.progress_rules != null and "armor" in state.boons:
		var guard := StoryBoons.wall_guard(state.progress_rules, state.boons)
		works["wall_guard"] = DataConvert.to_int(works.get("wall_guard")) + guard
	if db != null and not state.story_id.is_empty():
		var mission := db.story.nodes[state.story_id]
		var settings: Dictionary = replay.setup["campaign"]
		var director := db.rules.director
		var time_share := director.by_challenge(
			director.challenge_deadline_percent, state.challenge
		)
		var share := scene_share(director, state)
		StoryEnemyBudget.configure(state, db, raid, settings)
		settings["mission"] = state.story_id
		settings["opening"] = state.story_id == db.story.start
		settings["escalation"] = state.days_before
		settings["challenge"] = state.challenge
		settings["deadline"] = DataConvert.to_int(mission["seconds"]) * time_share / 100
		settings["waves"] = director.by_challenge(director.challenge_waves, state.challenge)
		settings["extra_squads"] = (
			director.by_challenge(director.challenge_extra_squads, state.challenge) * share / 100
		)
		settings["extra_ladders"] = director.by_challenge(
			director.challenge_extra_ladders, state.challenge
		)
		settings["palette"] = mission["palette"]
		if mission.has("faction"):
			for key: String in ["faction", "weather", "terrain", "objective", "boss"]:
				settings[key] = mission.get(key, false)
			if mission.has("boss_id"):
				settings["boss_id"] = mission["boss_id"]
			if mission.has("layout"):
				settings["layout"] = mission["layout"]
	return replay


## Share (percent) of a story mission's force on [param state]'s day: the scene builds up from
## Director.scene_first_day_percent on its first day to scene_last_day_percent on its last,
## slowly at first.
static func scene_share(director: RulesCatalog.Director, state: CampaignState) -> int:
	if state.duration <= 1:
		return 100
	var first := director.scene_first_day_percent
	var last := director.scene_last_day_percent
	var way := float(clampi(state.day, 1, state.duration) - 1) / (state.duration - 1)
	return first + roundi((last - first) * way * way)


static func install(world: SimWorld, configuration: Dictionary) -> void:
	world.supplies = BattleSupplies.new(configuration, world.db.rules.economy)
	var fort: Dictionary = configuration["fort"]
	CampaignFort.restore(world.siege, fort)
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
	world.siege.keep.raise(world, DataConvert.to_int(configuration.get("castle")))
	if fort.has("keep_hp"):
		world.siege.keep.hp = clampi(
			DataConvert.to_int(fort["keep_hp"]), 1, world.siege.keep.max_hp
		)
	DoctrineDrill.fortify(world)  # after the keep's health carried from the last battle
	world.siege.incidents = SiegeIncidents.new(world.db.rules.events, configuration)
	CampaignCamp.install(world, configuration)
	world.siege.incidents.install(world)
	var roster: Array = configuration["roster"]
	var wall := world.siege.fortress
	var pending: Array[int] = []
	pending.resize(wall.segments.size())
	# Automatic deployment spans authored lanes, not individual 64-unit modules.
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
	for row: Dictionary in roster:
		var fit := DataConvert.to_int(row["fit"])
		if fit <= 0:
			continue
		var kind := StringName(str(row["kind"]))
		var post := CampaignDeployment.wall_of(row, wall)
		var spot := CampaignDeployment.spot_of(row, wall)
		var on_wall := post >= 0 and world.db.get_unit(kind).has_tag(&"infantry")
		if wall.ring == null and on_wall:
			var assigned: PackedInt32Array = legacy_posts.get(post, PackedInt32Array())
			on_wall = DataConvert.to_int(row["id"]) in assigned
		var section := wall.segment(post) if on_wall else wall.segments[next_section]
		var anchor := spot
		if not spot.is_finite():
			var pending_lane := section.index if wall.ring == null else next_section
			anchor = wall.face(section, 0, 104.0 + pending[pending_lane] * 118.0)
		var squad := world.spawn_squad(kind, 0, anchor, Vector2.RIGHT, fit)
		world.supplies.deployment[DataConvert.to_int(row["id"])] = squad.id
		var progress := world.db.rules.progress
		HeroProgress.configure(squad, row, progress)
		Settlement.equip(world, squad, row)
		BattleSupplies.drill_garrison(world, squad)
		if row.has("name"):
			var grade := HeroProgress.level(DataConvert.to_int(row.get("xp")), progress) - 1
			squad.veteran_grade = mini(3, grade)
		# Veterans keep what they understood about their world between battles.
		squad.awareness = clampi(DataConvert.to_int(row.get("aware", 0)), 0, 3)
		squad.stance = SimSquad.Stance.HOLD_GROUND
		if on_wall:
			var hint := CampaignDeployment.modules_of(row)
			if not hint.is_empty() and world.siege.mount(world, squad, section, 0, hint):
				continue
			if world.siege.mount(world, squad, section):
				continue
		if post >= 0 and wall.ring != null:
			posts_short = true
		DefenderGround.place(world, squad, anchor)
		if spot.is_finite():
			continue
		pending[next_section] += 1
		next_section = first + (next_section - first + stride) % (span * stride)
		if squad.def.is_ranged():
			if wall.ring == null:
				_place_shooter(world, squad, section.index, legacy_posts)
			elif post < 0:
				auto_posts[squad.id] = section.index
	# Explicit assignments have first choice, including their neighbouring modules.
	for id in auto_posts:
		_place_shooter(world, world.get_squad(id), auto_posts[id])
	if posts_short:
		world.siege.message("No free wall positions for this squad.")
	if (
		world.db.factions != null
		and world.db.factions.mission_valid(configuration, world.siege.catalog)
	):
		world.front = Battlefront.new(world.db, configuration, world.commander.raid)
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
	if DataConvert.to_bool(configuration.get("hard")):
		world.commander.hard = true
		world.commander.oaths |= AssaultDirector.HARD_OATHS
	if configuration.has("story_budget") and not str(configuration.get("mission", "")).is_empty():
		var ceiling := world.db.rules.director.story_daily_enemy_cap
		world.commander.budget_ceiling = clampi(
			DataConvert.to_int(configuration.get("story_budget_limit"), ceiling), 0, ceiling
		)
		world.commander.budget = clampi(
			DataConvert.to_int(configuration["story_budget"]), 0, world.commander.budget_ceiling
		)
	else:
		_legacy_enemy_budget(world, configuration, day)
	if DataConvert.to_bool(configuration.get("opening")) and not world.commander.raid:
		world.commander.extra_squads = mini(
			world.commander.extra_squads, world.db.rules.director.opening_extra_squads
		)
	DoctrineDrill.deceive(world)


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


## Wall section -> roster ids that fit on its standing rampart (foot soldiers only).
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
		if world.db.has_unit(kind) and world.db.get_unit(kind).has_tag(&"infantry"):
			var ids: PackedInt32Array = posts.get(index, PackedInt32Array())
			ids.append(DataConvert.to_int(row["id"]))
			posts[index] = ids
			taken[index] = count + fit
	return posts


static func _place_shooter(
	world: SimWorld, squad: SimSquad, preferred: int, reserved: Dictionary = {}
) -> void:
	var siege := world.siege
	for offset in siege.fortress.segments.size():
		var index := (preferred + offset) % siege.fortress.segments.size()
		var section := siege.fortress.segments[index]
		if section.hp > 0 and not reserved.has(index) and siege.mount(world, squad, section):
			return


static func begin(state: CampaignState, enemy_raid: bool) -> bool:
	if enemy_raid:
		if state.phase != CampaignState.Phase.NIGHT or state.raided:
			return false
		state.raided = true
		state.phase = CampaignState.Phase.RAID
	else:
		if state.phase != CampaignState.Phase.MORNING or state.fit_count() == 0:
			return false
		state.phase = CampaignState.Phase.ASSAULT
		state.fort_plan = CampaignFort.plan_of(state.fort)
	return true


static func raid_due(state: CampaignState) -> bool:
	if state.raided or state.day >= state.duration:
		return false
	# 0.19.0: every even night brings a raid, whatever the difficulty (a playtest: long scenes
	# needed the nights to matter); the oath of night raids brings one every night.
	return (state.oaths & AssaultDirector.Oath.NIGHT_RAIDS) != 0 or state.day % 2 == 0


## Today's purse at the old barn: {} (none today, already found, or no events) or
## {"gold": amount, "bandits": bool}. Rolled from the campaign's seed and the day, so a
## retried battle has the same luck; a day without it rolls again the next day.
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


## Squads the player may still hire during tonight's raid: economy.raid_hires, as far as the
## keep has room for them.
static func raid_room(state: CampaignState) -> int:
	return clampi(state.squad_cap() - state.roster.size(), 0, state.economy.raid_hires)


## A live raid carries the campaign's eligible hires and both prices into deterministic replays.
static func _raid_offers(state: CampaignState, db: GameDB) -> Dictionary:
	var offers: Dictionary = {}
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if (
			not def.is_hireable()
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


## Squads hired during the raid (RaidHireCommand) join the army: paid now, from the gold the
## battle began with, and their survivors are counted like the rest of the roster.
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


static func settle(state: CampaignState, world: SimWorld) -> bool:
	if state.phase not in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]:
		return false
	if world.get_winner() == SimWorld.NO_WINNER:
		return false
	var raid := state.phase == CampaignState.Phase.RAID
	if world.get_winner() != 0:
		state.phase = CampaignState.Phase.DEFEAT
		state.summary = (
			"The captain fell. Load a checkpoint to retry."
			if world.player_captain_fell
			else "The keep fell. Load a checkpoint to retry."
		)
		return true
	state.phase = CampaignState.Phase.NIGHT
	if not raid and state.day < state.duration:
		state.assault_intel = AssaultIntel.observe(world, state.fort).write()
	state.fort = CampaignFort.snapshot(world.siege)
	state.fort["keep_hp"] = DoctrineDrill.plain_keep_hp(world)
	CampaignBuildings.carry_damage(state, world.siege)
	_carry_incidents(state, world.siege.incidents)
	if not raid and state.day < state.duration:
		state.masons_due = SiegeIncidents.roll(world, world.db.rules.events.mason_chance)
	state.powder = world.supplies.powder
	state.mana = world.supplies.mana
	if world.supplies.warehouse_lost:
		state.buildings.erase("warehouse")
		state.powder = mini(state.powder, state.powder_cap())
	var economy := state.economy
	var loot := salvage(world.supplies, state, raid)
	var prisoners := _prisoners(world)
	state.prisoners = mini(RANSOM_LIMIT, state.prisoners + prisoners)
	_enlist_raid_hires(state, world)
	var squads_before := state.roster.size()
	_update_roster(state, world)
	var grade := rating(economy, squads_before - state.roster.size())
	var base := economy.raid_reward if raid else economy.assault_reward
	var amount := (base + loot) * reward_percent(economy, grade) / 100
	amount = amount * StoryBoons.reward_percent(world.db.rules.progress, state.boons) / 100
	amount += amount * Doctrine.value(state, "reward_percent") / 100
	var reward := state.earn("raid" if raid else "assault", amount + world.supplies.found_gold)
	reward += CampaignCamp.settle(state, world, raid)
	var rent_gold := rent(state, world.supplies.kills)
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


## What a battle's events leave behind: a broken gate, the fallen's weight on the traitors'
## chance, buildings out of action tomorrow.
## Loose enemy gear can be salvaged only up to the garrison's allowance per battle.
static func salvage(supplies: BattleSupplies, state: CampaignState, raid: bool) -> int:
	var economy := state.economy
	var bounty := supplies.bounty
	bounty += bounty * Doctrine.value(state, "bounty_percent") / 100
	var raw := roundi(supplies.kills * economy.loot_per_kill) + bounty
	if state.story_id.is_empty():
		return mini(raw, economy.raid_salvage_cap if raid else economy.assault_salvage_cap)
	var story_cap := economy.story_raid_salvage_cap if raid else economy.story_assault_salvage_cap
	return mini(raw * economy.story_salvage_percent / 100, story_cap)


static func _carry_incidents(state: CampaignState, incidents: SiegeIncidents) -> void:
	if incidents == null or state.event_rules == null:
		return
	var rules := state.event_rules
	state.gate_broken = incidents.gate_broken
	state.barn_found = state.barn_found or incidents.barn_taken
	var fallen_weight := incidents.fallen * rules.traitor_death_bonus
	if state.town_rules != null and state.working("cathedral"):
		fallen_weight -= fallen_weight * state.town_rules.cathedral_traitor_percent / 100
	var weight := state.traitor_bonus + fallen_weight
	state.traitor_bonus = mini(rules.traitor_chance_cap, weight)
	for kind in incidents.sabotaged:
		state.idle_buildings[kind] = state.day + 1


## Gold the tenements pay for [param kills] enemies slain in one battle.
static func rent(state: CampaignState, kills: int) -> int:
	var houses := state.building_count("tenement") * int(state.working("tenement"))
	return mini(kills, MAX_RENT_KILLS) * state.economy.tenement_kill_gold * houses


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


## Survivors stay fit, the hurt and the fled are wounded; with an infirmary part of the fallen
## (every fallen hero) are carried off wounded too. Everyone who fought gains experience.
static func _update_roster(state: CampaignState, world: SimWorld) -> void:
	var deployment := world.supplies.deployment
	var progress := world.db.rules.progress
	var infirmary := state.working("infirmary")
	var xp := progress.raid_xp if state.raided else progress.battle_xp
	xp = xp * StoryBoons.xp_percent(progress, state.boons) / 100
	for entry in state.roster:
		var id := DataConvert.to_int(entry["id"])
		if not deployment.has(id):
			continue
		var squad_id: int = deployment[id]
		var squad := world.get_squad(squad_id)
		var fit := 0
		var wounded: Array = entry["wounded"]
		var escaped_list := world.morale.escaped
		var unfit: int = escaped_list.get(squad_id, 0)
		if squad != null:
			for unit in squad.members:
				if squad.routed or unit.hp * 100 < 55 * unit.max_hp:
					unfit += 1
				else:
					fit += 1
		if infirmary:
			unfit += _carried_off(entry, world, progress, state.boons)
		var recovery := state.day + (1 if infirmary else 2)
		for i in unfit:
			wounded.append(recovery)
		entry["fit"] = fit
		if squad != null and squad.awareness > 0 and entry.has("name"):
			entry["aware"] = squad.awareness
		if fit + unfit > 0:
			HeroProgress.experience(entry, xp)
	state.roster = state.roster.filter(_has_members)


## Fallen of roster row [param entry] (it still holds the strength it went into battle with)
## that an infirmary carries off as wounded: all of a hero's, a share of the others'.
static func _carried_off(
	entry: Dictionary, world: SimWorld, progress: ProgressRules, boons: PackedStringArray
) -> int:
	var squad_id: int = world.supplies.deployment[DataConvert.to_int(entry["id"])]
	var squad := world.get_squad(squad_id)
	var standing: int = world.morale.escaped.get(squad_id, 0)
	if squad != null:
		standing += squad.members.size()
	var fallen := maxi(0, DataConvert.to_int(entry["fit"]) - standing)
	var kind := StringName(str(entry["kind"]))
	if world.db.has_unit(kind) and world.db.get_unit(kind).has_tag(&"hero"):
		return fallen
	return fallen * StoryBoons.saved_percent(progress, boons) / 100


static func _has_members(entry: Dictionary) -> bool:
	var wounded: Array = entry["wounded"]
	return DataConvert.to_int(entry["fit"]) > 0 or not wounded.is_empty()


static func _prisoners(world: SimWorld) -> int:
	var count := 0
	for squad in world.squads:
		if squad.team == 1 and not squad.def.has_tag(&"undead"):
			for unit in squad.members:
				if unit.hp * 2 < unit.max_hp:
					count += 1
	return mini(6, count)
