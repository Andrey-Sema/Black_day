extends TestCase
## The credits screen names the author, page and license of every recording the game ships
## (Creative Commons Attribution asks it of the CC BY works).


func test_every_recording_is_credited_with_author_page_and_license() -> void:
	var credited: Dictionary[String, String] = {}
	for section in CreditsWindow.sections():
		for item: Dictionary in section["entries"]:
			assert_false(str(item["author"]).is_empty(), str(item["work"]))
			assert_true(str(item["source"]).begins_with("https://"), str(item["work"]))
			assert_true(str(item["license_url"]).begins_with("https://creativecommons.org/"))
			for file: Variant in item["files"]:
				assert_true(
					FileAccess.file_exists("res://assets/audio/" + str(file)), "%s exists" % file
				)
				if not str(credited.get(str(file), "")).begins_with("CC BY"):  # a mix of works
					credited[str(file)] = str(item["license"])
	var notes := FileAccess.get_file_as_string("res://assets/CREDITS.md")
	var recordings := 0
	for line in notes.split("\n"):
		if not (line.begins_with("| `assets/audio/") and line.contains("opengameart.org")):
			continue
		recordings += 1
		var file := line.get_slice("`", 1).get_file()
		assert_true(credited.has(file), file + " is on the credits screen")
		if line.contains("CC-BY"):
			assert_true(
				str(credited.get(file, "")).begins_with("CC BY"), file + ": its CC BY license"
			)
	assert_true(recordings > 40, "the recordings are found in CREDITS.md")


func test_the_credits_page_lists_each_work_with_links() -> void:
	var text := CreditsWindow.page(CreditsWindow.sections())
	for author: String in ["DJ K-ManZ", "jan125", "Eric Matyas, www.soundimage.org", "JC Sounds"]:
		assert_true(text.contains(author), author)
	assert_true(text.contains("[url=https://creativecommons.org/licenses/by/4.0/]CC BY 4.0[/url]"))
	assert_true(text.contains("[url=https://opengameart.org/content/band-of-thieves]"))
	assert_true(text.contains("Ogg Vorbis"), "says how the recordings were changed")


func test_the_title_menu_opens_the_credits() -> void:
	var menu := GameMenu.new()
	tree.root.add_child(menu)
	await frames(1)
	assert_true(menu.has_item(&"credits"))
	var window := CreditsWindow.new()
	tree.root.add_child(window)
	window.open()
	await frames(1)
	assert_true(window.visible)
	window.hide()
	window.queue_free()
	menu.queue_free()
	await frames(2)
