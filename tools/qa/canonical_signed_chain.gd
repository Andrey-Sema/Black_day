extends SceneTree
## Natural later days: a verified authored campaign, real native holds, actual
## next mornings and due night raids, ordinary legal actions, no test funding.
## --case=scene --days=3 --level=-1
## A verified native defeat ends that particular route; later days are not covered.
const Play = preload("res://tools/act1_play.gd")


func _initialize() -> void:
	var scene := "raven_keep"
	var days := 3
	var level := -1
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--case="):
			scene = arg.trim_prefix("--case=")
		elif arg.begins_with("--days="):
			days = clampi(arg.trim_prefix("--days=").to_int(), 1, 4)
		elif arg.begins_with("--level="):
			level = clampi(arg.trim_prefix("--level=").to_int(), -1, 1)
		else:
			quit(2)
			return
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
	):
		quit(1)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if scene not in db.story.order or db.story.is_assault(scene):
		quit(2)
		return
	var play := Play.new(db)
	play.assist = false
	play.test_daily_gold = false
	play.test_retry_gold = false
	var state := play._story_from_predecessor(scene).prepare(db, scene)
	if state == null:
		quit(1)
		return
	ChallengeLevel.choose(state, level)
	var result := _chain(db, play, state, days)
	print("CHAIN_TOTAL ", JSON.stringify(result))
	quit(0 if result["status"] in ["completed", "defeat"] else 1)


# gdlint: disable=max-returns
static func _chain(db: GameDB, play: Play, state: CampaignState, days: int) -> Dictionary:
	var summary := {
		"scene": state.story_id,
		"challenge": state.challenge,
		"completed_battles": 0,
		"status": "setup_failed"
	}
	var last := mini(days, state.duration)
	while state.day <= last and state.phase != CampaignState.Phase.VICTORY:
		var raid := state.phase == CampaignState.Phase.NIGHT
		if raid and not CampaignBattle.raid_due(state):
			if not state.advance():
				return summary
			continue
		var actions := _paid_choices(db, state)
		if not raid:
			StoryBot.prepare(db, state)
		var signed := CampaignCodec.encode(state)
		state = CampaignCodec.decode(signed, db, false, true)
		if state == null or not state.verified or not state.audit().is_empty():
			summary["detail"] = "could not reopen normal dawn/night"
			return summary
		var record := Play.DayReport.new()
		var trial := Play.Scene.new()
		var row := {
			"scene": state.story_id,
			"challenge": state.challenge,
			"day": state.day,
			"raid": raid,
			"campaign_seed": state.seed_value,
			"signed_sha256": signed.sha256_text(),
			"actions": actions,
			"gold": state.gold,
			"roster": state.roster.size()
		}
		var result := play._battle(state, raid, trial, record)
		row["native_ticks"] = record.native_ticks
		row["ticks"] = record.tick
		row["admitted"] = record.admitted
		row["status"] = "held" if result.is_empty() else result
		row["receipt_verified"] = state.verified and state.audit().is_empty()
		print("CHAIN_BATTLE ", JSON.stringify(row))
		if not result.is_empty():
			summary["status"] = (
				"defeat" if result == Play.LOST and row["receipt_verified"] else "failure"
			)
			summary["detail"] = result
			if summary["status"] == "defeat":
				summary["completed_battles"] = DataConvert.to_int(summary["completed_battles"]) + 1
			return summary
		if not row["receipt_verified"]:
			summary["detail"] = "receipt did not verify"
			return summary
		summary["completed_battles"] = DataConvert.to_int(summary["completed_battles"]) + 1
	summary["status"] = "completed"
	summary["final_day"] = state.day
	return summary


static func _paid_choices(db: GameDB, state: CampaignState) -> Array:
	var actions := []
	var gear := HeroProgress.Gear.SEAL if state.day % 2 == 0 else HeroProgress.Gear.SWORD
	var hero := PlayerCaptainRoster.squad_row(state, 10)
	var wanted := DataConvert.to_int(hero.get("gear")) != gear
	if wanted:
		var before := state.gold
		var notice := HeroProgress.equip(state, 10, gear, db)
		actions.append(["gear", gear, notice, before - state.gold])
	if (
		HeroProgress.mastery(hero) == HeroProgress.Mastery.UNDECIDED
		and (
			HeroProgress.level(DataConvert.to_int(hero.get("xp")), db.rules.progress)
			>= db.rules.heroes.veteran_level
		)
	):
		actions.append(["inspiring", HeroProgress.choose_mastery(state, 10, "inspiring", db)])
	if state.phase == CampaignState.Phase.MORNING:
		var branch := "war" if state.day % 2 else "castle"
		var before := state.mana
		actions.append(["doctrine", branch, Doctrine.buy(state, db, branch), before - state.mana])
	return actions
