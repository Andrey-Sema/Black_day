extends TestCase
## Lines said only when they fit (talk.json "when"): "watch the left" for a loss on the
## left, a call to push on only for a squad that advances.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_lines_fit_the_side_and_the_posture() -> void:
	var left := _line("Watch the left!", TalkCatalog.When.LEFT)
	var right := _line("Watch the right!", TalkCatalog.When.RIGHT)
	var push := _line("Push!", TalkCatalog.When.ADVANCING)
	var plain := _line("Gone.", TalkCatalog.When.ANY)
	var lines: Array = [left, right, push, plain]
	assert_eq(BattleTalk.usable_lines(lines, false, -1), [left, push, plain])
	assert_eq(BattleTalk.usable_lines(lines, false, 1), [right, push, plain])
	assert_eq(BattleTalk.usable_lines(lines, true, 0), [plain], "holding, nothing to the side")


func test_side_and_holding_come_from_the_battle() -> void:
	var world := SimWorld.new(db, 3, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(800, 500), Vector2.RIGHT)
	assert_eq(BattleTalk.side_of(squad, Vector2(820, 300)), -1, "up the screen is his left")
	assert_eq(BattleTalk.side_of(squad, Vector2(820, 700)), 1)
	assert_eq(BattleTalk.side_of(squad, Vector2(1200, 510)), 0, "ahead")
	squad.mode = SimSquad.Mode.ADVANCE
	squad.stance = SimSquad.Stance.DEFENSIVE
	assert_false(BattleTalk.holding(world, squad))
	squad.stance = SimSquad.Stance.HOLD_GROUND
	assert_true(BattleTalk.holding(world, squad))


func test_the_catalog_reads_when_and_rejects_unknown_values() -> void:
	var catalog := db.talk
	var found := false
	for line: TalkCatalog.Line in catalog.profiles[&"line"].lines[&"ally_down"]:
		found = found or line.when == TalkCatalog.When.LEFT
	assert_true(found, "the left-flank lines are marked")
	var broken := TalkCatalog.new()
	broken._line({"t": "Hm.", "when": "sideways"}, "test")
	assert_false(broken.errors.is_empty(), "unknown when")
	broken.errors.clear()


static func _line(text: String, when: TalkCatalog.When) -> TalkCatalog.Line:
	var line := TalkCatalog.Line.new()
	line.text = text
	line.when = when
	return line
