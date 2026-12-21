extends TestCase
## Mornings after the third (the act 1 bot's real campaigns, tools/act1_play.gd): the owner
## used to admit only the second and third mornings, and refused the doctrines a long
## campaign buys (tower_reach, hero_morale). Each fourth morning below was refused at tick 0.
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const LINDEN := "res://tests/sim/fixtures/linden_gate_d4_morning.json"
const WHITE := "res://tests/sim/fixtures/white_mill_d4_morning.json"
const SALT := "res://tests/sim/fixtures/salt_road_d4_morning.json"
const CATHEDRAL := "res://tests/sim/fixtures/white_mill_d3_cathedral_morning.json"


## Linden Gate's fourth morning: a courtyard on day 4 and heroes with the Heraldry doctrine.
func test_linden_fourth_morning_with_hero_morale_is_admitted() -> void:
	var w := _admitted(LINDEN)
	if w != null:
		assert_eq(w.commander.camp_day, 4)
		assert_true(Doctrine.amount(w.supplies.doctrine, "hero_morale") > 0)


## White Mill's fourth morning: the doctrine's longer tower reach travels in every tower row.
func test_white_fourth_morning_with_tower_reach_is_admitted() -> void:
	var w := _admitted(WHITE)
	if w != null:
		assert_eq(w.commander.camp_day, 4)
		assert_true(w.siege.tower_reach > 0, "the towers shoot farther")


## Salt Road's fourth morning: the barn's officer still waits to be armed after the third
## morning, and the owner used to admit his typed squad only on the third.
func test_salt_fourth_morning_with_the_barn_officer_is_admitted() -> void:
	var w := _admitted(SALT)
	if w != null:
		assert_eq(w.commander.camp_day, 4)


## White Mill's third morning: the bot raised a cathedral, a courtyard site the owner refused.
func test_white_third_morning_with_a_cathedral_is_admitted() -> void:
	var w := _admitted(CATHEDRAL)
	if w != null:
		assert_eq(w.commander.camp_day, 3)
		assert_true(w.supplies.buildings.has("cathedral"), "the courtyard has its cathedral")


func _admitted(path: String) -> SimWorld:
	if not NativeBridge.enabled or not NativeBridge.available():
		return null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
	if state == null:
		fail("%s must load" % path)
		return null
	DefenseBot.CampaignDay.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("the campaign begins the battle")
		return null
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits it: %s" % SimRoute.refusal(w, true))
		return null
	runner.start(1)
	runner.collect()
	assert_true(runner.live.stopped.is_empty(), "the owner runs its first tick")
	assert_eq(w.cpp_ticks, 1)
	assert_empty(w.validate())
	return w
