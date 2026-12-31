extends TestCase
## P0 integration proof for P4. Uses real StrategicCampaign facade/slot and a genuine
## native defeat from a pinned fixture, not a manufactured story outcome.

const RUN := "test_road_story_facade"
const SLOT := "loss"
const Store = preload("res://src/core/story_campaign_checkpoint.gd")


func after_each() -> void:
	var path := ProjectSettings.globalize_path(Store.slot_path(RUN, SLOT))
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func test_story_choice_survives_real_route_defeat_ownership_and_reload() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	# Fixed defeat fixture, borrowed from the existing regression, not ordinary balance.
	data["armies"][0]["party"] = ["archer"]
	for row: Dictionary in data["entries"]:
		row["calendar"][0]["clock"] = 600
		row["calendar"][0]["marches"] = [
			{"at": 5, "from": "east", "kind": "halberdier", "men": 200}
		]
	var chapter := StrategicChapter.parse(JSON.stringify(data), db)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, SLOT)
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_eq(campaign.story_offers()[0].id, "fork_council")
	assert_true(campaign.choose_story("fork_council", "independent"), campaign.problem)
	assert_true(campaign.choose_story("fork_inventory", "continue"), campaign.problem)
	var before := campaign.snapshot.write()
	var slot := Store.slot_path(RUN, SLOT)
	var bytes := FileAccess.get_file_as_bytes(slot)
	assert_false(campaign.choose_story("fork_council", "listen"), "replay refused")
	assert_eq(campaign.snapshot.write(), before)
	assert_eq(FileAccess.get_file_as_bytes(slot), bytes)
	campaign = StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(campaign != null and campaign.snapshot.write() == before)
	if campaign == null:
		return
	assert_eq(campaign.snapshot.story.relation("ferdinand", "bruno"), "independence")
	assert_true(campaign.march("river_post"), campaign.problem)
	assert_eq(campaign.advance(600), 600)
	assert_eq(campaign.snapshot.pending_request().mission_id, "river_watch")
	assert_eq(campaign.story_offers().size(), 0, "no story mutation while battle is pending")
	assert_false(campaign.choose_story("river_lost", "revise"))
	var offer := campaign.retinue_offer()
	if DataConvert.to_bool(offer.get("enabled")):
		var contribution: Dictionary = offer.get("defaults", {})
		assert_true(
			campaign.configure_retinue(
				PackedInt32Array(contribution.get("deployed", []) as Array),
				PackedInt32Array(contribution.get("reserve", []) as Array),
				DataConvert.to_int(contribution.get("gold")),
				DataConvert.to_int(contribution.get("powder")),
				str(contribution.get("source", ""))
			),
			campaign.problem
		)
	assert_true(campaign.fight(31), campaign.problem)
	for i in 130:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	assert_true(campaign.conclude(), campaign.problem)
	assert_true(campaign.has_pending_defeat())
	assert_false(campaign.snapshot.story.has_fact("river_watch_lost"))
	var quote := campaign.defeat_quote()
	assert_false(quote.is_empty())
	assert_true(campaign.retreat(str(quote.get("token", ""))), campaign.problem)
	assert_true(campaign.snapshot.story.fact("river_watch_lost"))
	assert_eq(campaign.snapshot.estate.holdings.controller_of("river_site"), "union")
	assert_eq(campaign.story_offers()[0].id, "river_lost")
	assert_eq(campaign.story_offers()[0].choices, PackedStringArray(["revise", "persist"]))
	assert_true(campaign.choose_story("river_lost", "revise"), campaign.problem)
	assert_eq(campaign.story_offers()[0].id, "river_occupation")
	assert_true(campaign.choose_story("river_occupation", "continue"), campaign.problem)
	var after := campaign.snapshot.write()
	campaign = StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(campaign != null and campaign.snapshot.write() == after)
	if campaign == null:
		return
	assert_eq(campaign.snapshot.story.relation("ferdinand", "bruno"), "gratitude")
	assert_eq(campaign.snapshot.story.choice_for("river_occupation"), "continue")
	assert_eq(campaign.snapshot.estate.holdings.controller_of("river_site"), "union")
	assert_eq(campaign.snapshot.estate.holdings.title_of("river_site"), "player")
	assert_false(campaign.snapshot.story.knows("reinhard", "river_watch_lost"))
	assert_eq(campaign.snapshot.turn.minute(), 600 + 1440)
