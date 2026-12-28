extends TestCase

var _profile: String
var _another: String


func before_each() -> void:
	var pid := OS.get_process_id()
	_profile = "story_state_%d_a" % pid
	_another = "story_state_%d_b" % pid


func after_each() -> void:
	for id: String in [_profile, _another]:
		for slot: String in ["manual", "quick", "blocked"]:
			var path := ProjectSettings.globalize_path(StoryCampaignCheckpoint.slot_path(id, slot))
			if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
				DirAccess.remove_absolute(path)
		var folder := StoryCampaignCheckpoint.slot_path(id, "manual").get_base_dir()
		if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(folder)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))


func _sample() -> StoryCampaignState:
	var state := StoryCampaignState.new()
	assert_true(state.set_fact("bridge_open", true))
	assert_true(state.observe("reader", "bridge_open", "episode", "confirmed", 3))
	assert_true(state.record_choice("meeting_one", "wait"))
	assert_true(state.set_relation("lead", "scout", "wary"))
	return state


func test_authored_decision_survives_disk_reopen_without_sharing_slots() -> void:
	var delayed := _sample()
	assert_eq(StoryCampaignCheckpoint.save_slot(_profile, "manual", delayed), OK)
	var old_path := StoryFlow.DIRECTORY % _profile
	assert_false(FileAccess.file_exists(old_path), "must not create a legacy Battle profile")
	assert_true(delayed.observe("lead", "bridge_open", "report", "confirmed", 4))
	assert_eq(StoryCampaignCheckpoint.save_slot(_profile, "quick", delayed), OK)
	var different := StoryCampaignState.new()
	assert_true(different.record_choice("meeting_one", "leave"))
	assert_eq(StoryCampaignCheckpoint.save_slot(_another, "manual", different), OK)

	var manual := StoryCampaignCheckpoint.load_slot(_profile, "manual")
	var quick := StoryCampaignCheckpoint.load_slot(_profile, "quick")
	var another := StoryCampaignCheckpoint.load_slot(_another, "manual")
	assert_true(manual != null and quick != null and another != null)
	if manual == null or quick == null or another == null:
		return
	assert_true(manual.fact("bridge_open"))
	assert_false(manual.knows("lead", "bridge_open"))
	assert_true(manual.knows("reader", "bridge_open"))
	assert_eq(manual.choice_for("meeting_one"), "wait")
	assert_false(manual.record_choice("meeting_one", "leave"))
	assert_eq(manual.relation("lead", "scout"), "wary")
	assert_true(quick.knows("lead", "bridge_open"))
	assert_eq(another.choice_for("meeting_one"), "leave")
	assert_false(another.has_fact("bridge_open"))
	assert_false(FileAccess.file_exists(old_path))


func test_unknown_version_modified_payload_and_copied_identity_are_rejected() -> void:
	var text := StoryCampaignCheckpoint.encode(_profile, "manual", _sample())
	assert_false(text.is_empty())
	assert_true(StoryCampaignCheckpoint.decode(text, _another, "manual") == null)
	assert_true(StoryCampaignCheckpoint.decode(text, _profile, "quick") == null)
	assert_true(StoryCampaignCheckpoint.decode("broken", _profile, "manual") == null)
	var root: Dictionary = DataConvert.parse_json(text)
	var payload: Dictionary = root["payload"]
	var state: Dictionary = payload["state"]
	var facts: Dictionary = state["facts"]
	facts["bridge_open"] = false
	assert_true(StoryCampaignCheckpoint.decode(JSON.stringify(root), _profile, "manual") == null)

	for invalid: Variant in [0, 2, 1.5, "1"]:
		payload["version"] = invalid
		var canonical: Variant = DataConvert.parse_json(JSON.stringify(payload))
		root["payload"] = canonical
		root["signature"] = Seal.signature_of(JSON.stringify(canonical))
		assert_true(
			StoryCampaignCheckpoint.decode(JSON.stringify(root), _profile, "manual") == null,
			str(invalid)
		)


func test_equivalent_states_produce_identical_checkpoint_bytes() -> void:
	var one := StoryCampaignState.new()
	var two := StoryCampaignState.new()
	assert_true(one.set_fact("light", true))
	assert_true(one.set_fact("dark", false))
	assert_true(two.set_fact("dark", false))
	assert_true(two.set_fact("light", true))
	assert_true(one.record_choice("event_b", "leave"))
	assert_true(one.record_choice("event_a", "wait"))
	assert_true(two.record_choice("event_a", "wait"))
	assert_true(two.record_choice("event_b", "leave"))
	assert_eq(
		StoryCampaignCheckpoint.encode(_profile, "manual", one),
		StoryCampaignCheckpoint.encode(_profile, "manual", two)
	)


func test_invalid_or_failed_writes_do_not_change_an_existing_slot() -> void:
	var state := _sample()
	assert_eq(StoryCampaignCheckpoint.save_slot(_profile, "manual", state), OK)
	var path := StoryCampaignCheckpoint.slot_path(_profile, "manual")
	var before := FileAccess.get_file_as_string(path)
	assert_eq(StoryCampaignCheckpoint.slot_path(_profile, "../manual"), "")
	assert_eq(StoryCampaignCheckpoint.slot_path("../outside", "manual"), "")
	assert_eq(
		StoryCampaignCheckpoint.save_slot(_profile, "../manual", state), ERR_INVALID_PARAMETER
	)
	assert_eq(StoryCampaignCheckpoint.save_slot(_profile, "manual", null), ERR_INVALID_PARAMETER)

	var blocked := ProjectSettings.globalize_path(
		StoryCampaignCheckpoint.slot_path(_profile, "blocked")
	)
	assert_eq(DirAccess.make_dir_recursive_absolute(blocked), OK)
	assert_true(StoryCampaignCheckpoint.save_slot(_profile, "blocked", state) != OK)
	assert_true(DirAccess.dir_exists_absolute(blocked))
	assert_true(StoryCampaignCheckpoint.load_slot(_profile, "blocked") == null)
	assert_false(FileAccess.file_exists("%s.%d.tmp" % [blocked, OS.get_process_id()]))
	assert_eq(FileAccess.get_file_as_string(path), before)


func test_maximally_populated_state_fits_checkpoint_limit() -> void:
	var state := StoryCampaignState.new()
	var target := "t".repeat(28)
	var source := "s".repeat(28)
	var option := "o".repeat(28)
	for i in StoryCampaignState.MAX_FACTS:
		assert_true(state.set_fact("f%027d" % i, false))
	for i in StoryCampaignState.MAX_CHOICES:
		assert_true(state.record_choice("c%027d" % i, option))
	for i in StoryCampaignState.MAX_RELATIONS:
		assert_true(state.set_relation("r%027d" % i, target, option))
	for i in StoryCampaignState.MAX_OBSERVATIONS:
		assert_true(
			state.observe(
				"k%027d" % i, target, source, "disinformation", StoryCampaignState.MAX_DAY, false
			)
		)
	var profile_id := "p".repeat(28)
	var slot_id := "q".repeat(28)
	var encoded := StoryCampaignCheckpoint.encode(profile_id, slot_id, state)
	assert_false(encoded.is_empty())
	assert_true(encoded.to_utf8_buffer().size() <= StoryCampaignCheckpoint.MAX_BYTES)
	var copy := StoryCampaignCheckpoint.decode(encoded, profile_id, slot_id)
	assert_true(copy != null)
	if copy != null:
		assert_eq(JSON.stringify(copy.to_dict()), JSON.stringify(state.to_dict()))
	var too_large := " ".repeat(StoryCampaignCheckpoint.MAX_BYTES + 1)
	assert_true(StoryCampaignCheckpoint.decode(too_large, profile_id, slot_id) == null)
