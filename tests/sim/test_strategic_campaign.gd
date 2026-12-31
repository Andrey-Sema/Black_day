extends TestCase
## The door of the strategic mode: a chapter written as data, one campaign from the map to
## a battle and back. The battles here are short ones of the test's own.

const RUN := "test_strategic_campaign"
const Store = preload("res://src/core/story_campaign_checkpoint.gd")

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func after_each() -> void:
	for slot: String in ["loop", "lost", "taken", "people", "rich"]:
		var path := ProjectSettings.globalize_path(Store.slot_path(RUN, slot))
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _source() -> Dictionary:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	data.erase("retinue")  # This fixture exercises the prior explicit P2 path.
	return data


## The written chapter with fixed purses and one-minute battles that [param men] attack.
func _chapter(men: int) -> StrategicChapter:
	var data := _source()
	data["stocks"]["player_gold"]["gold"] = 1000
	for mission: String in data["permits"]:
		data["permits"][mission]["amounts"] = {"gold": 100, "powder": 10}
	for row: Dictionary in data["entries"]:
		row["calendar"] = [
			{
				"day": 1,
				"clock": 60,
				"vanguard": 0,
				"crowd": 100,
				"marches": [{"at": 55, "from": "east", "kind": "militia", "men": men}]
			}
		]
	return StrategicChapter.parse(JSON.stringify(data), _db)


func _fight_out(campaign: StrategicCampaign) -> void:
	for i in 40:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			return
		campaign.battle.step(100)


func test_the_written_chapter_is_valid_and_its_words_are_translated() -> void:
	var chapter := StrategicChapter.load_default(_db)
	assert_empty(chapter.errors)
	var russian := FileAccess.get_file_as_string("res://data/i18n/ru.po")
	var words := PackedStringArray([chapter.title])
	for node in chapter.places():
		words.append(chapter.place(node))
	for army in chapter.armies():
		words.append(chapter.army_name(army))
	for mission: String in chapter.db.story.prologue:
		var row := chapter.db.story.nodes[mission]
		words.append(str(row["name"]))
		for line: Dictionary in row["scene"]:
			words.append(str(line["line"]))
	for word in words:
		assert_true(russian.contains('msgid "%s"\n' % word), "no Russian for: " + word)
	assert_false(_db.story.nodes.has("river_watch"), "the ordinary campaign has no new scenes")


func test_mistakes_of_the_author_open_no_campaign() -> void:
	# The path to a value of the chapter and the mistake put there (null takes the key out).
	var mistakes: Array[Array] = [
		[["permits", "river_watch"], null],
		[["goal"], "nowhere"],
		[["entries", 0, "days"], 2],
		[["armies", 0, "party"], ["dragon_rider"]],
		[["orders", 0, "route"], ["river_mill", "reinhard_lands"]],
		[["stocks", "river_stock"], null],
		[["permits", "quarry_stand", "node"], "river_post"],
		[["typo"], 1],
	]
	for mistake in mistakes:
		var data := _source()
		_spoil(data, mistake[0] as Array, mistake[1])
		var chapter := StrategicChapter.parse(JSON.stringify(data), _db)
		assert_false(chapter.valid(), "accepted: %s" % [mistake])
		assert_true(chapter.open(RUN, "loop") == null)


static func _spoil(data: Dictionary, path: Array, value: Variant) -> void:
	var at: Variant = data
	for step: Variant in path.slice(0, -1):
		at = at[step]
	if value == null:
		(at as Dictionary).erase(path[-1])
	else:
		at[path[-1]] = value


func test_map_battle_map_with_a_save_in_the_middle() -> void:
	var chapter := _chapter(4)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "loop")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(StrategicCampaign.begin(chapter, RUN, "loop") == null, "a taken slot stays")
	assert_false(campaign.fight(1), "no battle on the road")
	# The quickest way to the goal goes over the river, and the battle there cannot be passed.
	assert_eq(campaign.preview("reinhard_lands")["minutes"], 600 + 720 + 960)
	assert_true(campaign.march("reinhard_lands"), campaign.problem)
	assert_false(campaign.march("west_fork"), "one march at a time")
	assert_eq(campaign.advance(5000), 600)
	assert_true(campaign.fight(11), campaign.problem)
	assert_eq(campaign.gold(), 900, "the reserve has left the treasury")
	campaign.battle.step(100)
	assert_true(campaign.suspend(), campaign.problem)

	campaign = StrategicCampaign.load_slot(chapter, RUN, "loop")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.fight(12), campaign.problem)
	assert_eq(campaign.battle.world().tick, 100, "the battle goes on where it was left")
	assert_false(campaign.withdraw(), "too late to call it off")
	assert_true(campaign.battle != null)
	assert_false(campaign.conclude(), "no verdict yet")
	_fight_out(campaign)
	assert_true(campaign.conclude(), campaign.problem)
	assert_eq(campaign.snapshot.turn.minute(), 600 + 1440, "the battle took its day")
	# What was not spent came back, and the toll of the one dawn with it: 60 and 80.
	assert_eq(campaign.gold(), 1000 + 140)
	assert_true(campaign.snapshot.story.fact("river_watch_held"))
	assert_eq(campaign.mission_at("river_post"), "")

	var saved := campaign.snapshot.write()
	campaign = StrategicCampaign.load_slot(chapter, RUN, "loop")
	assert_true(campaign != null and campaign.snapshot.write() == saved)
	assert_true(campaign.march("reinhard_lands"), campaign.problem)
	campaign.advance(5000)
	assert_eq(campaign.snapshot.pending_request().mission_id, "quarry_stand")


func test_an_untouched_battle_is_called_off_and_waits_again() -> void:
	var campaign := StrategicCampaign.begin(_chapter(4), RUN, "taken")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.march("river_post"))
	campaign.advance(600)
	assert_true(campaign.fight(21), campaign.problem)
	assert_true(campaign.withdraw(), campaign.problem)
	assert_eq(campaign.gold(), 1000)
	assert_eq(campaign.mission_at("river_post"), "river_watch")


func test_a_lost_battle_takes_the_place_and_the_story_goes_on() -> void:
	var data := _source()
	data["armies"][0]["party"] = ["archer"]
	for row: Dictionary in data["entries"]:
		row["calendar"][0]["clock"] = 600
		row["calendar"][0]["marches"] = [
			{"at": 5, "from": "east", "kind": "halberdier", "men": 200}
		]
	var chapter := StrategicChapter.parse(JSON.stringify(data), _db)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "lost")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.march("river_post"))
	campaign.advance(600)
	assert_true(campaign.fight(31), campaign.problem)
	for i in 130:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	assert_true(campaign.conclude(), campaign.problem)
	assert_true(campaign.has_pending_defeat())
	var first := campaign.defeat_quote()
	var balance := campaign.gold()
	var initial_minute := campaign.snapshot.turn.minute()
	assert_true(campaign.retry_battle(32), campaign.problem)
	if campaign.battle == null:
		return
	assert_eq(campaign.battle.world().tick, 0)
	assert_eq(campaign.gold(), balance)
	assert_eq(campaign.snapshot.turn.minute(), initial_minute)
	assert_false(campaign.withdraw())
	for i in 130:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	assert_true(campaign.finish_battle(), campaign.problem)
	assert_false(campaign.retreat(str(first.get("token", ""))))
	assert_true(campaign.retreat(str(campaign.defeat_quote().get("token", ""))), campaign.problem)
	assert_true(campaign.snapshot.story.fact("river_watch_lost"))
	assert_eq(campaign.snapshot.estate.holdings.controller_of("river_site"), "union")


## Every sort of gold a battle can earn must be known to the treasury: one unknown entry
## refuses the whole verdict, and a fought battle can no longer be called off.
func test_a_battle_that_pays_ransom_is_settled() -> void:
	var data := _source()
	for row: Dictionary in data["entries"]:
		row["calendar"][0]["clock"] = 120
		row["calendar"][0]["marches"] = [{"at": 5, "from": "east", "kind": "militia", "men": 60}]
	var chapter := StrategicChapter.parse(JSON.stringify(data), _db)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "rich")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.march("river_post"))
	campaign.advance(600)
	assert_true(campaign.fight(41), campaign.problem)
	_fight_out(campaign)
	assert_true(campaign.conclude(), campaign.problem)
	if campaign.snapshot.receipt == null:
		return
	var reasons: Array[String] = []
	for entry: Array in campaign.snapshot.receipt.strategic.funding_evidence()["gold_rows"]:
		reasons.append(str(entry[1]))
	assert_true("ransom" in reasons, "the battle took no prisoners: %s" % [reasons])


func test_the_people_led_out_of_the_castle_are_the_army_of_the_road() -> void:
	var chapter := _chapter(4)
	var survivors := chapter.prepare("river_watch")
	survivors.roster.clear()
	survivors.reinforce(_db.get_unit(&"pikeman"))
	survivors.roster[0]["fit"] = 3
	survivors.roster[0]["wounded"] = [survivors.day + 2]
	var campaign := StrategicCampaign.begin(chapter, RUN, "people", survivors)
	assert_true(campaign != null)
	if campaign == null:
		return
	var squads := campaign.snapshot.estate.rosters["column"].squads()
	assert_eq(squads.size(), 1)
	assert_eq(squads[0]["kind"], "pikeman")
	assert_eq(squads[0]["fit"], 3)
	assert_eq((squads[0]["wounded"] as Array).size(), 1)
