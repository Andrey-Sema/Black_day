extends TestCase
## A big garrison on the bottom roster (SquadTray): from STACK_FROM squads the squads of one
## kind and group fold into one card, a press on it picks them all, and the fold follows groups.

const KINDS: Array[StringName] = [&"militia", &"archer", &"pikeman"]

var _tray: SquadTray


func after_each() -> void:
	if is_instance_valid(_tray):
		_tray.free()


func _world(count: int) -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	for index in count:
		var at := Vector2(300.0 + (index % 10) * 60.0, 300.0 + (index / 10) * 60.0)
		world.spawn_squad(KINDS[index % KINDS.size()], 0, at, Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(1500.0, 300.0), Vector2.LEFT)
	return world


func _kind_ids(world: SimWorld, kind: StringName) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and squad.def.id == kind:
			ids.append(squad.id)
	return ids


func test_a_small_army_keeps_one_card_a_squad() -> void:
	var world := _world(SquadTray.STACK_FROM - 1)
	var selection := Selection.new(0)
	_tray = SquadTray.new()
	_tray.refresh(world, selection, 0)
	assert_eq(_tray._by_id.size(), SquadTray.STACK_FROM - 1)
	assert_eq(_tray._cards.get_child_count(), SquadTray.STACK_FROM - 1)
	assert_true(_tray._stacks.is_empty())
	assert_false(_tray._stack.visible)


func test_forty_five_squads_fold_by_kind_and_a_press_picks_the_whole_card() -> void:
	var world := _world(45)
	var selection := Selection.new(0)
	_tray = SquadTray.new()
	_tray.squad_selected.connect(selection.toggle_id)
	_tray.refresh(world, selection, 0)
	assert_true(_tray._stack.visible)
	assert_eq(_tray._stacks.size(), KINDS.size())
	assert_eq(_tray._cards.get_child_count(), KINDS.size())
	assert_eq(_tray._by_id.size(), 45, "every squad still finds its card")
	var archers := _kind_ids(world, &"archer")
	assert_eq(archers.size(), 15)
	var card := _tray._by_id[archers[0]]
	assert_true(card.text.contains("×15"), card.text)
	_tray._begin_pointer(archers[3], Vector2.ZERO)
	assert_eq(_tray._drag_ids, archers)
	_tray._finish_pointer(Vector2.ZERO, false)
	assert_eq(selection.ids(), archers)
	# Adding another card keeps the archers and picks every militia squad too.
	var militia := _kind_ids(world, &"militia")
	_tray._last_selection = selection.ids()
	_tray._select_many(militia, true)
	assert_eq(selection.ids().size(), archers.size() + militia.size())
	# Adding a card that is picked already drops it again.
	_tray._last_selection = selection.ids()
	_tray._select_many(archers, true)
	assert_eq(selection.ids(), militia)


func test_groups_split_the_fold_and_switching_it_off_shows_every_squad() -> void:
	var world := _world(30)
	var selection := Selection.new(0)
	_tray = SquadTray.new()
	_tray.refresh(world, selection, 0)
	var pikes := _kind_ids(world, &"pikeman")
	var layout := selection.group_layout()
	for index in 4:
		layout.move(pikes[index], 2)
	_tray.refresh(world, selection, 0)
	assert_eq(_tray._stacks.size(), KINDS.size() + 1)
	var grouped := _tray._by_id[pikes[0]]
	assert_true(grouped.text.begins_with("2 · ×4"), grouped.text)
	assert_true(grouped != _tray._by_id[pikes[5]])
	_tray._stack.button_pressed = false
	_tray.refresh(world, selection, 0)
	assert_true(_tray._stacks.is_empty())
	assert_eq(_tray._cards.get_child_count(), 30)


func test_a_fallen_first_squad_leaves_its_card_working() -> void:
	var world := _world(30)
	var selection := Selection.new(0)
	_tray = SquadTray.new()
	_tray.squad_selected.connect(selection.toggle_id)
	_tray.refresh(world, selection, 0)
	var archers := _kind_ids(world, &"archer")
	var card := _tray._by_id[archers[0]]
	world.get_squad(archers[0]).members.clear()  # the first archers fell
	_tray.refresh(world, selection, 0)
	assert_eq(_tray._by_id[archers[1]], card, "the card stays for the others")
	assert_false(_tray._by_id.has(archers[0]))
	assert_true(card.text.contains("×9"), card.text)
	_tray._begin_pointer(archers[1], Vector2.ZERO)
	_tray._finish_pointer(Vector2.ZERO, false)
	assert_eq(selection.ids(), archers.slice(1))
