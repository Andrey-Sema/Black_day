extends TestCase
## The public campaign readout uses the exact authored plan and verified native ledger,
## while ordinary and hidden-purse displays retain their own contract.

const MISSION := "union_siege"
const PLAN := 1060
const FIRST_PAID := 210

var db: GameDB
var _state: CampaignState


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var unit := db.get_unit(&"crossbowman")
	unit.cost_gold = FIRST_PAID
	unit.squad_size = 6
	db.rules.director.engine_cost["catapult"] = 320
	db.siege.machines[&"catapult"].cost = 320
	var profile := StoryProfile.new()
	while profile.decline(db.story, profile.prologue_scene(db.story)):
		pass
	_state = profile.prepare(db, MISSION)


func _exact_world() -> SimWorld:
	_state.day = 8
	_state.phase = CampaignState.Phase.ASSAULT
	var calendar: Array = _state.calendar.duplicate()
	calendar[-1] = {
		"day": 8,
		"clock": 120,
		"vanguard": 0,
		"crowd": 100,
		"hidden_purse": true,
		"exact_script": {"budget": PLAN, "min_tier": 3, "max_tier": 5},
		"marches":
		[
			{"at": 1, "from": "east", "kind": "crossbowman", "men": 12},
			{"at": 2, "from": "east", "kind": "catapult", "men": 2},
		],
	}
	_state.calendar = calendar
	return BattleSetup.from_replay(db, CampaignBattle.scenario(_state, db))


func _line(world: SimWorld, gift: int = 0, fighting: bool = true) -> String:
	return UiText.campaign_preview(_state, world, fighting, gift).get_slice("\n", 0)


func test_exact_script_displays_plan_and_landed_payment_not_director_sentinel() -> void:
	var world := _exact_world()
	var script := world.siege.scripted
	assert_true(script != null)
	if script == null:
		return
	assert_eq(script.gold, PLAN)
	assert_eq(world.commander.budget, 1, "nominal director sentinel is not authored gold")
	world.commander.purse_hidden = false
	var label := UiText.t("Enemy army: %d gold planned · %d gold spent on arrivals")
	assert_eq(_line(world, 999, false), label % [PLAN, 0])
	# Read the same checked native receipt projection used for a real paid landing.
	assert_true(script.mirror_plan(PackedInt64Array([1, PLAN, FIRST_PAID, 1, 0])))
	assert_eq(_line(world), label % [PLAN, FIRST_PAID])
	assert_false(
		script.mirror_plan(PackedInt64Array([1, PLAN, FIRST_PAID + 1, 1, 0])),
		"do not display a forged inferred payment"
	)
	assert_eq(_line(world), label % [PLAN, FIRST_PAID])
	assert_true(script.mirror_plan(PackedInt64Array([1, PLAN, PLAN, 2, 2])))
	assert_eq(_line(world), label % [PLAN, PLAN])


func test_exact_script_hidden_purse_conceals_total_and_actual_paid() -> void:
	var world := _exact_world()
	var script := world.siege.scripted
	assert_true(script != null)
	if script == null:
		return
	assert_true(world.commander.purse_hidden)
	var hidden := UiText.t("Enemy army's gold: %s") % UiText.UNKNOWN_PURSE
	assert_eq(_line(world, 12345), hidden)
	assert_true(script.mirror_plan(PackedInt64Array([1, PLAN, FIRST_PAID, 1, 0])))
	assert_eq(_line(world), hidden, "deployment amount is also secret")
	world.commander.purse_hidden = false
	assert_eq(
		_line(world),
		UiText.t("Enemy army: %d gold planned · %d gold spent on arrivals") % [PLAN, FIRST_PAID]
	)


func test_ordinary_and_legacy_scripted_wave_readouts_keep_existing_arithmetic() -> void:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(_state, db))
	world.siege.scripted = null
	world.commander.budget = 77
	world.commander.spent = 13
	world.commander.waves = 1
	world.commander.wave_count = 3
	world.commander.purse_hidden = false
	var ordinary := UiText.t("Waves %d/%d · %d enemy gold available")
	assert_eq(_line(world, 5), ordinary % [1, 3, 69])
	var script := ScriptedBattle.new()
	script.gold = 20
	world.siege.scripted = script
	assert_eq(_line(world, 5), ordinary % [1, 3, 89])
	world.commander.purse_hidden = true
	assert_eq(
		_line(world, 5),
		UiText.t("Waves %d/%d · the enemy's gold: %s") % [1, 3, UiText.UNKNOWN_PURSE]
	)
