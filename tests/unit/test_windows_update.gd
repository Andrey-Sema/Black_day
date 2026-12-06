extends TestCase


func test_latest_release_status_is_distinct_from_network_failure() -> void:
	var dialog := WindowsUpdateWindow.new()
	tree.root.add_child(dialog)
	var old := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	assert_eq(dialog._caption("latest", "0.26.0"), "У тебя уже последняя версия.")
	assert_true("0.27.0" in dialog._caption("downloading", "0.27.0"))
	assert_false("последняя версия" in dialog._caption("failed", ""))
	assert_false("последняя версия" in dialog._caption("ahead", "0.25.0"))
	TranslationServer.set_locale(old)
	dialog.free()


func test_update_button_is_never_available_in_pause_menu() -> void:
	var menu := GameMenu.new()
	tree.root.add_child(menu)
	menu.open(GameMenu.Mode.PAUSE)
	assert_false(menu.has_item(&"update_windows"))
	menu.free()


func test_latest_marker_notifies_without_restarting() -> void:
	var dialog := WindowsUpdateWindow.new()
	tree.root.add_child(dialog)
	dialog._stage = "user://updater-test-marker"
	dialog._pid = OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dialog._stage))
	var marker := dialog._stage.path_join("latest.txt")
	var file := FileAccess.open(marker, FileAccess.WRITE)
	file.store_string("0.26.0")
	file.close()
	dialog.show()
	dialog._poll()
	assert_eq(dialog.dialog_text, dialog.tr("You already have the latest version."))
	assert_eq(dialog._pid, -1, "no restart")
	assert_true(dialog.visible)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(marker))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://updater-test-marker"))
	dialog.free()
