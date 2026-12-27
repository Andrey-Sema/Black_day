extends TestCase
## A signed ordinary funded rehearsal dawn, earned by winning the prior days and
## raids. Day five cannot add any reinforcement credit to its existing treasury.

const Lean = preload("res://tests/sim/lean_enemy.gd")
const Assist = preload("res://tools/act1_bot_assist.gd")
const Play = preload("res://tools/act1_play.gd")
const DAY = preload("res://tools/act1_defense_bot.gd").CampaignDay


func test_paid_wall_garrison_covers_independent_arcs_and_holds_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var signed := FileAccess.get_file_as_string(
		"res://tests/sim/fixtures/cinder_yard_d5_morning.json"
	)
	var state := CampaignCodec.decode(signed, db)
	if state == null or state.day != 5 or state.story_id != "cinder_yard":
		fail("the ordinary rehearsal must restore its authenticated last dawn")
		return
	var ledger_first := state.ledger.entries.size()
	var treasury := state.gold
	# Squads of five share wall modules, archers fill theirs: this plan is about sharing.
	db.rules.act1_bot.gunner_powder = 1
	DAY.prepare(db, state)
	var paid := Assist.reinforce_tactical(db, state, 0)
	assert_false(paid.is_empty(), "the lawful plan is admitted to the real owner")
	assert_eq(Play._assist_spent(state, ledger_first), 0)
	assert_true(state.gold < treasury)
	var missing := _wall_problem(db, state)
	assert_eq(missing, "")
	Lean.thin(db)  # the posts are under test here, not the balance of the fifth day
	var play := Play.new(db)
	var report := Play.Scene.new()
	assert_eq(play._fight_day(state, report), "")
	assert_eq(report.battles, 1, "the admitted owner must finish and replay its outcome")
	assert_eq(state.phase, CampaignState.Phase.VICTORY)


static func _wall_problem(db: GameDB, state: CampaignState) -> String:
	var wall := DAY._morning(db, state).fortress
	var arcs := [0, 0, 0, 0]
	var mask: Dictionary[int, int] = {}
	var shared := false
	for row: Dictionary in state.roster:
		var def := db.get_unit(StringName(str(row["kind"])))
		if not RangedWallSlots.eligible(def):
			continue
		var seats := CampaignDeployment.seats_of(row)
		if seats.is_empty():
			continue
		if not RangedWallSlots.valid(wall, seats, mask):
			return "a pair of squads overbooks the wall"
		for module: int in RangedWallSlots.modules_of(seats):
			shared = shared or mask.has(module)
		RangedWallSlots.reserve(mask, seats)
		for seat: int in seats:
			var section := wall.segment(RangedWallSlots.module_of(seat))
			var arc := 0 if section.index < wall.segments.size() else 1 + wall.ring.run_of(section)
			arcs[arc] += 1
	if not shared:
		return "no independent squads shared a wall module"
	# The road's wall takes the most; every other approach still has its full squad of bows.
	if DataConvert.to_int(arcs.min()) < 10:
		return "the shared seats leave an independent approach undercovered: " + str(arcs)
	return ""
