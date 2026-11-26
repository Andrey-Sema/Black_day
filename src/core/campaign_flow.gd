class_name CampaignFlow
extends RefCounted

const PHASE := CampaignState.Phase

var state: CampaignState
var requests: Array[PackedStringArray] = []
var db: GameDB
var notice: String = ""
var retry: String = ""


func reset(database: GameDB, seed_id: int, menu: CommanderMenu) -> void:
	db = database
	state = CampaignState.start(db, seed_id, menu.difficulty, menu.oaths)
	requests.clear()
	retry = ""
	notice = ""


func receive(action: String, argument: String) -> void:
	requests.append(PackedStringArray([action, argument]))


func process(world: SimWorld, menu: CommanderMenu) -> bool:
	var changed := CampaignBattle.settle(state, world)
	if changed:
		notice = ""
	var queue := requests
	requests = []
	for request in queue:
		changed = _apply(request[0], request[1], menu) or changed
	return changed


func _apply(action: String, argument: String, menu: CommanderMenu) -> bool:
	match action:
		"advance":
			return _advance(menu)
		"load", "retry":
			return _restore(action)
		"hire":
			notice = state.hire(db, StringName(argument))
		"repeat_hires":
			notice = state.repeat_hires(db)
			return state.can_manage()
		"repair_all":
			notice = CampaignFort.repair_all(state, db)
			return state.can_manage()
		"dismiss":
			notice = "" if state.dismiss(argument.to_int()) else "Choose a squad to dismiss."
		"build":
			notice = state.build(db, argument)
		"gear":
			var parts := argument.split(" ")
			if parts.size() != 2:
				notice = "Choose a hero and an item."
			else:
				notice = HeroProgress.equip(state, parts[0].to_int(), parts[1].to_int(), db)
		"mastery":
			var choice := argument.split(" ")
			if choice.size() != 2:
				notice = "Choose a hero and a path."
			else:
				notice = HeroProgress.choose_mastery(state, choice[0].to_int(), choice[1], db)
		"banner":
			if state.can_manage():
				state.heraldry = clampi(argument.to_int(), 0, 3)
				notice = ""
		"stock":
			notice = state.stock(argument)
		"ransom":
			notice = "Ransom paid · +%d gold" % state.ransom()
		_:
			return false
	return state.can_manage() and notice.is_empty()


func _restore(action: String) -> bool:
	if state.has_trial(CampaignState.Trial.IRONMAN):
		notice = "Challenge: no second chances, the campaign cannot be reloaded."
		return false
	var checkpoint := action == "load"
	var restored := (
		CampaignFile.load_checkpoint(db) if checkpoint else CampaignCodec.decode(retry, db)
	)
	if restored == null:
		notice = "No readable checkpoint." if checkpoint else "No morning preparations to restore."
		return false
	state = restored
	notice = "Checkpoint loaded." if checkpoint else "Morning preparations restored."
	return true


func _advance(menu: CommanderMenu) -> bool:
	notice = ""
	if state.phase == PHASE.MORNING:
		if state.fit_count() == 0:
			notice = "Hire a fit squad before starting the battle."
			return false
		if state.day == 1 and state.story_id.is_empty():
			state.difficulty = menu.difficulty
			state.oaths = menu.oaths
			state.trials = menu.trials
		retry = CampaignCodec.encode(state)
		return CampaignBattle.begin(state, false)
	if state.phase != PHASE.NIGHT:
		return false
	if CampaignBattle.raid_due(state):
		return CampaignBattle.begin(state, true)
	state.advance()
	if state.phase == PHASE.VICTORY and state.story_id.is_empty():
		PlatformProgress.record_campaign(state)
	if not state.story_id.is_empty():
		return true
	var error := CampaignFile.save(state)
	notice = "Day saved." if error == OK else "Checkpoint write failed (%s)." % error_string(error)
	return true
