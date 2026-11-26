class_name StoryCodec
extends RefCounted

const VERSION: int = 1


static func encode(profile: StoryProfile) -> String:
	var data := {
		"name": profile.name,
		"completed": Array(profile.completed),
		"choices": Array(profile.choices),
		"relics": Array(profile.relics),
		"equipped": profile.equipped,
		"specialty": profile.specialty,
		"battle": CampaignCodec.encode(profile.battle) if profile.battle != null else "",
	}
	return JSON.stringify({"version": VERSION, "checksum": _hash(data), "profile": data}, "  ")


static func decode(text: String, db: GameDB) -> StoryProfile:
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		return null
	var root: Dictionary = raw
	if DataConvert.to_int(root.get("version")) != VERSION or not root.get("profile") is Dictionary:
		return null
	var data: Dictionary = root["profile"]
	if str(root.get("checksum", "")) != _hash(data):
		return null
	var profile := StoryProfile.new()
	profile.name = str(data.get("name", ""))
	if not StoryCatalog.valid_id(profile.name):
		return null
	if not _route(profile, data, db.story) or not _unlocks(profile, data, db.story):
		return null
	var saved := str(data.get("battle", ""))
	if not saved.is_empty():
		profile.battle = CampaignCodec.decode(saved, db)
		if not _valid_battle(profile, db.story):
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
		return not profile.completed.is_empty() and mission == profile.completed[-1]
	return mission in profile.unlocked(catalog)


static func _hash(data: Dictionary) -> String:
	return JSON.stringify(data).sha256_text()
