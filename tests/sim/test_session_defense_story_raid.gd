extends TestCase
## A story raid on an even night comes without the night-raid oath (CampaignBattle.raid_due):
## Salt Road's night after a held second day. The owner used to refuse it at tick 0 because
## the raid admission asked for exactly that oath; the oath only schedules raids.
const Play = preload("res://tools/act1_play.gd")
const FIXTURE := "res://tests/sim/fixtures/salt_road_d2_night.json"


func test_salt_road_second_night_raid_runs_on_cpp_to_an_outcome() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	if state == null:
		fail("Salt Road's second night checkpoint must load")
		return
	assert_eq(state.oaths & AssaultDirector.Oath.NIGHT_RAIDS, 0, "a story raid, not the oath's")
	assert_true(CampaignBattle.raid_due(state))
	var scene := Play.Scene.new()
	var result := Play.new(db)._battle(state, true, scene)
	assert_true(result.is_empty() or result == Play.LOST, "the raid has a C++ outcome: %s" % result)
	assert_eq(scene.battles, 1, "the owner played, replayed and settled the raid")
