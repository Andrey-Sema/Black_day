extends TestCase
## Synthetic experimental openings must not suggest a prologue ever happened.

const RUN := "qa_evac_report_no_manifest"
const SLOT := "manual"


func test_no_report_for_the_experiment_without_a_native_departure() -> void:
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true)
	var campaign := StrategicCampaign.begin(chapter, RUN, SLOT)
	if campaign == null:
		fail("the standard experimental opening must be available")
		return
	var path := StoryCampaignCheckpoint.slot_path(RUN, SLOT)
	var original := FileAccess.get_file_as_bytes(path)
	assert_true(campaign.snapshot.evacuation == null)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(740, 380)
	tree.root.add_child(viewport)
	var screen := StrategicMapScreen.new()
	viewport.add_child(screen)
	screen.size = Vector2(viewport.size)
	screen.open(campaign)
	screen.set_process(false)
	await frames(4)
	assert_false(screen._evacuation_report.visible)
	assert_true(screen._evacuation_report.summary.text.is_empty())
	assert_eq(FileAccess.get_file_as_bytes(path), original)
	viewport.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
