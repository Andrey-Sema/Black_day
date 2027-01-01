extends TestCase
## Expected RED until the separate V2 persistence-removal patch. This creates a
## genuinely signed historical envelope without relying on the retiring encoder.

const Funded = preload("res://tests/sim/funded_checkpoint_fixture.gd")
const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const RUN := "qa_retired_v2"


func after_each() -> void:
	for slot: String in ["legacy", "narrative", "new"]:
		var path := ProjectSettings.globalize_path(Store.slot_path(RUN, slot))
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func test_recognizable_signed_v2_is_refused_without_rewrite() -> void:
	var map := StrategicRoadMap.read(
		{"nodes": ["home", "ford"], "roads": [{"a": "home", "b": "ford", "minutes": 60}]}
	)
	var turn := StrategicTurn.start(map, {"army": "home"})
	var story := StoryCampaignState.new()
	assert_true(story.record_choice("meeting", "wait"))
	var bare := StoryStrategicSnapshot.capture(RUN, story, turn, "legacy")
	var funded := Funded.open(turn, story, RUN, "legacy", "home")
	if bare == null or funded == null:
		fail("both the historical shape and new funded state exist in memory")
		return
	var payload: Variant = DataConvert.parse_json(
		JSON.stringify({"version": 2, "profile": RUN, "slot": "legacy", "strategic": bare.write()})
	)
	var old_text := JSON.stringify(
		{"payload": payload, "signature": Seal.signature_of(JSON.stringify(payload))}
	)
	var old_path := Store.slot_path(RUN, "legacy")
	assert_eq(
		DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(old_path.get_base_dir())
		),
		OK
	)
	assert_eq(CampaignFile.write_checkpoint(old_text, old_path), OK)
	var original := FileAccess.get_file_as_bytes(old_path)
	# Historical payload is structurally valid, only the persistence format is retired.
	assert_true(StoryStrategicSnapshot.read(map, (payload as Dictionary)["strategic"]) != null)
	assert_true(Store.decode_strategic(old_text, RUN, "legacy", map) == null)
	# Relabeling and correctly signing a bare payload as a current envelope
	# still may not manufacture a missing estate.
	for version: int in [6, 7, 8]:
		var relabeled: Dictionary = (payload as Dictionary).duplicate(true)
		relabeled["version"] = version
		var canonical: Variant = DataConvert.parse_json(JSON.stringify(relabeled))
		var forged := JSON.stringify(
			{"payload": canonical, "signature": Seal.signature_of(JSON.stringify(canonical))}
		)
		assert_true(Store.decode_strategic(forged, RUN, "legacy", map) == null)
	assert_true(Store.load_strategic_slot(RUN, "legacy", map) == null)
	assert_eq(Store.recover_strategic_slot(RUN, "legacy", map), ERR_INVALID_DATA)
	assert_eq(Store.encode_strategic(RUN, "legacy", bare), "")
	assert_eq(Store.save_strategic_slot(RUN, "legacy", funded), ERR_INVALID_DATA)
	assert_eq(Store.save_strategic_slot(RUN, "legacy", bare), ERR_INVALID_DATA)
	assert_eq(Store.save_slot(RUN, "legacy", story), ERR_INVALID_DATA)
	assert_eq(FileAccess.get_file_as_bytes(old_path), original)
	# Version 3 narrative and a distinct current funded slot are still supported.
	assert_eq(Store.save_slot(RUN, "narrative", story), OK)
	assert_true(Store.load_slot(RUN, "narrative") != null)
	var recent := Funded.open(turn, story, RUN, "new", "home")
	assert_eq(Store.save_strategic_slot(RUN, "new", recent), OK)
	assert_true(Store.load_strategic_slot(RUN, "new", map) != null)
