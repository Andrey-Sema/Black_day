# gdlint: disable=max-file-lines
class_name CampaignCodec
extends RefCounted
## v6+ requires signature and gold ledger. Older campaigns load without achievements or records.

const VERSION: int = 14
const CAPTAINS_VERSION: int = 13
const FIRST_SIGNED: int = 6
## Phases a mid-battle save (BattleSave) may hold besides a morning or the won campaign.
const BATTLES: Array[int] = [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]


static func encode(state: CampaignState) -> String:
	var data := {
		"seed": state.seed_value,
		"story": state.story_id,
		"expedition": state.story_assault,
		"challenge": state.challenge,
		"enemy_tactics": state.enemy_tactics,
		"difficulty": state.difficulty,
		"heraldry": state.heraldry,
		"oaths": state.oaths,
		"day": state.day,
		"phase": int(state.phase),
		"gold": state.gold,
		"powder": state.powder,
		"mana": state.mana,
		"prisoners": state.prisoners,
		"next_id": state.next_id,
		"buildings": state.buildings,
		"roster": state.roster,
		"fort": state.fort,
		"plan": state.fort_plan,
		"ledger": state.ledger.to_array(),
		"trials": state.trials,
		"keep": state.keep,
		"doctrine": state.doctrine,
		"crystal_buys": state.crystal_buys,
		"boons": state.boons,
		"hires_today": state.hires_today,
		"hires_yesterday": state.hires_yesterday,
		"verified": state.verified,
		"days_before": state.days_before,
		"gate_broken": state.gate_broken,
		"barn_found": state.barn_found,
		"traitor_bonus": state.traitor_bonus,
		"idle_buildings": state.idle_buildings,
		"masons_due": state.masons_due,
		"limits_quiet": state.limits_quiet,
		"assault_intel": state.assault_intel,
		"reserve": state.reserve,
		"quarry_crew": state.quarry_crew,
		"enemy_camp": state.enemy_camp,
		"town": TownLife.write(state),
	}
	if (
		state.phase in BATTLES
		and state.battle_sanctuary >= 0
		and (state.buildings.has("chapel") or state.buildings.has("cathedral"))
	):
		data[BattleSupplies.SANCTUARY_LEVEL] = state.battle_sanctuary
	if not state.expedition_front.is_empty():
		data["expedition_front"] = state.expedition_front
	state.captains.store(data)
	CastleEventRecord.store(state, data)
	BarracksUpgrade.write(state, data)
	if state.opening_support != 0:
		data["opening_support"] = state.opening_support
	if state.opening_convoy_saved:
		data["opening_convoy_saved"] = true
	if not state.expedition_works.is_empty():
		data["expedition_works"] = ExpeditionPlan.write(state.expedition_works)
	if not state.expedition_stage.is_empty():
		data[ExpeditionEngineStage.KEY] = ExpeditionEngineStage.write(state.expedition_stage)
	var canonical := JSON.parse_string(JSON.stringify(data)) as Dictionary
	var format := CAPTAINS_VERSION if data.has(PlayerCaptainRoster.KEY) else 12
	if not state.captains.equipment.empty():
		format = VERSION
	return JSON.stringify(
		{
			"version": format,
			"signature": Seal.signature_of(JSON.stringify(canonical)),
			"state": canonical
		},
		"  "
	)


## A checkpoint holds preparations or victory; [param in_battle] also allows active battles.
static func decode(
	content: String, db: GameDB, in_battle: bool = false, story_checkpoint: bool = false
) -> CampaignState:
	var parsed: Variant = DataConvert.parse_json(content)
	if not parsed is Dictionary:
		return null
	var root: Dictionary = parsed
	var version := DataConvert.to_int(root.get("version"))
	var raw: Variant = root.get("state")
	if version < 1 or version > VERSION or not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if version >= FIRST_SIGNED:
		if not Seal.verify(JSON.stringify(data), root.get("signature")):
			return null
	elif version >= 2 and str(root.get("checksum", "")) != _checksum(data):
		return null
	if version == 1:
		data["prisoners"] = 0
		data["oaths"] = 0
		data["phase"] = CampaignState.Phase.MORNING
	if version < 3:
		data["heraldry"] = 0
	var state := _decode_state(data, db, in_battle, story_checkpoint)
	if state == null:
		return null
	if version < FIRST_SIGNED:
		state.verified = false
		state.ledger.reopen(state.day, "legacy", state.gold)
		return state
	if not state.ledger.read(data.get("ledger")):
		return null
	if version == FIRST_SIGNED and not state.ledger.entries.is_empty():
		var opening := state.ledger.entries[0]
		if opening["reason"] == "start" and DataConvert.to_int(opening["amount"]) in [895, 1695]:
			opening["reason"] = "legacy"
	if not state.audit().is_empty():
		return null
	state.verified = DataConvert.to_bool(data.get("verified"))
	return state


## Integrity hash of pre-signature saves (versions 2..5), kept to read them.
static func _checksum(data: Dictionary) -> String:
	return JSON.stringify(data).sha256_text()


static func _decode_state(
	data: Dictionary, db: GameDB, in_battle: bool, story_checkpoint: bool
) -> CampaignState:
	var state := CampaignState.new(db.rules.economy)
	state.keep_rules = db.rules.keep
	state.progress_rules = db.rules.progress
	state.settlement_rules = db.rules.settlement
	state.town_rules = db.rules.town
	state.event_rules = db.rules.events
	state.siege_catalog = db.siege
	state.doctrine_rules = db.rules.doctrine
	state.doctrines = db.doctrine
	state.masons_due = DataConvert.to_bool(data.get("masons_due"))
	state.limits_quiet = _read_range(data, "limits_quiet", 0, 1000)
	state.seed_value = _read_range(data, "seed", 0, CampaignState.MAX_SEED)
	state.days_before = maxi(0, _read_range(data, "days_before", 0, 1000))
	state.gate_broken = DataConvert.to_bool(data.get("gate_broken"))
	state.barn_found = DataConvert.to_bool(data.get("barn_found"))
	state.traitor_bonus = maxi(0, _read_range(data, "traitor_bonus", 0, 10000))
	var idle: Variant = data.get("idle_buildings", {})
	if idle is Dictionary:
		for kind: Variant in idle:
			if str(kind) in CampaignState.BUILDINGS:
				state.idle_buildings[str(kind)] = DataConvert.to_int((idle as Dictionary)[kind])
	state.difficulty = _read_range(data, "difficulty", 0, AssaultDirector.Difficulty.OATHBOUND)
	state.oaths = _read_range(data, "oaths", 0, 7)
	state.heraldry = _read_range(data, "heraldry", 0, 3)
	state.day = _read_range(data, "day", 1, CampaignState.MAX_DAYS)
	var phase := _read_range(data, "phase", 0, CampaignState.Phase.VICTORY)
	state.story_id = str(data.get("story", ""))
	var night := (
		story_checkpoint and not state.story_id.is_empty() and phase == CampaignState.Phase.NIGHT
	)
	StoryAssault.bind_state(state, db)
	state.gold = _read_range(data, "gold", 0, state.gold_limit())
	state.prisoners = _read_range(data, "prisoners", 0, CampaignBattle.RANSOM_LIMIT)
	state.next_id = _read_range(data, "next_id", 1, 10000)
	if (
		(
			-1
			in [
				state.seed_value,
				state.difficulty,
				state.oaths,
				state.heraldry,
				state.day,
				state.gold,
				state.prisoners,
				state.next_id
			]
		)
		or not (
			phase in [0, CampaignState.Phase.VICTORY] or night or (in_battle and phase in BATTLES)
		)
	):
		return null
	state.trials = DataConvert.to_int(data.get("trials")) & CampaignState.ALL_TRIALS
	var keep: Variant = KeepWorks.read(data.get("keep"))
	if keep == null:
		return null
	state.keep = keep
	var doctrine: Variant = Doctrine.read(data.get("doctrine"))
	if doctrine == null:
		return null
	state.doctrine = doctrine
	var boons: Variant = StoryBoons.read(data.get("boons"))  # none in saves before 0.14.0
	if boons == null:
		return null
	state.boons = boons
	state.hires_today = _read_hires(data.get("hires_today"), db)
	state.hires_yesterday = _read_hires(data.get("hires_yesterday"), db)
	state.challenge = clampi(DataConvert.to_int(data.get("challenge")), -1, 1)
	state.enemy_tactics = clampi(DataConvert.to_int(data.get("enemy_tactics")), 0, 2)
	if not _read_duration(state, db):
		return null
	var early := state.day != state.duration and not state.story_assault
	if phase == CampaignState.Phase.VICTORY and early:
		return null
	state.phase = phase as CampaignState.Phase
	if not CastleEventRecord.restore(state, data):
		return null
	state.opening_support = DataConvert.to_int(data.get("opening_support"), 0)
	state.opening_convoy_saved = DataConvert.to_bool(data.get("opening_convoy_saved"))
	if state.opening_support not in [0, StoryOpening.SUPPLY, StoryOpening.PASS]:
		return null
	if state.story_id.is_empty() and state.opening_support != 0:
		return null
	if state.opening_support == StoryOpening.SUPPLY and not state.story_assault:
		return null
	if state.opening_support == StoryOpening.PASS and state.story_assault:
		return null
	if state.opening_convoy_saved and state.story_id != StoryOpening.SALT:
		return null
	if not ExpeditionFront.read(state, data, db):
		return null
	if not _read_buildings(data.get("buildings"), state) or not BarracksUpgrade.read(state, data):
		return null
	if data.has(BattleSupplies.SANCTUARY_LEVEL):
		var level := _read_range(data, BattleSupplies.SANCTUARY_LEVEL, 0, 2)
		if phase not in BATTLES or level != TownLife.sanctuary(state):
			return null
		state.battle_sanctuary = level
	state.powder = _read_range(data, "powder", 0, state.powder_cap())
	state.mana = _read_range(data, "mana", 0, state.mana_cap())
	state.crystal_buys = clampi(DataConvert.to_int(data.get("crystal_buys")), 0, 10)
	if state.powder < 0 or state.mana < 0:
		return null
	if not _read_roster(data.get("roster"), state, db):
		return null
	if not state.captains.restore_optional(data, db, state):
		return null
	var fort: Variant = data.get("fort")
	if (
		not fort is Dictionary
		or not _valid_fort(fort as Dictionary, db, state.buildings.has("warehouse"))
	):
		return null
	state.fort = fort
	var sections: Array = state.fort["walls"]
	if data.has("assault_intel") and data["assault_intel"] is Dictionary:
		var intel := AssaultIntel.read(data["assault_intel"], sections.size())
		if not intel.lanes.is_empty():
			state.assault_intel = intel.write()
	state.fort_plan = _read_plan(data.get("plan"), db, state.fort)
	if CampaignWideWalls.wide_march(db.siege, state.fort):
		_migrate_wide(state, db)
	if not _read_settlement(data, state):
		return null
	if data.has("town") and not TownLife.read(state, data["town"]):
		return null
	if state.day == 1 and not state.story_id.is_empty():
		state.hungry = false  # applies to already-started story stages saved before rations
	if state.story_assault and not DataConvert.to_bool(data.get("expedition")):
		if state.phase == CampaignState.Phase.MORNING:
			StoryAssault.fund(state, db)
	return state


static func _migrate_wide(state: CampaignState, db: GameDB) -> void:
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var old_perimeter: Array = state.fort.get("perimeter", [])
	var old_count := (state.fort["walls"] as Array).size()
	var old_side := (old_perimeter.size() - old_count) / 2 if not old_perimeter.is_empty() else 0
	state.fort = CampaignWideWalls.upgrade(siege, state.fort)
	CampaignFort.restore(siege, state.fort)
	CampaignWideWalls.roster(state, siege, old_side)
	if not state.fort_plan.is_empty():
		state.fort_plan = CampaignWideWalls.plan(siege, state.fort_plan)
	var lanes: Array = state.assault_intel.get("lanes", [])
	if not lanes.is_empty():
		var expanded: Array = []
		for weight: Variant in lanes:
			expanded.append(weight)
			expanded.append(weight)
		state.assault_intel["lanes"] = expanded


## Reservists, the quarry's crew and the attackers' camp (0.16.0; absent in older saves).
static func _read_settlement(data: Dictionary, state: CampaignState) -> bool:
	state.reserve = maxi(0, _read_range(data, "reserve", 0, Settlement.MAX_RESERVE))
	state.quarry_crew = maxi(0, _read_range(data, "quarry_crew", 0, Settlement.MAX_CREW))
	if data.has("reserve") and _read_range(data, "reserve", 0, Settlement.MAX_RESERVE) < 0:
		return false
	if data.has("quarry_crew") and _read_range(data, "quarry_crew", 0, Settlement.MAX_CREW) < 0:
		return false
	var camp: Variant = data.get("enemy_camp", {})
	if camp is Dictionary and not (camp as Dictionary).is_empty():
		if not EnemyCamp.valid(camp):
			return false
		state.enemy_camp = camp
	return true


## The "fortify as before" plan: towers and traps valid on this keep's wall, or none (saves
## from before the plan existed, or a plan that does not fit).
static func _read_plan(raw: Variant, db: GameDB, fort: Dictionary) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var towers: Variant = (raw as Dictionary).get("towers")
	var traps: Variant = (raw as Dictionary).get("traps")
	if not towers is Dictionary or not traps is Dictionary:
		return {}
	var siege := CampaignFort.saved_battle(db, fort)
	if not _valid_emplacements(towers as Dictionary, traps as Dictionary, siege):
		return {}
	var works: Variant = (raw as Dictionary).get("works", {})
	var probe := CampaignFort.saved_battle(db, fort)
	if not CampaignFort.restore_works(probe, works):
		works = {}
	return {"towers": towers, "traps": traps, "works": works}


## Remembered hires: known hireable unit types only, at most MAX_REMEMBERED_HIRES.
static func _read_hires(raw: Variant, db: GameDB) -> PackedStringArray:
	var kinds := PackedStringArray()
	if not raw is Array:
		return kinds
	for value: Variant in raw:
		var kind := StringName(str(value))
		if kinds.size() < CampaignState.MAX_REMEMBERED_HIRES and db.has_unit(kind):
			if db.get_unit(kind).is_player_offer():
				kinds.append(String(kind))
	return kinds


static func _read_duration(state: CampaignState, db: GameDB) -> bool:
	if not state.story_id.is_empty():
		if db.story == null or not db.story.nodes.has(state.story_id):
			return false
		state.duration = DataConvert.to_int(db.story.nodes[state.story_id]["days"])
	return state.day <= state.duration


static func _read_buildings(raw: Variant, state: CampaignState) -> bool:
	if not raw is Dictionary:
		return false
	var read: Dictionary = {}
	for key: Variant in raw:
		if not key is String or str(key) not in CampaignState.BUILDINGS:
			return false
		var value: Variant = raw[key]
		if str(key) in CampaignState.COUNTED and (value is int or value is float):
			var count := DataConvert.to_int(value)
			if count < 1 or count > state.building_limit(str(key), true):
				return false
			read[key] = count
		elif DataConvert.to_bool(value):
			read[key] = true
		else:
			return false
	state.buildings = read
	return true


static func _read_roster(raw: Variant, state: CampaignState, db: GameDB) -> bool:
	if not raw is Array:
		return false
	var rows: Array = raw
	var limit := state.squad_cap(false)
	# A fresh story fort has no purchased barracks, but its returning veterans are not
	# disbanded. Allow up to full historical barracks capacity on disk, not for new hires.
	if not state.story_id.is_empty() and not state.story_assault:
		var lost_barracks := state.economy.max_barracks - state.building_count("barracks")
		var lost_levels := state.economy.max_barracks - BarracksUpgrade.raised(state)
		limit += lost_barracks * state.economy.barracks_squads
		limit += lost_levels * state.economy.barracks_upgrade_squads
	if rows.size() > limit:
		return false
	var ids: Dictionary[int, bool] = {}
	for value: Variant in rows:
		if not value is Dictionary:
			return false
		var row: Dictionary = value
		var id := _read_range(row, "id", 1, state.next_id - 1)
		var kind := StringName(str(row.get("kind")))
		if id < 0 or ids.has(id) or not db.has_unit(kind):
			return false
		ids[id] = true
		if not _valid_squad(row, db.get_unit(kind), state.day):
			return false
		if not CampaignDeployment.valid(row) or not Tiltyard.valid_day(row, state.day):
			return false
		row["xp"] = DataConvert.to_int(row.get("xp"))
		row["gear"] = DataConvert.to_int(row.get("gear"))
		state.roster.append(row)
	return true


static func _valid_squad(row: Dictionary, def: UnitDef, day: int) -> bool:
	var fit := _read_range(row, "fit", 0, def.squad_size)
	var wounded: Variant = row.get("wounded")
	var xp := _range(row.get("xp", 0), 0, HeroProgress.MAX_XP)
	var gear := _range(row.get("gear", 0), 0, HeroProgress.GEAR_NAMES.size() - 1)
	if fit < 0 or xp < 0 or gear < 0 or not wounded is Array:
		return false
	if row.has("aware") and _range(row.get("aware"), 0, 3) < 0:
		return false
	if str(row.get("mastery", "")) not in HeroProgress.MASTERY_NAMES:
		return false
	if (
		row.has(Settlement.DRILL)
		and str(row[Settlement.DRILL]) not in [Settlement.TILTYARD, Settlement.SCHOOL]
	):
		return false
	var days: Array = wounded
	if fit + days.size() > def.squad_size or fit + days.size() == 0:
		return false
	for value: Variant in days:
		if _range(value, day, CampaignState.MAX_DAYS + 2) < 0:
			return false
	return CampaignCasualties.valid_general_health(row, def, fit)


static func _valid_fort(data: Dictionary, db: GameDB, warehouse: bool) -> bool:
	if not CampaignFort.valid_field_flags(data):
		return false
	var walls: Variant = data.get("walls")
	var towers: Variant = data.get("towers")
	var traps: Variant = data.get("traps")
	if not walls is Array or not towers is Dictionary or not traps is Dictionary:
		return false
	var siege := CampaignFort.saved_battle(db, data)
	if DataConvert.to_bool(data.get("west_field")) and not siege.fortress.west_field:
		return false
	var segments := siege.fortress.segments
	var values: Array = walls
	if values.size() != segments.size():
		return false
	var store := _read_range(data, "warehouse", 0, roundi(db.siege.number("powder_hp")))
	if store < 0 or (store > 0) != warehouse:
		return false
	var raw_levels: Variant = data.get("wall_levels", {})
	if not raw_levels is Dictionary:
		return false
	var levels: Dictionary = raw_levels
	var legacy_gate := CampaignPerimeter.legacy_gate_index(siege, data)
	for key: Variant in levels:
		if not key is String or not str(key).is_valid_int():
			return false
		var index := str(key).to_int()
		var section := siege.fortress.segment(index)
		if (
			str(index) != str(key)
			or section == null
			or (
				index >= segments.size()
				and not CampaignPerimeter.can_save_level(siege, data, index)
			)
			or (index == legacy_gate if legacy_gate >= 0 else section.gate)
			or _range(levels[key], 2, 2) < 0
		):
			return false
	for section in segments:
		var full := section.max_hp
		if legacy_gate >= 0:
			full = roundi(db.siege.number("gate_hp" if section.index == legacy_gate else "wall_hp"))
		else:
			full += _wall_tower_bonus(siege, section, towers as Dictionary)
		if levels.has(str(section.index)):
			full += roundi(db.siege.number("wall_upgrade_hp"))
		if _range(values[section.index], 0, full) < 0:
			return false
	if not (_valid_perimeter(siege, data) and CampaignBuildings.restore(siege, data)):
		return false
	if not CampaignPerimeter.validate_dismantled(siege, data):
		return false
	if data.has(RingTurrets.SAVE_KEY):
		var probe := CampaignFort.saved_battle(db, data)
		RingTurrets.install(probe, DataConvert.to_int(data.get(CampaignFort.CASTLE)))
		if probe.ring_turrets == null or not probe.ring_turrets.valid(data[RingTurrets.SAVE_KEY]):
			return false
	if data.has("keep_hp"):
		var full := (
			db.siege.number("keep_hp")
			+ db.siege.number("keep_hp_rank_1")
			+ db.siege.number("keep_hp_rank_2")
		)
		if _read_range(data, "keep_hp", 1, roundi(full)) < 0:
			return false
	siege.works.buildings.clear()
	if not CampaignFort.restore_works(siege, data.get("works")):
		return false
	return _valid_emplacements(towers as Dictionary, traps as Dictionary, siege)


static func _valid_perimeter(siege: SiegeBattle, fort: Dictionary) -> bool:
	if not fort.has("perimeter"):
		return true
	var raw: Variant = fort["perimeter"]
	if siege.fortress.ring == null or not raw is Array:
		return false
	var hp: Array = raw
	var ring := siege.fortress.ring
	var legacy := (
		CampaignWideWalls.wide_march(siege.catalog, fort) and hp.size() == ring.legacy_size()
	)
	if hp.size() != ring.pieces.size() and not legacy:
		return false
	var towers: Dictionary = fort["towers"]
	for i in ring.pieces.size():
		var index := ring.old_index(i) if legacy else i
		var section := ring.pieces[i]
		var bonus := 0 if legacy else _wall_tower_bonus(siege, section, towers)
		bonus += 0 if legacy else CampaignPerimeter.level_bonus(siege, fort, section.index)
		if _range(hp[index], 0, section.max_hp + bonus) < 0:
			return false
	return true


static func _wall_tower_bonus(siege: SiegeBattle, section: SiegeSegment, towers: Dictionary) -> int:
	if (
		section.index >= siege.fortress.segments.size()
		and not siege.fortress.west_section(section.index)
	):
		return 0
	var site := CampaignWallTower.saved_center(siege, section)
	var catalog := siege.catalog
	var raw: Variant = towers.get(str(site))
	if raw is Dictionary:
		var row: Dictionary = raw
		var kind := StringName(str(row.get("kind")))
		if DataConvert.to_bool(row.get("in_wall")) and WallTowerWorks.allows(catalog, kind):
			return catalog.towers[kind].hp
	return 0


static func _valid_emplacements(towers: Dictionary, traps: Dictionary, siege: SiegeBattle) -> bool:
	var count := siege.fortress.segments.size()
	for key: String in towers:
		var raw: Variant = towers[key]
		if not raw is Dictionary or not _valid_tower(raw as Dictionary, siege.catalog):
			return false
		var row: Dictionary = raw
		var site := CampaignFort.site_of(siege.fortress, key, row)
		if site < 0 or not _valid_wall_tower(row, siege, site):
			return false
	for key: String in traps:
		if not key.is_valid_int() or key != str(key.to_int()) or key.to_int() not in range(count):
			return false
		if not CampaignFort.valid_trap(siege.catalog, traps[key]):
			return false
	return true


static func _valid_wall_tower(row: Dictionary, siege: SiegeBattle, site: int) -> bool:
	if not row.has("in_wall"):
		return true
	var marker: Variant = row["in_wall"]
	var section := WallTowerWorks.section_for(siege.fortress, site)
	var kind := StringName(str(row.get("kind")))
	return (
		marker is bool
		and DataConvert.to_bool(marker)
		and section != null
		and not section.gate
		and site == CampaignWallTower.saved_center(siege, section)
		and WallTowerWorks.allows(siege.catalog, kind)
	)


static func _valid_tower(row: Dictionary, catalog: SiegeCatalog) -> bool:
	var kind := StringName(str(row.get("kind")))
	var level := _read_range(row, "level", 1, 3)
	var branch := _read_range(row, "branch", 0, SiegeTower.Branch.RANGE)
	if not catalog.towers.has(kind) or level < 0 or branch < 0 or (level == 1) != (branch == 0):
		return false
	var aim := DataConvert.to_float(row.get("aim", 0), INF)
	if not is_finite(aim) or aim != floorf(aim) or absf(aim) > 180.0:
		return false
	var tower := SiegeTower.new(0, catalog.towers[kind])
	tower.level = level
	return tower.read_saved_hp(row.get("hp"), catalog) > 0


static func _read_range(data: Dictionary, key: String, low: int, high: int) -> int:
	return _range(data.get(key), low, high)


static func _range(raw: Variant, low: int, high: int) -> int:
	var value := DataConvert.to_float(raw, -1.0)
	if not is_finite(value) or value != floorf(value) or value < low or value > high:
		return -1
	return int(value)


static func valid_battle(configuration: Dictionary, db: GameDB) -> bool:
	var fort: Variant = configuration.get("fort")
	if not fort is Dictionary:
		return false
	var warehouse := DataConvert.to_int((fort as Dictionary).get("warehouse")) > 0
	if not _valid_fort(fort as Dictionary, db, warehouse):
		return false
	var state := CampaignState.new(db.rules.economy)
	state.keep_rules = db.rules.keep
	state.progress_rules = db.rules.progress
	state.doctrine_rules = db.rules.doctrine
	state.doctrines = db.doctrine
	for branch in DoctrineCatalog.BRANCHES:  # the most slots and free squads a doctrine gives
		state.doctrine[branch] = DoctrineCatalog.RANKS
	state.buildings["barracks"] = db.rules.economy.max_barracks
	state.barracks_upgrades = db.rules.economy.max_barracks
	state.keep = {"garrison": KeepWorks.MAX_RANK}  # the largest roster a keep can field
	state.day = clampi(DataConvert.to_int(configuration.get("day"), 1), 1, CampaignState.MAX_DAYS)
	state.next_id = 10000
	return (
		_read_roster(configuration.get("roster"), state, db)
		and PlayerCaptainDeployment.valid(configuration, db, state)
	)
