extends TestCase


func test_release_status_shows_both_versions_in_russian() -> void:
	var dialog := WindowsUpdateWindow.new()
	tree.root.add_child(dialog)
	var old := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	var installed := WindowsUpdateWindow._installed_version()
	var latest := dialog._caption("latest", installed)
	assert_eq(
		latest,
		(
			"Обновление не требуется.\n\nУстановленная версия: %s\nВерсия в канале обновлений: %s"
			% [installed, installed]
		)
	)
	var ahead := dialog._caption("ahead", "0.25.0")
	assert_eq(
		ahead,
		(
			"Установленная сборка новее. Обновление не требуется."
			+ "\n\nУстановленная версия: %s\nВерсия в канале обновлений: 0.25.0" % installed
		)
	)
	var download := dialog._caption("downloading", "9.0.0")
	assert_true("Скачиваем и проверяем обновление" in download)
	assert_true("Версия в канале обновлений: 9.0.0" in download)
	for state: String in ["checking", "failed"]:
		var caption := dialog._caption(state, "")
		assert_true("Установленная версия: %s" % installed in caption)
		assert_false("Версия в канале обновлений:" in caption)
		assert_false("Обновление не требуется" in caption)
	assert_true(dialog.dialog_autowrap)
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
	file.store_string(WindowsUpdateWindow._installed_version())
	file.close()
	dialog.show()
	dialog._poll()
	assert_eq(
		dialog.dialog_text, dialog._caption("latest", WindowsUpdateWindow._installed_version())
	)
	assert_eq(dialog._pid, -1, "no restart")
	assert_true(dialog.visible)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(marker))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://updater-test-marker"))
	dialog.free()


func test_ahead_marker_on_exit_does_not_downgrade() -> void:
	var dialog := WindowsUpdateWindow.new()
	tree.root.add_child(dialog)
	dialog._stage = "user://updater-test-ahead"
	dialog._pid = OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dialog._stage))
	var marker := dialog._stage.path_join("ahead.txt")
	var file := FileAccess.open(marker, FileAccess.WRITE)
	file.store_string("0.25.0")
	file.close()
	dialog.show()
	dialog._check_exit()
	assert_eq(dialog.dialog_text, dialog._caption("ahead", "0.25.0"))
	assert_eq(dialog._pid, -1, "no restart or downgrade")
	assert_true(dialog.visible)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(marker))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://updater-test-ahead"))
	dialog.free()
