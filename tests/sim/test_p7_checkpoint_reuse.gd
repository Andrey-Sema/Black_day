extends TestCase
## Save-path regressions: one validation of the same wire still rejects every
## invalid scope, mode, stale prior state and mutated active pointer.

const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const Tx = preload("res://src/core/story_strategic_transactions.gd")
const RUN := "p7_save_reuse"


func _opening(slot: String) -> StoryStrategicSnapshot:
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true)
	assert_empty(chapter.errors)
	return chapter.open(RUN, slot)


func test_reused_validated_copy_is_independent_and_signed_bytes_remain_exact() -> void:
	var snapshot := _opening("copy")
	assert_true(snapshot != null)
	if snapshot == null:
		return
	var clone := snapshot.validated_copy()
	assert_true(clone != null and clone != snapshot)
	if clone == null:
		return
	assert_true(clone.story.set_fact("copy_only", true))
	assert_false(snapshot.story.fact("copy_only"))
	var path := Store.slot_path(RUN, snapshot.slot_id)
	var encoded := Store.encode_strategic(RUN, snapshot.slot_id, snapshot)
	assert_false(encoded.is_empty())
	assert_eq(Store.save_strategic_slot(RUN, snapshot.slot_id, snapshot), OK)
	assert_eq(FileAccess.get_file_as_string(path), encoded)
	var next := Tx.advance(snapshot, 1)
	assert_true(next != null)
	if next == null:
		return
	var successor := Store.encode_strategic(RUN, snapshot.slot_id, next)
	assert_eq(Store.save_strategic_slot(RUN, snapshot.slot_id, next), OK)
	assert_eq(FileAccess.get_file_as_string(path), successor)
	assert_true(Store.save_strategic_slot(RUN, snapshot.slot_id, snapshot) != OK)
	assert_eq(FileAccess.get_file_as_string(path), successor)


func test_malformed_active_pointer_cannot_use_optimized_save_path() -> void:
	var snapshot := _opening("malformed")
	assert_true(snapshot != null)
	if snapshot == null:
		return
	var path := Store.slot_path(RUN, snapshot.slot_id)
	assert_eq(Store.save_strategic_slot(RUN, snapshot.slot_id, snapshot), OK)
	var previous := FileAccess.get_file_as_string(path)
	var next := Tx.advance(snapshot, 1)
	assert_true(next != null)
	if next == null:
		return
	next.active_tick = 10  # malformed: no active request/generation owns this tick
	assert_true(next.validated_copy() == null)
	assert_true(Store.encode_strategic(RUN, snapshot.slot_id, next).is_empty())
	assert_true(Store.save_strategic_slot(RUN, snapshot.slot_id, next) != OK)
	assert_eq(FileAccess.get_file_as_string(path), previous)


func test_wrong_mode_and_wrong_scope_remain_rejected() -> void:
	const SLOT := "mode"
	assert_eq(Store.save_slot(RUN, SLOT, StoryCampaignState.new()), OK)
	var path := Store.slot_path(RUN, SLOT)
	var previous := FileAccess.get_file_as_string(path)
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true)
	var strategic := chapter.open(RUN, SLOT)
	assert_true(strategic != null)
	if strategic == null:
		return
	assert_true(Store.save_strategic_slot(RUN, SLOT, strategic) != OK)
	assert_eq(FileAccess.get_file_as_string(path), previous)
	assert_true(Store.save_strategic_slot("wrong_scope", SLOT, strategic) != OK)
	assert_false(FileAccess.file_exists(Store.slot_path("wrong_scope", SLOT)))


func test_tampered_prior_signature_and_stale_same_scope_bytes_are_not_overwritten() -> void:
	var snapshot := _opening("stale")
	assert_true(snapshot != null)
	if snapshot == null:
		return
	var path := Store.slot_path(RUN, snapshot.slot_id)
	assert_eq(Store.save_strategic_slot(RUN, snapshot.slot_id, snapshot), OK)
	var stale_bytes := FileAccess.get_file_as_string(path)
	var next := Tx.advance(snapshot, 1)
	assert_true(next != null)
	if next == null:
		return
	assert_eq(Store.save_strategic_slot(RUN, snapshot.slot_id, next), OK)
	var current := FileAccess.get_file_as_string(path)
	var later := Tx.advance(next, 1)
	assert_true(later != null)
	if later == null:
		return
	var encoded := Store.encode_strategic(RUN, snapshot.slot_id, later)
	# A different valid same-scope commit since the read is detectable without
	# accepting the stale proof. This is not a multi-writer locking claim.
	assert_true(
		(
			Store._write_strategic_checked(path, encoded, RUN, snapshot.slot_id, true, stale_bytes)
			!= OK
		)
	)
	assert_eq(FileAccess.get_file_as_string(path), current)
	var root: Dictionary = DataConvert.parse_json(current)
	root["payload"]["strategic"]["turn"]["minute"] = 27
	var tampered := JSON.stringify(root)
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert_true(file != null)
	if file == null:
		return
	file.store_string(tampered)
	file.close()
	assert_true(Store.save_strategic_slot(RUN, snapshot.slot_id, later) != OK)
	assert_eq(FileAccess.get_file_as_string(path), tampered)


func test_wrong_raw_type_is_not_silently_normalized_by_save() -> void:
	var snapshot := _opening("raw_type")
	assert_true(snapshot != null)
	if snapshot == null:
		return
	var path := Store.slot_path(RUN, snapshot.slot_id)
	assert_eq(Store.save_strategic_slot(RUN, snapshot.slot_id, snapshot), OK)
	var previous := FileAccess.get_file_as_string(path)
	snapshot.live_road.rules["army"] = StringName(str(snapshot.live_road.rules["army"]))
	assert_true(snapshot.validated_copy() == null)
	assert_true(
		Store.encode_strategic(RUN, snapshot.slot_id, snapshot).is_empty(), "public raw validation"
	)
	assert_true(
		Store.save_strategic_slot(RUN, snapshot.slot_id, snapshot) != OK,
		"save must reject the same raw type"
	)
	assert_eq(FileAccess.get_file_as_string(path), previous)
