extends TestCase
## The side menu shows the key-bound orders as buttons (a player's report, 0.18.0).


func test_side_menu_buttons_do_what_their_keys_do() -> void:
	var menu := SideMenu.new()
	tree.root.add_child(menu)
	var asked: Array[StringName] = []
	menu.action.connect(func(id: StringName) -> void: asked.append(id))
	var heroes: Array[bool] = []
	menu.hero.connect(func() -> void: heroes.append(true))
	var buttons: Array[Button] = []
	for child in menu.find_children("*", "Button", true, false):
		buttons.append(child as Button)
	for button in buttons:
		button.pressed.emit()
	for entry: Array in SideMenu.ENTRIES:
		var id: StringName = entry[0]
		if id != &"":
			assert_true(id in asked, "%s has a button" % id)
			assert_true(InputConfig.ACTIONS.has(id), "%s is a key action" % id)
	assert_eq(heroes.size(), 1, "the hero's ability has a button too")
	menu.set_folded(true)
	assert_true(menu.is_folded())
	menu.set_folded(false)
	assert_false(menu.is_folded())
	menu.queue_free()
	await tree.process_frame
