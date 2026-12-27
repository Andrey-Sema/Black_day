extends SceneTree
## Generate a real signed veteran night by successful native campaign play.
## Only existing canonical Raven Keep seed and actual legal paid commands.
const Play = preload("res://tools/act1_play.gd")


func _initialize() -> void:
	var destination := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			destination = arg.trim_prefix("--out=")
	if (
		destination.is_empty()
		or not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
		or SiegeSession.VERSION < 91
	):
		quit(2)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var play := Play.new(db)
	play.assist = false
	play.test_daily_gold = false
	play.test_retry_gold = false
	var state := play._story_from_predecessor("raven_keep").prepare(db, "raven_keep")
	ChallengeLevel.choose(state, -1)
	var passed := _earn(db, play, state, destination)
	quit(0 if passed else 1)


# gdlint: disable=max-returns
static func _earn(db: GameDB, play: Play, state: CampaignState, destination: String) -> bool:
	if not HeroProgress.equip(state, 10, HeroProgress.Gear.SWORD, db).is_empty():
		return false
	while state.day <= 3 and state.phase != CampaignState.Phase.VICTORY:
		var night := state.phase == CampaignState.Phase.NIGHT
		var hero := PlayerCaptainRoster.squad_row(state, 10)
		var xp := DataConvert.to_int(hero.get("xp"))
		if (
			night
			and CampaignBattle.raid_due(state)
			and HeroProgress.level(xp, db.rules.progress) >= db.rules.heroes.veteran_level
		):
			if (
				HeroProgress.mastery(hero) != HeroProgress.Mastery.UNDECIDED
				or state.gold < HeroProgress.gear_cost(db, HeroProgress.Gear.SEAL)
			):
				return false
			var saved := CampaignCodec.encode(state)
			var restored := CampaignCodec.decode(saved, db, false, true)
			if restored == null or not restored.verified or not restored.audit().is_empty():
				return false
			var target := FileAccess.open(destination, FileAccess.WRITE)
			if target == null:
				return false
			target.store_string(saved)
			print(
				"EARNED_VETERAN_NIGHT ",
				JSON.stringify(
					{
						"day": state.day,
						"xp": xp,
						"gold": state.gold,
						"seed": state.seed_value,
						"hero": hero,
						"source_sha256": saved.sha256_text()
					}
				)
			)
			return true
		if night and not CampaignBattle.raid_due(state):
			if not state.advance():
				return false
			continue
		if not night:
			var branch := "war" if state.day % 2 else "castle"
			Doctrine.buy(state, db, branch)
			StoryBot.prepare(db, state)
		state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
		if state == null or not state.verified or not state.audit().is_empty():
			return false
		var day := state.day
		var report := Play.DayReport.new()
		var result := play._battle(state, night, Play.Scene.new(), report)
		print(
			"EARNED_VETERAN_PREREQUISITE ",
			JSON.stringify(
				{
					"day": day,
					"raid": night,
					"native_ticks": report.native_ticks,
					"status": result,
					"verified": state.verified,
					"audit": state.audit()
				}
			)
		)
		if not result.is_empty() or not state.verified or not state.audit().is_empty():
			return false
	return false
