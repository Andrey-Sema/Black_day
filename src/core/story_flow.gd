class_name StoryFlow
extends RefCounted

signal music_cue(id: StringName)

const Demo = preload("res://src/core/story_demo.gd")
const PHASE := CampaignState.Phase
const DIRECTORY: String = "user://black-day-profile-%s.json"
const TEST_DIRECTORY: String = "user://test-daily-gold-profile-%s.json"

const TRIAL_DIRECTORY: String = "user://trial-profile-%s.json"
## The test mode's own profile (docs/TEST_MODE.md): never one of the player's campaigns.
const TRIAL_PROFILE: String = "test_mode"

var test_daily_gold: bool = false
var trial: bool = false

var demo: bool = OS.has_feature("demo")
var profile := StoryProfile.new()
var open: bool = true
var assault_requested: bool = false
## The post-battle story screen keeps the retreat cue until the next player action.
var retreat: bool = false
var notice: String = ""
var dirty: bool = true
var options: GameOptions
var _db: GameDB
var _active_profile: StoryProfile
var _requests: Array[PackedStringArray] = []


func bind(db: GameDB) -> void:
	_db = db
	_open_profile(options.story_profile if options != null else "default")


## Enters or leaves the test mode: another profile in its own file.
func set_trial(on: bool) -> void:
	if trial == on:
		return
	trial = on
	_requests.clear()
	if on:
		_open_profile(TRIAL_PROFILE)
	else:
		_open_profile(options.story_profile if options != null else "default")
	dirty = true


func request(action: String, value: String) -> void:
	_requests.append(PackedStringArray([action, value]))


func process(campaign: CampaignFlow) -> bool:
	var rebuilt := false
	var requests := _requests
	_requests = []
	for item in requests:
		retreat = false
		var action := item[0]
		var value := item[1]
		match action:
			"assault":
				assault_requested = not demo
			"open":
				open = true
			"close":
				open = false
			"profile":
				if not trial:
					_open_profile(value)
			"deploy":
				rebuilt = _deploy(campaign, value) or rebuilt
			"trial_scene":
				rebuilt = _open_trial(campaign, value) or rebuilt
			"decline":
				if profile.decline(_db.story, value):
					var drill := DataConvert.to_bool(_db.story.nodes[value].get("drill"))
					_save("The exercise was declined." if drill else "The captain went instead.")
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
		or (demo and not Demo.includes(_db.story, state.story_id))
	):
		return
	profile.battle = state
	if state.phase == PHASE.VICTORY:
		if profile.record_victory(_db):
			PlatformProgress.record_mission(profile, _db.story)
			_save(_ending(state))
			retreat = state.scene_end == "evacuated"
			var entry := _db.story.nodes[state.story_id]
			if state.scene_end == "won" and entry.has("success_cue"):
				music_cue.emit(StringName(str(entry["success_cue"])))
			open = true
	elif state.can_manage():
		_save("Profile checkpoint saved.")
	dirty = true


## The words for a scene just won; the prologue's have endings of their own.
static func _ending(state: CampaignState) -> String:
	if state.drill:
		return "The exercise is over. The real enemy will not be long."
	if state.scene_end == "evacuated":
		return (
			"The castle is lost, but its people live. The Union holds the walls; you hold those"
			+ " who will take them back."
		)
	if state.scene_end == "won":
		return "The road is safe again. Bruno nods: that is how it is done."
	if state.scene_end == "held" and not state.calendar.is_empty():
		return (
			"SECRET ENDING · The castle stood against the whole army of the Union. Nobody will"
			+ " believe it, and everyone will remember."
		)
	return "Stage completed and saved."


## A campaign battle restored from a save: it continues the open profile's battle of the
## same scene. A [param state] that failed to decode starts nothing.
func adopt(campaign: CampaignFlow, state: CampaignState, retry: String) -> void:
	if state == null:
		return
	campaign.state = state
	campaign.retry = retry
	campaign.notice = ""
	if not state.story_id.is_empty() and _belongs(state):
		profile.battle = state
		_active_profile = profile


## The story battle of the open profile that is not won yet, or "" (for "Continue").
func unfinished() -> String:
	if profile.battle == null or profile.battle.phase == PHASE.VICTORY:
		return ""
	var id := profile.battle.story_id
	return "" if demo and not Demo.includes(_db.story, id) else id


func groups_for(state: CampaignState) -> SquadGroupLayout:
	return _active_profile.group_layout if not battle_owner(state).is_empty() else null


## Save UI-only regrouping with the correct active story profile, not the open map's
## potentially unrelated one. The normal end-of-day checkpoint persists combat changes.
func remember_groups(state: CampaignState, layout: SquadGroupLayout) -> void:
	if battle_owner(state).is_empty():
		return
	_active_profile.group_layout = layout
	if state.can_manage() and _active_profile == profile:
		_save("Profile checkpoint saved.")


func can_return(state: CampaignState) -> bool:
	return _active_profile == profile and profile.battle == state and not unfinished().is_empty()


## Owner of the live battle (which might still be behind the map of another profile).
func battle_owner(state: CampaignState) -> String:
	if _active_profile != null and _active_profile.battle == state:
		return _active_profile.name
	return ""


## A legacy global save did not record its owner; only fall back to it when the saved
## morning matches this profile's signed checkpoint. New saves name their owner explicitly.
func can_resume(state: CampaignState, save: BattleSave) -> bool:
	if not _belongs(state) or unfinished() != state.story_id or state.day < profile.battle.day:
		return false
	if state.day == profile.battle.day and profile.battle.phase == PHASE.NIGHT:
		if state.phase != PHASE.RAID or profile.battle.raided:
			return false  # the profile has already finished this assault or raid
	if not save.profile_name.is_empty():
		return save.profile_name == profile.name
	var morning := CampaignCodec.decode(save.retry, _db)
	return morning != null and CampaignCodec.encode(morning) == CampaignCodec.encode(profile.battle)


func _belongs(state: CampaignState) -> bool:
	return profile.battle != null and profile.battle.story_id == state.story_id


func _deploy(campaign: CampaignFlow, id: String) -> bool:
	if demo and (not Demo.includes(_db.story, id) or Demo.completed(_db.story, profile)):
		notice = "This route is not available in the demo."
		return false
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
		_equip(campaign)
	_enter(campaign)
	return true


## Any scene at once, on a fresh test profile.
func _open_trial(campaign: CampaignFlow, id: String) -> bool:
	if not trial or demo:
		return false
	var opened := TrialPowers.open_scene(_db, id, TRIAL_PROFILE)
	if opened == null:
		notice = "Choose an available route."
		return false
	profile = opened
	_equip(campaign)
	_enter(campaign)
	return true


func _equip(campaign: CampaignFlow) -> void:
	if options != null:
		ChallengeLevel.choose(profile.battle, options.challenge)
		profile.battle.enemy_tactics = options.enemy_tactics
		profile.battle.oaths |= options.oaths
		if profile.battle.story_assault:
			StoryAssault.fund(profile.battle, _db)
	campaign.fund_test_dawn(profile.battle)
	if campaign.test_daily_gold or campaign.trial:
		profile.verified = false
	_save("Route selected and saved.")


func _enter(campaign: CampaignFlow) -> void:
	_active_profile = profile
	campaign.state = profile.battle
	campaign.notice = ""
	campaign.retry = ""
	open = false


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
	retreat = false
	var label := raw_name.strip_edges().to_lower().replace(" ", "_")
	if not StoryCatalog.valid_id(label):
		notice = "Use up to 28 letters, numbers or underscores."
		return
	var path := _profile_path(label)
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > 512 * 1024:
			notice = "Checkpoint cannot be read."
			return
		var text := file.get_as_text()
		var restored := StoryCodec.decode(text, _db)
		if restored == null or restored.name != label:
			notice = "Checkpoint is invalid."
			CampaignTrace.unread(path)
			return
		if not SaveJournal.is_latest(path, text):
			restored.verified = false  # an older profile put back (SaveJournal)
		profile = restored
		notice = "Profile loaded."
	else:
		profile = StoryProfile.new()
		profile.name = label
		_save("Profile created.")
	if (
		not test_daily_gold
		and not trial
		and options != null
		and options.story_profile != profile.name
	):
		options.story_profile = profile.name
		options.save_local()


func _profile_path(label: String) -> String:
	if trial:
		return TRIAL_DIRECTORY % label
	return (TEST_DIRECTORY if test_daily_gold else DIRECTORY) % label


func _save(message: String) -> void:
	var error := SaveJournal.write(_profile_path(profile.name), StoryCodec.encode(profile))
	notice = message if error == OK else "Could not save profile (%s)." % error_string(error)
