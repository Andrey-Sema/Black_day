class_name StoryFlow
extends RefCounted

const Demo = preload("res://src/core/story_demo.gd")
const PHASE := CampaignState.Phase
const DIRECTORY: String = "user://black-day-profile-%s.json"
const STRATEGIC_DIRECTORY := "user://strategic-prologue-profile-%s.json"
const STRATEGIC_BATTLE_DIRECTORY := "user://strategic-prologue-battle-%s.json"
const TEST_DIRECTORY: String = "user://test-daily-gold-profile-%s.json"

const TRIAL_DIRECTORY: String = "user://trial-profile-%s.json"
## The test mode's own profile (docs/TEST_MODE.md): never one of the player's campaigns.
const TRIAL_PROFILE: String = "test_mode"

var test_daily_gold: bool = false
var trial: bool = false

var strategic_prologue := false
var demo: bool = OS.has_feature("demo")
var profile := StoryProfile.new()
var open: bool = true
var assault_requested: bool = false
var notice: String = ""
var dirty: bool = true
var options: GameOptions
var _strategic_committed := false
var _db: GameDB
var _active_profile: StoryProfile
var _requests: Array[PackedStringArray] = []


func bind(db: GameDB) -> void:
	_db = db
	_open_profile(options.story_profile if options != null else "default")


## Explicit opt-in route, isolated from all ordinary and trial profiles.
## Switch only at the title/menu; the caller owns the live battle lifecycle.
func enable_strategic_prologue(run: String) -> bool:
	if _db == null or demo or trial or test_daily_gold or not StoryCatalog.valid_id(run):
		return false
	var previous := strategic_prologue
	var previous_profile := profile
	var previous_commit := _strategic_committed
	strategic_prologue = true
	if not _open_profile(run):
		strategic_prologue = previous
		profile = previous_profile
		_strategic_committed = previous_commit
		return false
	_requests.clear()
	_active_profile = null
	open = true
	dirty = true
	return true


func disable_strategic_prologue() -> void:
	if not strategic_prologue:
		return
	strategic_prologue = false
	_strategic_committed = false
	_requests.clear()
	_active_profile = null
	_open_profile(options.story_profile if options != null else "default")
	open = true
	dirty = true


static func strategic_battle_path(run: String) -> String:
	return STRATEGIC_BATTLE_DIRECTORY % run if StoryCatalog.valid_id(run) else ""


## Only a durably saved native final disposition may leave the prologue.
func strategic_ending() -> String:
	if not strategic_prologue or not _strategic_committed:
		return ""
	return str(profile.strategic_receipt.get("ending", ""))


func strategic_evacuation() -> StoryOperationEvacuated:
	if strategic_ending() != "evacuated":
		return null
	return StoryOperationEvacuated.read(profile.strategic_receipt.get("evacuation"))


## A single explicit preparation transaction. The UI calls this after collecting
## the simulation worker and rebuilds the preparation world on success.
func load_evacuation_cargo(campaign: CampaignFlow, gold: int, powder: int) -> bool:
	if (
		not strategic_prologue
		or campaign == null
		or _active_profile != profile
		or profile.battle != campaign.state
	):
		return false
	var before := profile.battle
	var candidate := CampaignCodec.decode(CampaignCodec.encode(before), _db)
	if not StoryOperationCargo.choose(candidate, gold, powder):
		notice = "The evacuation cargo cannot be loaded."
		return false
	profile.battle = candidate
	if not _save("Evacuation cargo loaded."):
		profile.battle = before
		return false
	campaign.state = candidate
	campaign.retry = ""
	dirty = true
	return true


## Enters or leaves the test mode: another profile in its own file.
func set_trial(on: bool) -> void:
	if trial == on or strategic_prologue:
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
				if not trial and not strategic_prologue:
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
		var last_prologue := (
			strategic_prologue and StoryOperationPrologue.is_mission(state.story_id)
		)
		if last_prologue and profile.strategic_receipt.is_empty():
			var receipt := StoryOperationPrologue.read(
				state.get_meta(StoryOperationPrologue.META, {}), state.day
			)
			if (
				receipt.is_empty()
				or receipt["ending"] != state.scene_end
				or not StoryOperationPrologue.matches_load(state, receipt)
			):
				# No map opening or secret ending from a reserve-engine verdict.
				state.phase = PHASE.DEFEAT
				notice = "The strategic prologue needs a verified native result. Retry the battle."
				state.summary = notice
				dirty = true
				return
			profile.strategic_receipt = receipt
		if profile.record_victory(_db):
			if not strategic_prologue:
				PlatformProgress.record_mission(profile, _db.story)
			var ending := _ending(state)
			if last_prologue and state.scene_end == "held":
				ending = "Secret ending (author's text pending)."
			_save(ending)
			open = true
		elif (
			last_prologue and not _strategic_committed and not profile.strategic_receipt.is_empty()
		):
			_save("Profile checkpoint saved.")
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
	if state.story_id == StoryCatalog.FIRST_WOYENS and state.scene_end == "held":
		return "The first siege is over. Woyens still stands."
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
	if (
		strategic_prologue
		and (id not in profile.prologue_path(_db.story) or not profile.strategic_receipt.is_empty())
	):
		notice = "The strategic prologue has its own route."
		return false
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
	elif not _prepare_scene(campaign, id):
		return false
	_enter(campaign)
	return true


## The same-home transfer needs the exact committed first siege, not an
## unsaved in-memory victory or another process's changed preparation.
func _prepare_scene(campaign: CampaignFlow, id: String) -> bool:
	var previous := profile.battle
	var same_keep := id == StoryCatalog.SECOND_WOYENS
	if same_keep and not _woyens_predecessor_saved():
		notice = "The first siege checkpoint changed. Reopen the expedition before continuing."
		return false
	if profile.prepare(_db, id) == null:
		notice = "Choose an available route."
		return false
	var saved := _equip(campaign)
	if same_keep and not saved:
		profile.battle = previous
		return false
	return true


func _woyens_predecessor_saved() -> bool:
	if not strategic_prologue or profile.battle == null:
		return false
	var restored := _read_profile(_profile_path(profile.name), profile.name)
	return (
		restored != null
		and restored.battle != null
		and restored.battle.story_id == StoryCatalog.FIRST_WOYENS
		and restored.battle.phase == PHASE.VICTORY
		and restored.verified
		and StoryCodec.encode(restored) == StoryCodec.encode(profile)
	)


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


func _equip(campaign: CampaignFlow) -> bool:
	profile.battle.strategic_prologue = strategic_prologue
	if options != null:
		if profile.battle.story_id == StoryCatalog.SECOND_WOYENS:
			# The full remaining treasury already belongs to this castle, not
			# the challenge-scaled grant of a newly opened story mission.
			profile.battle.challenge = clampi(options.challenge, -1, 1)
		else:
			ChallengeLevel.choose(profile.battle, options.challenge)
		profile.battle.enemy_tactics = options.enemy_tactics
		profile.battle.oaths |= options.oaths
		if profile.battle.story_assault:
			StoryAssault.fund(profile.battle, _db)
	campaign.fund_test_dawn(profile.battle)
	if campaign.test_daily_gold or campaign.trial:
		profile.verified = false
	return _save("Route selected and saved.")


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


func _open_profile(raw_name: String) -> bool:
	var label := raw_name.strip_edges().to_lower().replace(" ", "_")
	if not StoryCatalog.valid_id(label):
		notice = "Use up to 28 letters, numbers or underscores."
		return false
	var path := _profile_path(label)
	if FileAccess.file_exists(path):
		var restored := _read_profile(path, label)
		if restored == null:
			return false
		profile = restored
		_strategic_committed = strategic_prologue and not restored.strategic_receipt.is_empty()
		notice = "Profile loaded."
	else:
		profile = StoryProfile.new()
		profile.name = label
		profile.strategic_prologue = strategic_prologue
		_strategic_committed = false
		if not _save("Profile created."):
			return false
	if (
		not test_daily_gold
		and not trial
		and not strategic_prologue
		and options != null
		and options.story_profile != profile.name
	):
		options.story_profile = profile.name
		options.save_local()

	return true


func _read_profile(path: String, label: String) -> StoryProfile:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 512 * 1024:
		notice = "Checkpoint cannot be read."
		return null
	var text := file.get_as_text()
	var restored := StoryCodec.decode(text, _db)
	if restored == null or restored.name != label:
		notice = "Checkpoint is invalid."
		CampaignTrace.unread(path)
		return null
	if not SaveJournal.is_latest(path, text):
		if strategic_prologue:
			notice = "The strategic prologue checkpoint is invalid."
			return null
		restored.verified = false  # an older profile put back (SaveJournal)
	if (
		strategic_prologue != restored.strategic_prologue
		or (
			strategic_prologue
			and (
				not restored.prologue_done.is_empty()
				and StoryOperationPrologue.is_mission(restored.prologue_done[-1])
				and restored.strategic_receipt.is_empty()
			)
		)
	):
		notice = "The strategic prologue checkpoint is invalid."
		return null
	return restored


func _profile_path(label: String) -> String:
	if strategic_prologue:
		return STRATEGIC_DIRECTORY % label
	if trial:
		return TRIAL_DIRECTORY % label
	return (TEST_DIRECTORY if test_daily_gold else DIRECTORY) % label


func _save(message: String) -> bool:
	var error := SaveJournal.write(_profile_path(profile.name), StoryCodec.encode(profile))
	if strategic_prologue:
		_strategic_committed = error == OK and not profile.strategic_receipt.is_empty()
	notice = message if error == OK else "Could not save profile (%s)." % error_string(error)
	return error == OK
