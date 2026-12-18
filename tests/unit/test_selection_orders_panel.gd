extends TestCase
## Checks the live order bar when a single pass summarises the selected squads.

var db: GameDB
var panel: SelectionPanel
var orders: BattleOrders
var foot: SimSquad
var archer: SimSquad
var other_archer: SimSquad
var rider: SimSquad


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var field := BattleSetup.open_field(
		db, 17, {&"pikeman": 1, &"archer": 2, &"gendarme": 1}, {&"militia": 1}
	)
	var archers: Array[SimSquad] = []
	for squad in field.squads:
		if squad.team != 0:
			continue
		match squad.def.id:
			&"pikeman":
				foot = squad
			&"archer":
				archers.append(squad)
			&"gendarme":
				rider = squad
	archer = archers[0]
	other_archer = archers[1]
	orders = BattleOrders.new()
	panel = SelectionPanel.new()
	tree.root.add_child(panel)


func after_each() -> void:
	panel.free()


func _show(squads: Array[SimSquad]) -> void:
	panel.update_selection(squads, orders, 0, db.rules.heroes)


func _assert_reason(button: Button, reason: String) -> void:
	assert_true(button.tooltip_text.contains(TranslationServer.translate(reason)))


func test_ranged_buttons_ignore_infantry_but_not_conflicting_shooters() -> void:
	archer.fire_mode = SimSquad.FireMode.VOLLEY
	other_archer.fire_mode = SimSquad.FireMode.HOLD_FIRE
	_show([foot, archer])
	assert_false(panel._buttons[&"fire_volley"].disabled)
	assert_true(panel._buttons[&"fire_volley"].button_pressed)
	_show([foot, archer, other_archer])
	assert_false(panel._buttons[&"fire_volley"].button_pressed)
	assert_false(panel._buttons[&"fire_hold_fire"].button_pressed)
	_show([foot])
	assert_true(panel._buttons[&"fire_hold_fire"].disabled)
	_assert_reason(panel._buttons[&"fire_hold_fire"], UiHints.NEEDS_SHOOTERS)
	_show([])
	_assert_reason(panel._buttons[&"fire_hold_fire"], UiHints.NO_SQUAD)


func test_mixed_stance_and_formation_change_without_advancing_a_tick() -> void:
	var formation := panel._buttons[&"formation_tight"]
	var stance := panel._buttons[&"stance_defensive"]
	var wedge := panel._buttons[&"formation_wedge"]
	for squad: SimSquad in [rider, foot]:
		squad.formation = FormationDef.Kind.TIGHT
		squad.stance = SimSquad.Stance.DEFENSIVE
	_show([rider])
	assert_false(wedge.disabled)
	_show([rider, foot])
	assert_true(wedge.disabled)
	_assert_reason(wedge, UiHints.NEEDS_CAVALRY)
	assert_true(formation.button_pressed)
	assert_true(stance.button_pressed)
	foot.formation = FormationDef.Kind.LOOSE
	foot.stance = SimSquad.Stance.AGGRESSIVE
	_show([rider, foot])
	assert_false(formation.button_pressed)
	assert_false(stance.button_pressed)
	_show([rider])
	assert_true(formation.button_pressed)
	assert_true(stance.button_pressed)
	orders.armed_action = &"set_rally_point"
	_show([])
	assert_true(panel._buttons[&"set_rally_point"].button_pressed)
