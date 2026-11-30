extends TestCase
## Anti-cheat: signed saves, the gold ledger audit, runtime checks against memory editing,
## signed achievements and replay-verified records.

const Progress = preload("res://src/core/platform_progress.gd")
const ACHIEVEMENTS: String = "user://test-integrity-achievements.json"
const RECORDS: String = "user://test-integrity-records.json"

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_honest_economy_passes_the_audit_and_survives_a_save() -> void:
	var state := _campaign()
	assert_empty(state.audit())
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null)
	assert_true(loaded.verified)
	assert_eq(loaded.ledger.total(), loaded.gold)


## Prisoners are ransomed at dawn by themselves (they used to be lost when nobody clicked
## "Ransom"), once a day in the ledger even if the day's ransom was already taken.
func test_dawn_ransoms_the_prisoners_once() -> void:
	var state := CampaignState.start(db, 55, 1, 0)
	state.phase = CampaignState.Phase.NIGHT
	state.prisoners = 4
	var gold := state.gold
	assert_true(state.advance())
	var paid := 4 * state.economy.ransom_per_prisoner
	assert_eq(state.prisoners, 0)
	var first_line := state.summary.get_slice("\n", 0)
	assert_true(first_line.ends_with("ransom %d gold" % paid), state.summary)
	assert_eq(state.ledger.entries[1], {"day": 1, "reason": "ransom", "amount": paid})
	assert_true(state.gold > gold)
	state.phase = CampaignState.Phase.NIGHT
	state.prisoners = 2
	assert_eq(state.ransom(), 2 * state.economy.ransom_per_prisoner, "taken by hand")
	assert_true(state.advance())
	assert_eq(state.ransom(), 0, "nothing left, and nothing more written")
	assert_empty(state.audit(), "one ransom entry a day")


func test_hand_edited_save_is_rejected() -> void:
	var root: Dictionary = JSON.parse_string(CampaignCodec.encode(_campaign()))
	(root["state"] as Dictionary)["gold"] = 1250
	assert_eq(CampaignCodec.decode(JSON.stringify(root), db), null, "signature no longer holds")


func test_forged_signature_cannot_inflate_gold() -> void:
	var state := _campaign()
	assert_eq(_forge(state, func(data: Dictionary) -> void: data["gold"] = 1250), null)
	var limit := state.economy.gold_limit  # a reward that alone tops the treasury cap
	var huge_reward := func(data: Dictionary) -> void:
		(data["ledger"] as Array).append([1, "assault", limit])
		data["gold"] = DataConvert.to_int(data["gold"]) + limit
	assert_eq(_forge(state, huge_reward), null, "a reward past gold_limit")
	var double_income := func(data: Dictionary) -> void:
		(data["ledger"] as Array).append([1, "income", 100])
		(data["ledger"] as Array).append([1, "income", 100])
		data["gold"] = DataConvert.to_int(data["gold"]) + 200
	assert_eq(_forge(state, double_income), null, "income twice on one day")
	var refund := func(data: Dictionary) -> void:
		(data["ledger"] as Array).append([1, "hire", 300])
		data["gold"] = DataConvert.to_int(data["gold"]) + 300
	assert_eq(_forge(state, refund), null, "spending never adds gold")
	var second_start := func(data: Dictionary) -> void:
		(data["ledger"] as Array).append([1, "start", 675])
		data["gold"] = DataConvert.to_int(data["gold"]) + 675
	assert_eq(_forge(state, second_start), null, "one opening entry")


## Regression: ransoming the day's prisoners, beating the night raid and ransoming its prisoners
## wrote two "ransom" entries on one day, which the audit took for a forgery: an honest
## campaign became unverified for good. A ransom without prisoners must write nothing.
func test_ransom_after_a_night_raid_keeps_the_campaign_verified() -> void:
	var state := CampaignState.start(db, 56, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	state.phase = CampaignState.Phase.NIGHT
	state.prisoners = 3
	var price := state.economy.ransom_per_prisoner
	assert_eq(state.ransom(), 3 * price, "the day's prisoners")
	var entries := state.ledger.entries.size()
	assert_eq(state.ransom(), 0, "a second press")
	assert_eq(state.ledger.entries.size(), entries, "nothing to ransom: no ledger entry")
	assert_true(CampaignBattle.begin(state, true), "the night raid")
	state.phase = CampaignState.Phase.NIGHT  # as CampaignBattle.settle() after a won raid
	state.earn("raid", state.economy.raid_reward)
	state.prisoners = 2
	assert_eq(state.ransom(), 2 * price, "the raid's prisoners")
	assert_empty(state.audit())
	assert_true(state.advance())
	assert_true(state.verified, "an honest night stays verified")
	var forged := func(data: Dictionary) -> void:
		(data["ledger"] as Array).append([2, "ransom", price])
		(data["ledger"] as Array).append([2, "ransom", price])
		data["gold"] = DataConvert.to_int(data["gold"]) + 2 * price
	assert_eq(_forge(state, forged), null, "two ransoms without a raid between them")


func test_memory_edit_marks_the_campaign_unverified() -> void:
	var state := _campaign()
	state.gold += 400
	assert_false(state.check_integrity())
	state.gold -= 400
	assert_false(state.check_integrity(), "unverified is sticky")
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_false(loaded.verified, "the flag survives a save")


func test_legacy_save_loads_unverified() -> void:
	var state := _campaign()
	var root: Dictionary = JSON.parse_string(CampaignCodec.encode(state))
	var data: Dictionary = root["state"]
	data.erase("ledger")
	data.erase("verified")
	var legacy := {"version": 5, "checksum": CampaignCodec._checksum(data), "state": data}
	var loaded := CampaignCodec.decode(JSON.stringify(legacy), db)
	assert_true(loaded != null)
	assert_false(loaded.verified)
	assert_empty(loaded.audit(), "legacy opening balance explains the gold")


func test_unverified_scene_taints_the_story_profile() -> void:
	var profile := StoryProfile.new()
	profile.name = "integrity"
	var state := profile.prepare(db, db.story.start)
	assert_true(state.verified)
	state.gold += 300
	state.phase = CampaignState.Phase.VICTORY
	state.day = state.duration
	assert_true(profile.record_victory(db))
	assert_false(profile.verified)
	var next := profile.prepare(db, profile.unlocked(db.story)[0])
	assert_false(next.verified, "later scenes inherit the flag")
	var legacy := JSON.parse_string(StoryCodec.encode(profile)) as Dictionary
	var data: Dictionary = legacy["profile"]
	var old := {"version": 1, "checksum": StoryCodec._hash(data), "profile": data}
	var loaded := StoryCodec.decode(JSON.stringify(old), db)
	assert_true(loaded != null and not loaded.verified, "version 1 profiles load unverified")


func test_achievements_file_cannot_be_edited_to_unlock() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))
	var progress := Progress.new(ACHIEVEMENTS)
	progress._ready()
	assert_true(progress.award("BREACHER"))
	var root: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ACHIEVEMENTS))
	(root["unlocked"] as Array).append("ACT_5")
	_write(ACHIEVEMENTS, JSON.stringify(root))
	var edited := Progress.new(ACHIEVEMENTS)
	edited._ready()
	assert_eq(edited.unlocked.size(), 0, "an edited file is ignored entirely")
	_write(ACHIEVEMENTS, JSON.stringify({"version": 1, "unlocked": ["ACT_5"]}))
	var unsigned := Progress.new(ACHIEVEMENTS)
	unsigned._ready()
	assert_eq(unsigned.unlocked.size(), 0, "unsigned files are ignored")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))
	progress.free()
	edited.free()
	unsigned.free()


func test_untrusted_battles_and_profiles_earn_nothing() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))
	var progress := Progress.new(ACHIEVEMENTS)
	progress._ready()
	var state := _campaign()
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	world.siege.winner = 0
	progress.record_battle(world, replay, false)
	assert_eq(progress.unlocked.size(), 0)
	progress.record_battle(world, replay, true)
	assert_true(progress.unlocked.has("FIRST_DEFENSE"))
	var profile := StoryProfile.new()
	profile.completed.append(db.story.order[0])
	profile.verified = false
	var before := progress.unlocked.size()
	progress.record_mission(profile, db.story)
	assert_eq(progress.unlocked.size(), before)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))
	progress.free()


func test_endless_record_is_proven_by_its_replay() -> void:
	var replay := BattleSetup.endless_replay(910, 1, 0)
	var limit := SimWorld.TICK_RATE * 80
	var reached := RecordAudit.endless_waves(db, replay, limit)
	assert_true(reached >= 2, "the run gets past the first waves: %d" % reached)
	assert_true(RecordAudit.verify_endless(db, replay, reached, limit))
	assert_false(RecordAudit.verify_endless(db, replay, reached + 1, limit), "inflated claim")
	assert_eq(RecordAudit.endless_waves(db, BattleSetup.commander_replay(1, 1, 0), limit), 0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECORDS))
	var book := RecordBook.load_local(RECORDS)
	assert_true(book.submit_endless(reached, replay))
	assert_false(book.submit_endless(reached - 1, replay), "only a better run replaces it")
	var loaded := RecordBook.load_local(RECORDS)
	assert_eq(loaded.endless_waves, reached)
	assert_true(loaded.verify_endless(db, limit))
	var root: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RECORDS))
	(root["records"] as Dictionary)["endless_waves"] = 99
	_write(RECORDS, JSON.stringify(root))
	assert_eq(RecordBook.load_local(RECORDS).endless_waves, 0, "an edited record is dropped")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECORDS))


func _campaign() -> CampaignState:
	var state := CampaignState.start(db, 55, 1, 0)
	assert_eq(state.build(db, "market"), "")
	assert_eq(state.hire(db, &"archer"), "")
	assert_eq(state.stock("powder"), "")
	state.phase = CampaignState.Phase.NIGHT
	assert_eq(state.ransom(), 0)
	assert_true(state.advance())
	return state


## Edits the save's state with [param change] and re-signs it, as a forger with the key would.
func _forge(state: CampaignState, change: Callable) -> CampaignState:
	var root: Dictionary = JSON.parse_string(CampaignCodec.encode(state))
	var data: Dictionary = root["state"]
	change.call(data)
	var canonical: Dictionary = JSON.parse_string(JSON.stringify(data))
	root["state"] = canonical
	root["signature"] = Seal.signature_of(JSON.stringify(canonical))
	return CampaignCodec.decode(JSON.stringify(root), db)


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
