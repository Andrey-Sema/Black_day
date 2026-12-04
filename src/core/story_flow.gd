class_name StoryFlow
extends RefCounted

const PHASE := CampaignState.Phase
const DIRECTORY: String = "user://black-day-profile-%s.json"

var profile := StoryProfile.new()
var open: bool = true
var assault_requested: bool = false
var notice: String = ""
var dirty: bool = true
var options: GameOptions
var _db: GameDB
var _active_profile: StoryProfile
var _requests: Array[PackedStringArray] = []


func bind(db: GameDB) -> void:
	_db = db
	_open_profile("default")


func request(action: String, value: String) -> void:
	_requests.append(PackedStringArray([action, value]))


func process(campaign: CampaignFlow) -> bool:
	var rebuilt := false
	var requests := _requests
	_requests = []
	for item in requests:
		var action := item[0]
		var value := item[1]
		match action:
			"assault":
				assault_requested = true
			"open":
				open = true
			"close":
				open = false
			"profile":
				_open_profile(value)
			"deploy":
				rebuilt = _deploy(campaign, value) or rebuilt
			"research", "relic", "specialty", "keep":
				_upgrade(action, value)
		dirty = true
	return rebuilt


func sync(state: CampaignState, changed: bool) -> void:
	if (
		state.story_id.is_empty()
		or not changed
		or _active_profile != profile
		or not _belongs(state)
	):
		return
	profile.battle = state
	if state.phase == PHASE.VICTORY:
		if profile.record_victory(_db):
			PlatformProgress.record_mission(profile, _db.story)
			_save("Stage completed and saved.")
			open = true
	elif state.phase == PHASE.MORNING:
		_save("Profile checkpoint saved.")
	dirty = true


## A campaign battle restored from a save: it continues the open profile's battle of the
## same scene. A [param state] that failed to decode starts nothing.
func adopt(campaign: CampaignFlow, state: CampaignState, retry: String) -> void:
	if state == null:
		return
	campaign.state = state
	campaign.retry = retry
	campaign.notice = ""
	if (
		not state.story_id.is_empty()
		and profile.battle != null
		and profile.battle.story_id == state.story_id
	):
		profile.battle = state
		_active_profile = profile


## The story battle of the open profile that is not won yet, or "" (for "Continue").
func unfinished() -> String:
	if profile.battle == null or profile.battle.phase == PHASE.VICTORY:
		return ""
	return profile.battle.story_id


func can_return(state: CampaignState) -> bool:
	return _active_profile == profile and not state.story_id.is_empty() and _belongs(state)


func can_resume(state: CampaignState) -> bool:
	return (
		state.story_id.is_empty()
		or (_belongs(state) and unfinished() == state.story_id and state.day >= profile.battle.day)
	)


func _belongs(state: CampaignState) -> bool:
	return profile.battle != null and profile.battle.story_id == state.story_id


func _deploy(campaign: CampaignFlow, id: String) -> bool:
	if (
		profile.battle != null
		and profile.battle.story_id == id
		and profile.battle.phase != PHASE.VICTORY
	):
		if campaign.state == profile.battle and _active_profile == profile:
			open = false
			return false
	else:
		if profile.prepare(_db, id) == null:
			notice = "Choose an available route."
			return false
		if options != null:
			profile.battle.challenge = options.challenge
			profile.battle.oaths |= options.oaths
		_save("Route selected and saved.")
	_active_profile = profile
	campaign.state = profile.battle
	campaign.notice = ""
	campaign.retry = ""
	open = false
	return true


func _upgrade(action: String, value: String) -> void:
	if profile.battle != null and profile.battle.phase != PHASE.VICTORY:
		notice = "Choose campaign upgrades between encounters."
		return
	var changed := false
	match action:
		"research":
			changed = profile.research(_db.story, value)
		"relic":
			changed = profile.equip(value)
		"specialty":
			changed = profile.specialize(_db.story, value)
		"keep":
			changed = profile.upgrade_keep(_db.rules.keep, _db.story, value)
	if changed:
		_save("Profile updated.")
	else:
		notice = "This option is unavailable."


func _open_profile(raw_name: String) -> void:
	var label := raw_name.strip_edges().to_lower().replace(" ", "_")
	if not StoryCatalog.valid_id(label):
		notice = "Use up to 28 letters, numbers or underscores."
		return
	var path := DIRECTORY % label
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > 512 * 1024:
			notice = "Checkpoint cannot be read."
			return
		var text := file.get_as_text()
		var restored := StoryCodec.decode(text, _db)
		if restored == null or restored.name != label:
			notice = "Checkpoint is invalid."
			return
		if not SaveJournal.is_latest(path, text):
			restored.verified = false  # an older profile put back (SaveJournal)
		profile = restored
		notice = "Profile loaded."
	else:
		profile = StoryProfile.new()
		profile.name = label
		_save("Profile created.")


func _save(message: String) -> void:
	var error := SaveJournal.write(DIRECTORY % profile.name, StoryCodec.encode(profile))
	notice = message if error == OK else "Could not save profile (%s)." % error_string(error)
