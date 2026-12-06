extends TestCase
## Watchtower reports use the player's defenses and never move the simulation.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _world(west: bool = false) -> SimWorld:
	var world := SimWorld.new(db, 218, db.siege.march_field(west))
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	return world


func test_outer_west_breach_ranks_above_uncovered_east_wall() -> void:
	var world := _world(true)
	var wall := world.siege.fortress
	var west := wall.ring.rear_sections()[3]
	west.hp = 0
	var finding := DefenseReview.inspect(world)
	assert_eq(finding.most_at_risk, west.index)
	assert_true(finding.west)
	assert_true(DefenseReview.Issue.BREACH in finding.issues)


func test_open_gate_reports_unguarded_passage_and_stops_when_gate_is_closed() -> void:
	var world := _world()
	var wall := world.siege.fortress
	var gate := wall.segment(wall.gate_index)
	gate.leaves_open = true
	var report := DefenseReview.inspect(world)
	assert_eq(report.most_at_risk, gate.index)
	assert_true(DefenseReview.Issue.OPEN_GATE in report.issues)
	assert_true(DefenseReview.Issue.NO_FOOT in report.issues)
	world.spawn_squad(&"swordsman", 0, wall.face(gate, 0, 32.0), Vector2.RIGHT)
	report = DefenseReview.inspect(world)
	assert_false(DefenseReview.Issue.NO_FOOT in report.issues)
	gate.grate_raised = false
	report = DefenseReview.inspect(world)
	assert_false(DefenseReview.Issue.OPEN_GATE in report.issues)


func test_a_cannon_needs_powder_and_the_correct_bearing_to_cover_a_breach() -> void:
	var world := _world()
	var siege := world.siege
	var wall := siege.fortress
	var breach := wall.segments[2]
	breach.hp = 0
	var gun := SiegeTower.new(-1, db.siege.towers[&"cannon"])
	gun.set_ground(wall.face(breach, 1, 0.0), wall)
	siege.works.towers.append(gun)
	world.supplies = BattleSupplies.new({"powder": 0}, db.rules.economy)
	var report := DefenseReview.inspect(world)
	assert_eq(report.most_at_risk, breach.index)
	assert_true(DefenseReview.Issue.NO_POWDER in report.issues)
	assert_false(DefenseReview.Issue.DEAD_GROUND in report.issues)
	world.supplies.powder = 100
	assert_false(DefenseReview.Issue.NO_POWDER in DefenseReview.inspect(world).issues)
	gun.aim = 180
	assert_true(DefenseReview.Issue.DEAD_GROUND in DefenseReview.inspect(world).issues)


func test_clicking_a_watchtower_opens_a_localized_report_without_changing_state() -> void:
	var world := _world()
	var siege := world.siege
	var gate := siege.fortress.segment(siege.fortress.gate_index)
	gate.leaves_open = true
	siege.build_tower(1, &"watch")
	var watch := siege.tower_on(1)
	var view := TowerPopup.new()
	tree.root.add_child(view)
	var old_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	var before := world.checksum()
	var position := MarchFortress.tower_foot(siege, watch.site)
	assert_true(view.try_open(world, position, 1.0))
	assert_true(view._survey.visible)
	assert_eq(view._survey_title.text, "Доклад лейтенанта")
	assert_true("Ворота раскрыты" in view._survey_text.text)
	assert_eq(view._survey_text.text.count("."), 4)
	assert_eq(world.checksum(), before)
	siege.build_tower(siege.fortress.segments.size() - 3, &"arrow")
	var archer_tower := siege.tower_on(siege.fortress.segments.size() - 3)
	var arrow_position := MarchFortress.tower_foot(siege, archer_tower.site)
	assert_true(view.try_open(world, arrow_position, 1.0))
	assert_false(view._survey.visible)
	TranslationServer.set_locale(old_locale)
	view.free()


func test_hidden_enemy_choices_cannot_change_a_report() -> void:
	var world := _world()
	var report := DefenseReview.inspect(world)
	world.commander = AssaultDirector.new(db.rules.director, 2, 1, false)
	world.commander.main_section = 3
	world.commander.west_budget = 976
	world.spawn_squad(&"swordsman", 1, Vector2(1600, 800), Vector2.LEFT)
	var changed := DefenseReview.inspect(world)
	assert_eq(changed.most_at_risk, report.most_at_risk)
	assert_eq(changed.issues, report.issues)
	assert_eq(changed.score, report.score)


func test_an_outer_field_screen_breaks_the_tie_without_hiding_the_breach() -> void:
	var world := _world()
	var siege := world.siege
	var wall := siege.fortress
	var first := wall.segments[2]
	var second := wall.segments[6]
	first.hp = 0
	second.hp = 0
	assert_eq(DefenseReview.inspect(world).most_at_risk, first.index)
	var barricade := FieldWall.new(100, wall.face(first, 1, 125.0), false, 150)
	siege.works.walls.append(barricade)
	var brief := DefenseReview.inspect(world)
	assert_eq(brief.most_at_risk, second.index)
	assert_true(DefenseReview.Issue.BREACH in brief.issues)
