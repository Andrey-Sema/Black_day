extends RefCounted
## Tool-only measurement. A real loss earns one +500 credit on a fresh copy of its signed
## morning; its caller supplies the count so restoring never creates an unintended extra grant.
const GRANT: int = 500
const LIMIT: int = 10
const LOST: String = "lost (C++ ran up to here)"


static func after_losses(morning: String, db: GameDB, losses: int) -> CampaignState:
	if losses <= 0 or losses > LIMIT:
		return null
	var state := CampaignCodec.decode(morning, db)
	if state == null or state.phase != CampaignState.Phase.MORNING:
		return null
	for index in losses:
		state.earn("bot_assist", GRANT)
	state.verified = false
	return state if state.audit().is_empty() else null


static func run(
	db: GameDB,
	play_day: Callable,
	story: StoryProfile,
	scene: RefCounted,
	morning: String,
	failed: String,
	battles: int
) -> String:
	var losses := 0
	var granted := 0
	var original_day := 0
	while failed.ends_with(LOST) and losses < LIMIT:
		losses += 1
		var lost_at := "raid" if failed.begins_with(" raid") else "day"
		var retry := after_losses(morning, db, losses)
		var original := CampaignCodec.decode(morning, db)
		if retry == null or original == null:
			return ": the test retry could not restore its morning"
		original_day = original.day
		granted = retry.gold - original.gold
		story.battle = retry
		scene.set("battles", battles)
		scene.set("signed_raid_night", "")
		print(
			(
				"Test retry %s d%d (%s loss): credited losses %d, cumulative +%d gold (unverified)"
				% [retry.story_id, retry.day, lost_at, losses, granted]
			)
		)
		failed = str(play_day.call(retry, scene))
	if losses > 0:
		var retries: PackedStringArray = scene.get("retries")
		retries.append("d%d %d credited loss(es), +%d gold" % [original_day, losses, granted])
		scene.set("retries", retries)
	if failed.ends_with(LOST) and losses >= LIMIT:
		failed += " (test retry limit %d)" % LIMIT
	return failed


static func report_prep(state: CampaignState, ranks: Dictionary, mana: int, gold: int) -> void:
	print(
		(
			"Bot prep %s d%d: gold %d -> %d; crystals %d -> %d; doctrines %s -> %s"
			% [state.story_id, state.day, gold, state.gold, mana, state.mana, ranks, state.doctrine]
		)
	)
