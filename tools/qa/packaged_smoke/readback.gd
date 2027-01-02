# gdlint: disable=max-returns
extends Node
## Read-only source-side verification of the exact native-authenticated QA road slot.
## Source and package profiles are separate; this scene writes neither save nor journal.
const RUN := StrategicExpeditionCatalog.EXPANDED
const SLOT := StrategicExpeditionCatalog.SLOT


func _ready() -> void:
	_validate.call_deferred()


func _validate() -> void:
	var stage := "before"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--stage="):
			stage = arg.trim_prefix("--stage=")
	var path := StoryCampaignCheckpoint.slot_path(RUN, SLOT)
	var before := FileAccess.get_sha256(path)
	var journal := FileAccess.get_sha256(SaveJournal.PATH)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var chapter := StrategicChapter.load_default(db, true)
	var state := StrategicCampaign.read_snapshot(chapter, RUN, SLOT)
	if state == null or before.is_empty() or journal.is_empty():
		_fail("signed slot is missing or not accepted by current production reader")
		return
	if state.evacuation_record().is_empty() or state.evacuation == null:
		_fail("native evacuation absent")
		return
	var initial := state.story.choice_for("fork_council")
	var acknowledgement := state.story.choice_for("fork_inventory")
	if stage == "before":
		if not initial.is_empty() or not acknowledgement.is_empty():
			_fail("initial slot already contains story choices")
			return
	elif stage == "after":
		if initial != "listen" or acknowledgement != "continue":
			_fail("ordinary packaged control did not persist the expected story choices")
			return
	else:
		_fail("unsupported stage")
		return
	if (
		state.turn.minute() != 0
		or state.turn.is_marching(chapter.army)
		or state.turn.position(chapter.army).get("node", "") != "west_fork"
		or state.pending_request() != null
	):
		_fail("unexpected march, battle or calendar change in preview-only test")
		return
	if before != FileAccess.get_sha256(path) or journal != FileAccess.get_sha256(SaveJournal.PATH):
		_fail("read-only validation changed signed files")
		return
	print(
		"PACKAGED_READBACK ",
		(
			JSON
			. stringify(
				{
					"stage": stage,
					"run": RUN,
					"slot": SLOT,
					"sha256": before,
					"journal_sha256": journal,
					"evacuation_gold": state.evacuation.gold,
					"evacuation_powder": state.evacuation.powder,
					"evacuation_people": state.evacuation.people,
					"evacuation_civilians": state.evacuation.civilians,
					"minute": state.turn.minute(),
					"choice": initial,
					"acknowledgement": acknowledgement,
					"node": "west_fork",
					"marching": false,
					"native_signed_reader": true,
					"read_only": true,
				}
			)
		)
	)
	get_tree().quit(0)


func _fail(message: String) -> void:
	print("PACKAGED_READBACK_FAIL ", message)
	get_tree().quit(2)
