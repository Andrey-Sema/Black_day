# gdlint: disable=max-file-lines
class_name CampaignCodec
extends RefCounted
## A save of another format version does not open: the game is in development (AGENTS.md).

## Squads a save may hold above the hiring cap: the game gives some away for free.
const GIFT_SQUADS: int = 256
const VERSION: int = 15
## Phases a mid-battle save (BattleSave) may hold besides a morning or the won campaign.
const BATTLES: Array[int] = [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]

## Why the last text did not open ("" when it did): for the log and the reports.
static var trouble: String = ""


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
	if state.battle_typed_town and state.phase in BATTLES:
		data[BattleSupplies.TYPED_STORELESS_DAY_TWO] = true
	if state.battle_staffed_gate_work and state.phase == CampaignState.Phase.ASSAULT:
		data[BattleSupplies.STAFFED_GATE_WORK] = true
	if not state.expedition_front.is_empty():
		data["expedition_front"] = state.expedition_front
	if state.strategic_prologue:
		data["strategic_prologue"] = true
	if not state.evacuation_cargo.is_empty():
		data[StoryOperationCargo.KEY] = state.evacuation_cargo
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
	# An active raid must carry its true flag. Keep ordinary pre-raid and new dawn
	# saves byte-compatible; a completed/skipped raid remains marked through its night.
	if state.raided or state.phase == CampaignState.Phase.RAID:
		data["raided"] = state.raided
	var canonical := JSON.parse_string(JSON.stringify(data)) as Dictionary
	return JSON.stringify(
		{
			"version": VERSION,
			"signature": Seal.signature_of(JSON.stringify(canonical)),
			"state": canonical
		},
		"  "
	)


static func _unread(why: String) -> CampaignState:
	if trouble.is_empty():
		trouble = why
	return null


## A checkpoint holds preparations or victory; [param in_battle] also allows active battles.
static func decode(
	content: String,
	db: GameDB,
	in_battle: bool = false,
	story_checkpoint: bool = false,
	evacuated_mission: String = ""
) -> CampaignState:
	trouble = ""
	var parsed: Variant = DataConvert.parse_json(content)
	if not parsed is Dictionary:
		return _unread("not JSON")
	var root: Dictionary = parsed
	var version := DataConvert.to_int(root.get("version"))
	var raw: Variant = root.get("state")
	if version != VERSION or not raw is Dictionary:
		return _unread("another format version")
	var data: Dictionary = raw
	if not Seal.verify(JSON.stringify(data), root.get("signature")):
		return _unread("the signature does not match")
	var state := _decode_state(data, db, in_battle, story_checkpoint, evacuated_mission)
	if state == null or not state.ledger.read(data.get("ledger")):
		return _unread("the ledger or a part of the state")
	if not state.audit().is_empty():
		return _unread("the gold does not add up")
	if not _restore_raid_flag(state, data):
		return _unread("the raid phase and receipt")
	state.verified = DataConvert.to_bool(data.get("verified"))
	return state


## Before this optional flag was saved, the active phase still identified a raid,
## and even a zero-gold settled raid recorded its same-day receipt. Read the
## authenticated old records without inventing a raid on an ordinary pre-raid night.
static func _restore_raid_flag(state: CampaignState, data: Dictionary) -> bool:
	var settled := false
	for entry: Dictionary in state.ledger.entries:
		if entry["day"] == state.day and entry["reason"] == "raid":
			settled = true
			break
	var active := state.phase == CampaignState.Phase.RAID
	if data.has("raided"):
		var raw: Variant = data["raided"]
		if not raw is bool:
			return false
		state.raided = DataConvert.to_bool(raw)
	else:
		state.raided = active or settled
	# An expedition cannot have a defending raid. An ordinary new day must
	# start unraided; the ledger may of course hold yesterday's receipt.
	if (
		state.story_assault
		or state.phase in [CampaignState.Phase.MORNING, CampaignState.Phase.ASSAULT]
	):
		return not state.raided and not active and not settled
	if active:
		return state.raided and not settled
	# A quiet or test-skipped night may be marked without paying a raid reward.
	return state.raided or not settled


static func _decode_state(
	data: Dictionary, db: GameDB, in_battle: bool, story_checkpoint: bool, evacuated_mission: String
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
	SceneCalendar.bind(state, db.story)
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
		return _unread("a basic number or the phase is out of range")
	state.trials = DataConvert.to_int(data.get("trials")) & CampaignState.ALL_TRIALS
	var keep: Variant = KeepWorks.read(data.get("keep"))
	if keep == null:
		return _unread("the keep")
	state.keep = keep
	var doctrine: Variant = Doctrine.read(data.get("doctrine"))
	if doctrine == null:
		return _unread("the doctrine")
	state.doctrine = doctrine
	var boons: Variant = StoryBoons.read(data.get("boons"))  # none in saves before 0.14.0
	if boons == null:
		return _unread("the boons")
	state.boons = boons
	state.hires_today = _read_hires(data.get("hires_today"), db)
	state.hires_yesterday = _read_hires(data.get("hires_yesterday"), db)
	state.challenge = clampi(DataConvert.to_int(data.get("challenge")), -1, 1)
	state.enemy_tactics = clampi(DataConvert.to_int(data.get("enemy_tactics")), 0, 2)
	if not _read_duration(state, db):
		return _unread("the length of the campaign")
	var early := state.day != state.duration and not state.story_assault
	if phase == CampaignState.Phase.VICTORY and early:
		return _unread("a victory before the last day")
	state.phase = phase as CampaignState.Phase
	if not CastleEventRecord.restore(state, data):
		return _unread("the castle events")
	state.opening_support = DataConvert.to_int(data.get("opening_support"), 0)
	state.opening_convoy_saved = DataConvert.to_bool(data.get("opening_convoy_saved"))
	if state.opening_support not in [0, StoryOpening.SUPPLY, StoryOpening.PASS]:
		return _unread("the opening support")
	if state.story_id.is_empty() and state.opening_support != 0:
		return _unread("support outside the story")
	if state.opening_support == StoryOpening.SUPPLY and not state.story_assault:
		return _unread("a supply opening outside an assault")
	if state.opening_support == StoryOpening.PASS and state.story_assault:
		return _unread("a pass opening in an assault")
	if state.opening_convoy_saved and state.story_id != StoryOpening.SALT:
		return _unread("the convoy outside its chapter")
	if not ExpeditionFront.read(state, data, db):
		return _unread("the expedition")
	if not _read_buildings(data.get("buildings"), state) or not BarracksUpgrade.read(state, data):
		return _unread("the buildings")
	if data.has(BattleSupplies.SANCTUARY_LEVEL):
		var level := _read_range(data, BattleSupplies.SANCTUARY_LEVEL, 0, 2)
		if phase not in BATTLES or level != TownLife.sanctuary(state):
			return _unread("the sanctuary level")
		state.battle_sanctuary = level
	if data.has(BattleSupplies.TYPED_STORELESS_DAY_TWO):
		var authored: Variant = data[BattleSupplies.TYPED_STORELESS_DAY_TWO]
		if (
			not authored is bool
			or not (authored as bool)
			or phase != CampaignState.Phase.ASSAULT
			or state.story_assault
			or state.day != 2
			or state.building_count("warehouse") != 0
		):
			return _unread("the authored storeless town format")
		state.battle_typed_town = true
	# Stocks over a cap that has shrunk (a store burnt down) are trimmed, the save still opens.
	state.powder = mini(_read_range(data, "powder", 0, 100000), state.powder_cap())
	state.mana = mini(_read_range(data, "mana", 0, 100000), state.mana_cap())
	state.crystal_buys = clampi(DataConvert.to_int(data.get("crystal_buys")), 0, 10)
	if state.powder < 0 or state.mana < 0:
		return _unread("powder or mana")
	if data.has("strategic_prologue"):
		if (
			not data["strategic_prologue"] is bool
			or not data["strategic_prologue"]
			or not db.story.is_prologue(state.story_id)
		):
			return _unread("experimental prologue route")
		state.strategic_prologue = true
	if state.story_id in db.story.strategic_sieges and not state.strategic_prologue:
		return _unread("strategic Woyens siege outside experimental route")
	if data.has(StoryOperationCargo.KEY):
		state.evacuation_cargo = StoryOperationCargo.read(data[StoryOperationCargo.KEY])
		if state.evacuation_cargo.is_empty():
			return _unread("evacuation cargo")
	if not _read_roster(data.get("roster"), state, db):
		return _unread("the roster")
	if not state.captains.restore_optional(data, db, state):
		return _unread("the captains")
	var fort: Variant = data.get("fort")
	# A completed, explicitly evacuated prologue can have lost its castle.
	# The signed story outcome (not a free-standing or playable battle save)
	# identifies precisely which mission is allowed to retain a destroyed keep.
	var lost_keep := (
		story_checkpoint
		and not state.story_assault
		and state.phase == CampaignState.Phase.VICTORY
		and state.day == state.duration
		and not evacuated_mission.is_empty()
		and db.story != null
		and state.story_id == evacuated_mission
		and db.story.is_prologue(state.story_id)
		and DataConvert.to_int(SceneCalendar.terms(state, state.day).get("exit_at")) > 0
	)
	if (
		not fort is Dictionary
		or not _valid_fort(fort as Dictionary, db, state.buildings.has("warehouse"), lost_keep)
	):
		return _unread("the fort")
	state.fort = fort
	var sections: Array = state.fort["walls"]
	if data.has("assault_intel") and data["assault_intel"] is Dictionary:
		var intel := AssaultIntel.read(data["assault_intel"], sections.size())
		if not intel.lanes.is_empty():
			state.assault_intel = intel.write()
	state.fort_plan = _read_plan(data.get("plan"), db, state.fort)
	if not _read_settlement(data, state):
		return _unread("the settlement")
	if data.has("town") and not TownLife.read(state, data["town"]):
		return _unread("the town")
	if not _read_staffed_gate_work(state, data):
		return _unread("the authored staffed gate work")
	if (
		state.day == 1
		and not state.story_id.is_empty()
		and state.story_id != StoryCatalog.SECOND_WOYENS
	):
		state.hungry = false  # applies to already-started story stages saved before rations
	if state.story_assault and not DataConvert.to_bool(data.get("expedition")):
		if state.phase == CampaignState.Phase.MORNING:
			StoryAssault.fund(state, db)
	return state


## This optional signed fact is checked only after the town's crew has been decoded.
static func _read_staffed_gate_work(state: CampaignState, data: Dictionary) -> bool:
	if not data.has(BattleSupplies.STAFFED_GATE_WORK):
		return true
	var authored: Variant = data[BattleSupplies.STAFFED_GATE_WORK]
	if (
		not authored is bool
		or not (authored as bool)
		or state.phase != CampaignState.Phase.ASSAULT
		or state.battle_typed_town
		or not CampaignSmithy.staffed(state)
	):
		return false
	state.battle_staffed_gate_work = true
	return true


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
	var castle := DataConvert.to_int((raw as Dictionary).get(CampaignFort.CASTLE, 0))
	return {CampaignFort.CASTLE: castle, "towers": towers, "traps": traps, "works": works}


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
	# Relief and gifts join a full keep too (CampaignEvents.arrive, CastleSiegeEvents.settle).
	if rows.size() > limit + GIFT_SQUADS:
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


static func _valid_fort(data: Dictionary, db: GameDB, warehouse: bool, lost_keep := false) -> bool:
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
			or section.gate
			or _range(levels[key], 2, 2) < 0
		):
			return false
	for section in segments:
		var full := section.max_hp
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
		if _read_range(data, "keep_hp", 0 if lost_keep else 1, roundi(full)) < 0:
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
	if hp.size() != ring.pieces.size():
		return false
	var towers: Dictionary = fort["towers"]
	for i in ring.pieces.size():
		var section := ring.pieces[i]
		var bonus := _wall_tower_bonus(siege, section, towers)
		bonus += CampaignPerimeter.level_bonus(siege, fort, section.index)
		if _range(hp[i], 0, section.max_hp + bonus) < 0:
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
		if (
			DataConvert.to_bool(row.get("in_wall"))
			and DataConvert.to_int(row.get("hp")) > 0
			and catalog.towers.has(kind)
		):
			return catalog.towers[kind].hp
	return 0


static func _valid_emplacements(towers: Dictionary, traps: Dictionary, siege: SiegeBattle) -> bool:
	var count := siege.fortress.segments.size()
	var sites: Dictionary[int, bool] = {}
	for key: String in towers:
		var raw: Variant = towers[key]
		if not raw is Dictionary or not _valid_tower(raw as Dictionary, siege.catalog):
			return false
		var row: Dictionary = raw
		var site := CampaignFort.site_of(siege.fortress, key, row)
		if site < 0 or sites.has(site) or not _valid_wall_tower(row, siege, site):
			return false
		sites[site] = true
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
		and siege.catalog.towers.has(kind)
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
	return tower.read_saved_hp(row.get("hp"), catalog) >= 0


static func _read_range(data: Dictionary, key: String, low: int, high: int) -> int:
	return _range(data.get(key), low, high)


static func _range(raw: Variant, low: int, high: int) -> int:
	var value := DataConvert.to_float(raw, -1.0)
	if not is_finite(value) or value != floorf(value) or value < low or value > high:
		return -1
	return int(value)


static func valid_battle(configuration: Dictionary, db: GameDB) -> bool:
	trouble = "the fort"
	var fort: Variant = configuration.get("fort")
	if not fort is Dictionary:
		return false
	var warehouse := DataConvert.to_int((fort as Dictionary).get("warehouse")) > 0
	if not _valid_fort(fort as Dictionary, db, warehouse):
		return false
	trouble = "the roster"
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
	if not _read_roster(configuration.get("roster"), state, db):
		return false
	trouble = "the captains"
	if not PlayerCaptainDeployment.valid(configuration, db, state):
		return false
	trouble = ""
	return true
