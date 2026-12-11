extends TestCase
## The shared look (UiTheme) is complete and its painted pictures are well formed.


func test_theme_styles_the_plain_widgets() -> void:
	var theme := UiTheme.build()
	assert_true(theme == UiTheme.build(), "built once")
	for kind: StringName in [&"Button", &"OptionButton", &"MenuButton"]:
		for state: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
			assert_true(theme.has_stylebox(state, kind), "%s %s" % [kind, state])
	for state: StringName in [&"checked", &"unchecked", &"checked_disabled", &"unchecked_disabled"]:
		var icon := theme.get_icon(state, &"CheckButton")
		assert_eq(icon.get_size(), Vector2(40, 22), String(state))
	assert_true(theme.has_icon(&"grabber", &"HSlider"))
	assert_true(theme.has_stylebox(&"panel", &"TooltipPanel"))
	assert_true(theme.has_stylebox(&"embedded_border", &"Window"))


func test_switch_pictures_differ_and_have_soft_edges() -> void:
	var theme := UiTheme.build()
	var on := theme.get_icon(&"checked", &"CheckButton").get_image()
	var off := theme.get_icon(&"unchecked", &"CheckButton").get_image()
	assert_true(on.get_pixel(29, 11).a > 0.9, "the knob sits right when on")
	assert_true(off.get_pixel(11, 11).a > 0.9, "and left when off")
	assert_true(on.get_pixel(0, 0).a < 0.05, "corners stay clear")
	var soft := false
	for x in 40:
		var alpha := on.get_pixel(x, 1).a
		soft = soft or (alpha > 0.05 and alpha < 0.95)
	assert_true(soft, "edges are antialiased")
	var dim := theme.get_icon(&"checked_disabled", &"CheckButton").get_image()
	assert_true(dim.get_pixel(29, 11).a < on.get_pixel(29, 11).a, "a disabled switch is dim")


func test_binding_names_of_mouse_buttons_are_translated() -> void:
	var previous := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	assert_eq(InputBindingsWindow.readable("Shift+Left Mouse Button"), "Shift+Левая кнопка мыши")
	assert_eq(InputBindingsWindow.readable("K"), "K")
	TranslationServer.set_locale(previous)
