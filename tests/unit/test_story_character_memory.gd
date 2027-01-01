extends TestCase

const Funded = preload("res://tests/sim/funded_checkpoint_fixture.gd")

var _profile: String


func before_each() -> void:
	_profile = "memory_%d" % OS.get_process_id()


func after_each() -> void:
	var path := ProjectSettings.globalize_path(
		StoryCampaignCheckpoint.slot_path(_profile, "manual")
	)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var folder := path.get_base_dir()
	if DirAccess.dir_exists_absolute(folder):
		DirAccess.remove_absolute(folder)


func test_relationship_change_does_not_erase_authored_experience_or_disclose_it() -> void:
	var state := StoryCampaignState.new()
	assert_true(state.set_relation("lead", "ally", "wary"))
	assert_true(state.remember("lead", "promise", "meeting", "direct", 4, "oath", "ally"))
	assert_true(state.remember("lead", "betrayal", "retreat", "direct", 8, "hurt", "ally"))
	assert_true(state.remember("lead", "earlier", "visit", "letter", 4, "trust", "ally"))
	assert_true(state.set_relation("lead", "ally", "forgiven"))
	assert_eq(state.relation("lead", "ally"), "forgiven")
	assert_true(state.remembers("lead", "promise"))
	assert_true(state.remembers("lead", "betrayal"))
	assert_false(state.remembers("reader", "betrayal"))
	assert_false(state.remembers("ally", "betrayal"))
	assert_false(state.has_fact("betrayal"))
	assert_false(state.knows("lead", "betrayal"))
	assert_false(state.remember("lead", "betrayal", "new_oath", "direct", 9, "trust", "ally"))
	assert_false(state.remember("lead", "promise", "meeting", "direct", 4, "oath", "ally"))

	var before := state.memory("lead", "betrayal")
	assert_eq(before.get("event"), "retreat")
	assert_eq(before.get("day"), 8)
	assert_eq(before.get("tag"), "hurt")
	assert_eq(before.get("context"), "ally")
	before["tag"] = "other"
	assert_eq(state.memory("lead", "betrayal").get("tag"), "hurt")
	var ordered := state.memories_of("lead")
	assert_eq(str(ordered[0]["id"]), "earlier")
	assert_eq(str(ordered[1]["id"]), "promise")
	assert_eq(str(ordered[2]["id"]), "betrayal")
	ordered[2]["tag"] = "other"
	assert_eq(state.memory("lead", "betrayal").get("tag"), "hurt")
	assert_eq(state.latest_memory_day(), 8)
	var copy := StoryCampaignState.read(DataConvert.parse_json(JSON.stringify(state.to_dict())))
	assert_true(copy != null)
	if copy != null:
		assert_eq(JSON.stringify(copy.to_dict()), JSON.stringify(state.to_dict()))
		assert_true(copy.remember("ally", "betrayal", "retreat", "witness", 8, "fear", "lead"))
		assert_false(state.remembers("ally", "betrayal"))


func test_rejects_invalid_legacy_and_memory_fields_and_bounds() -> void:
	var state := StoryCampaignState.new()
	for id: String in ["", "../outside", "a".repeat(29), "Upper"]:
		assert_false(state.remember(id, "memory", "event", "source", 1, "tag", "context"))
		assert_false(state.remember("actor", "memory", id, "source", 1, "tag", "context"))
		assert_false(state.remember("actor", "memory", "event", "source", 1, id, "context"))
		assert_false(state.remember("actor", "memory", "event", "source", 1, "tag", id))
	assert_false(state.remember("actor", "memory", "event", "source", -1, "tag", "context"))
	assert_true(state.remember("actor", "memory", "event", "source", 1, "tag", "context"))
	var snapshot := state.to_dict()
	var row := state.memory("actor", "memory")
	for changed: Dictionary in [
		{"event": 7},
		{"tag": ""},
		{"context": "../path"},
		{"source": null},
		{"day": -1},
		{"day": 1.5},
		{"day": "1"},
		{"day": StoryCampaignState.MAX_DAY + 1},
		{"unknown": true},
	]:
		var bad := snapshot.duplicate(true)
		var record := row.duplicate()
		record.merge(changed, true)
		bad["memories"] = {"actor": {"memory": record}}
		assert_true(StoryCampaignState.read(bad) == null, str(changed))
	var missing := snapshot.duplicate(true)
	missing["memories"] = {"actor": {}}
	assert_true(StoryCampaignState.read(missing) == null)
	missing.erase("choices")
	assert_true(StoryCampaignState.read(missing) == null)


func test_memory_capacity_is_bounded_without_replacing_existing_records() -> void:
	var state := StoryCampaignState.new()
	for i in StoryCampaignState.MAX_MEMORIES:
		assert_true(state.remember("actor", "m%d" % i, "event", "source", 1, "tag", "context"))
	assert_false(state.remember("other", "extra", "event", "source", 2, "tag", "context"))
	assert_false(state.remember("actor", "m0", "other", "source", 2, "tag", "context"))
	assert_eq(state.memory("actor", "m0").get("event"), "event")
	assert_eq(state.memories_of("actor").size(), StoryCampaignState.MAX_MEMORIES)
	assert_true(StoryCampaignState.read(state.to_dict()) != null)


func test_a_slot_of_an_older_version_does_not_open() -> void:
	var state := StoryCampaignState.new()
	assert_true(state.record_choice("old_event", "wait"))
	var draft := {"version": 3, "profile": _profile, "slot": "manual", "state": state.to_dict()}
	assert_true(StoryCampaignCheckpoint.decode(_signed(draft), _profile, "manual") != null)
	draft["version"] = 1
	assert_true(StoryCampaignCheckpoint.decode(_signed(draft), _profile, "manual") == null)
	var old := state.to_dict()
	old.erase("memories")
	draft["state"] = old
	for version: int in [1, 3]:
		draft["version"] = version
		assert_true(StoryCampaignCheckpoint.decode(_signed(draft), _profile, "manual") == null)


func test_integrated_checkpoint_copies_memory_and_rejects_future_experiences() -> void:
	var map := StrategicRoadMap.read(
		{"nodes": ["first", "second"], "roads": [{"a": "first", "b": "second", "minutes": 60}]}
	)
	var turn := StrategicTurn.start(map, {"army": "first"})
	var state := StoryCampaignState.new()
	assert_true(state.remember("lead", "first_memory", "meeting", "witness", 1, "promise", "ally"))
	var snapshot := StoryStrategicSnapshot.capture(_profile, state, turn, "manual")
	assert_true(snapshot != null)
	if snapshot == null:
		return
	assert_true(state.remember("lead", "future", "unknown", "witness", 2, "fear", "ally"))
	assert_false(snapshot.story.remembers("lead", "future"))
	assert_true(StoryStrategicSnapshot.capture(_profile, state, turn, "manual") == null)
	var funded := Funded.open(snapshot.turn, snapshot.story, _profile, "manual", "first")
	assert_true(funded != null)
	if funded == null:
		return
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_profile, "manual", funded), OK)
	var reopened := StoryCampaignCheckpoint.load_strategic_slot(_profile, "manual", map)
	assert_true(reopened != null and reopened.story.remembers("lead", "first_memory"))


func _signed(payload: Dictionary) -> String:
	var canonical: Variant = DataConvert.parse_json(JSON.stringify(payload))
	return JSON.stringify(
		{"payload": canonical, "signature": Seal.signature_of(JSON.stringify(canonical))}
	)
