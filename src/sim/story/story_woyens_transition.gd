extends RefCounted
## The second Woyens siege is another authored operation at the same home.
## Unlike a normal route move, neither the fortress nor its people are replaced.
## Only mission-local time, the hostile camp and daily limits begin a new cycle.


static func continue_at_home(before: CampaignState, db: GameDB) -> CampaignState:
	if (
		before == null
		or not before.strategic_prologue
		or before.story_id != StoryCatalog.FIRST_WOYENS
		or before.phase != CampaignState.Phase.VICTORY
		or before.day != before.duration
		or not before.verified
		or before.tampered()
		or not before.audit().is_empty()
		or not db.story.nodes.has(StoryCatalog.SECOND_WOYENS)
	):
		return null
	var state := CampaignCodec.decode(CampaignCodec.encode(before), db, false, true)
	if state == null:
		return null
	var node := db.story.nodes[StoryCatalog.SECOND_WOYENS]
	state.story_id = StoryCatalog.SECOND_WOYENS
	state.seed_value = DataConvert.to_int(node["seed"])
	state.duration = DataConvert.to_int(node["days"])
	state.days_before += before.day
	state.day = 1
	state.phase = CampaignState.Phase.MORNING
	state.scene_end = ""
	state.summary = ""
	state.last_rating = -1
	state.raided = false
	SceneCalendar.bind(state, db.story)
	# The exact signed closing treasury becomes the next opening balance. No
	# route reward, fresh grant, relief army, stores or newly restored castle.
	state.open_balance("carry", before.gold)
	_rebase_daily_state(state, before, db)
	# The later force has its own encampment and reconnaissance.
	state.assault_intel = {}
	state.enemy_camp = {}
	# Make the same state the checkpoint decoder will admit after a cold exit.
	return CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)


## Day counters in the existing save format are local to a mission. Preserve
## the wounded people, named officers, castle event history and physical works,
## while translating their remaining deadlines into the next three days.
static func _rebase_daily_state(state: CampaignState, before: CampaignState, db: GameDB) -> void:
	var elapsed := before.day
	state.hires_yesterday = (
		(before.hires_today if not before.hires_today.is_empty() else before.hires_yesterday)
		. duplicate()
	)
	state.hires_today = PackedStringArray()
	state.crystal_buys = 0
	state.mercenaries_today = 0
	for row: Dictionary in state.roster:
		row.erase(Tiltyard.PROMOTED_DAY)
		var wounded: Array = row["wounded"]
		for index in wounded.size():
			wounded[index] = maxi(1, DataConvert.to_int(wounded[index]) - elapsed)
	state.captains = PlayerCaptainRoster.new()
	state.captains.copy_to_next_scene(before.captains, db, before)
	for kind: String in state.idle_buildings.keys():
		var deadline := DataConvert.to_int(state.idle_buildings[kind]) - elapsed
		if deadline <= 0:
			state.idle_buildings.erase(kind)
		else:
			state.idle_buildings[kind] = deadline
	# A one-shot guard and previous breaches remain known at this same castle.
	# Only per-day event stamps start again with the mission's local calendar.
	state.castle_event_record.cavalry_day = 0
	state.castle_event_record.gold_day = 0
