class_name StoryCodec
extends RefCounted
## Story profiles. Version 2 files are signed (Seal); version 1 files (plain SHA-256) still
## load as unverified profiles, which earn no achievements and no records.

const VERSION: int = 4
const FIRST_SIGNED: int = 2


static func encode(profile: StoryProfile) -> String:
	var data := {
		"name": profile.name,
		"group_layout": profile.group_layout.to_dict(),
		"completed": Array(profile.completed),
		"opening_pending": profile.opening_pending,
		"prologue_done": Array(profile.prologue_done),
		"prologue_end": profile.prologue_end,
		"choices": Array(profile.choices),
		"relics": Array(profile.relics),
		"equipped": profile.equipped,
		"specialty": profile.specialty,
		"keep": profile.keep,
		"battle": CampaignCodec.encode(profile.battle) if profile.battle != null else "",
		"verified": profile.verified,
	}
	if profile.strategic_prologue:
		data["strategic_prologue"] = true
	if not profile.strategic_receipt.is_empty():
		data["strategic_receipt"] = profile.strategic_receipt
	# Godot reads JSON numbers as floats: sign what decode() will see (keep ranks are numbers).
	var canonical := JSON.parse_string(JSON.stringify(data)) as Dictionary
	return JSON.stringify(
		{
			"version": VERSION,
			"signature": Seal.signature_of(JSON.stringify(canonical)),
			"profile": canonical
		},
		"  "
	)


static func decode(text: String, db: GameDB) -> StoryProfile:
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		return null
	var root: Dictionary = raw
	var version := DataConvert.to_int(root.get("version"))
	if version < 1 or version > VERSION or not root.get("profile") is Dictionary:
		return null
	var data: Dictionary = root["profile"]
	if version >= FIRST_SIGNED:
		if not Seal.verify(JSON.stringify(data), root.get("signature")):
			return null
	elif str(root.get("checksum", "")) != _hash(data):
		return null
	var profile := StoryProfile.new()
	if data.has("strategic_prologue"):
		if (
			version != VERSION
			or not data["strategic_prologue"] is bool
			or not data["strategic_prologue"]
		):
			return null
		profile.strategic_prologue = true
	profile.verified = version >= FIRST_SIGNED and DataConvert.to_bool(data.get("verified"))
	profile.name = str(data.get("name", ""))
	if not StoryCatalog.valid_id(profile.name):
		return null
	profile.group_layout = SquadGroupLayout.read(data.get("group_layout"))
	if not _route(profile, data, db.story) or not _unlocks(profile, data, db.story):
		return null
	if not _prologue(profile, data, db.story):
		return null
	profile.opening_pending = DataConvert.to_int(data.get("opening_pending"), 0)
	if (profile.opening_pending & ~StoryOpening.ALL) != 0:
		return null
	if (
		(profile.opening_pending & StoryOpening.SUPPLY) != 0
		and StoryOpening.SALT not in profile.completed
	):
		return null
	if (
		(profile.opening_pending & StoryOpening.PASS) != 0
		and StoryOpening.RIDGE not in profile.completed
	):
		return null
	var keep: Variant = KeepWorks.read(data.get("keep"))
	if keep == null:
		return null
	profile.keep = keep
	if KeepWorks.spent(db.rules.keep, profile.keep) > profile.renown_earned(db.story):
		return null  # more upgrades than the won scenes paid for
	var saved := str(data.get("battle", ""))
	if not saved.is_empty():
		var evacuated := ""
		if profile.prologue_end == "evacuated" and not profile.prologue_done.is_empty():
			evacuated = profile.prologue_done[-1]
		profile.battle = CampaignCodec.decode(saved, db, false, true, evacuated)
		if (
			not _valid_battle(profile, db.story)
			or profile.strategic_prologue != profile.battle.strategic_prologue
			or (not profile.strategic_prologue and not profile.battle.evacuation_cargo.is_empty())
		):
			return null
	if not _valid_prologue(profile, db.story):
		return null
	if profile.strategic_prologue and not profile.completed.is_empty():
		return null
	if data.has("strategic_receipt"):
		if not profile.strategic_prologue:
			return null
		if (
			profile.battle == null
			or not StoryOperationPrologue.is_mission(profile.battle.story_id)
			or profile.battle.phase != CampaignState.Phase.VICTORY
			or profile.battle.evacuation_cargo.is_empty()
		):
			return null
		profile.strategic_receipt = StoryOperationPrologue.read(
			data["strategic_receipt"], profile.battle.day
		)
		if (
			profile.strategic_receipt.is_empty()
			or profile.strategic_receipt["ending"] != profile.prologue_end
			or not StoryOperationPrologue.matches_load(profile.battle, profile.strategic_receipt)
			or not profile.completed.is_empty()
		):
			return null
	if StoryCatalog.SECOND_WOYENS in profile.prologue_done and profile.strategic_receipt.is_empty():
		return null
	if (
		StoryCatalog.FIRST_WOYENS in profile.prologue_done
		and StoryCatalog.SECOND_WOYENS not in profile.prologue_done
		and not profile.prologue_end.is_empty()
	):
		return null
	return profile


static func _route(profile: StoryProfile, data: Dictionary, catalog: StoryCatalog) -> bool:
	var raw: Variant = data.get("completed")
	if not raw is Array:
		return false
	for value: Variant in raw:
		var id := str(value)
		if id not in profile.unlocked(catalog):
			return false
		profile.completed.append(id)
	return true


static func _prologue(profile: StoryProfile, data: Dictionary, catalog: StoryCatalog) -> bool:
	var raw: Variant = data.get("prologue_done", [])
	if not raw is Array:
		return false
	for value: Variant in raw:
		if not catalog.is_prologue(str(value)):
			return false
		profile.prologue_done.append(str(value))
	profile.prologue_end = str(data.get("prologue_end", "")).left(16)
	return true


## The signed campaign battle is decoded before choosing the old/new route.
## A previous union_siege checkpoint cannot be relabelled as the new second.
static func _valid_prologue(profile: StoryProfile, catalog: StoryCatalog) -> bool:
	var path := profile.prologue_path(catalog)
	for index in profile.prologue_done.size():
		if index >= path.size() or profile.prologue_done[index] != path[index]:
			return false
	return true


static func _unlocks(profile: StoryProfile, data: Dictionary, catalog: StoryCatalog) -> bool:
	var choices: Variant = data.get("choices")
	var relics: Variant = data.get("relics")
	if not choices is Array or not relics is Array:
		return false
	for option: Variant in choices:
		if not profile.research(catalog, str(option)):
			return false
	for value: Variant in relics:
		var id := str(value)
		if not catalog.relics.has(id) or profile.relics.has(id):
			return false
		profile.relics.append(id)
	var equipped := str(data.get("equipped", ""))
	var specialty := str(data.get("specialty", ""))
	return (
		(equipped.is_empty() or profile.equip(equipped))
		and (specialty.is_empty() or profile.specialize(catalog, specialty))
	)


static func _valid_battle(profile: StoryProfile, catalog: StoryCatalog) -> bool:
	if profile.battle == null:
		return false
	var mission := profile.battle.story_id
	if profile.battle.phase == CampaignState.Phase.VICTORY:
		var last := profile.completed if not profile.completed.is_empty() else profile.prologue_done
		return not last.is_empty() and mission == last[-1]
	return profile.available(catalog, mission)


## Integrity hash of version 1 profiles, kept to read them.
static func _hash(data: Dictionary) -> String:
	return JSON.stringify(data).sha256_text()
