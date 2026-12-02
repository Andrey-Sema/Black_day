class_name CreditsWindow
extends Window
## The authors of the music and sounds (data/credits.json), each with the work's title, its
## page and its license: what Creative Commons Attribution asks of every game that ships the
## work. The links open in the browser.

const PATH: String = "res://data/credits.json"

## Built when the window is made: the window can be created and freed without entering the
## tree (tests), and its fields must not be left as orphans.
var _text := RichTextLabel.new()


func _init() -> void:
	title = "Credits"
	exclusive = true
	transient = true
	visible = false
	min_size = Vector2i(560, 360)
	close_requested.connect(hide)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 16)
	add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	margin.add_child(content)
	_text.bbcode_enabled = true
	_text.selection_enabled = true
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.meta_clicked.connect(_open_link)
	content.add_child(_text)
	var done := Button.new()
	done.text = "Close"
	done.size_flags_horizontal = Control.SIZE_SHRINK_END
	done.pressed.connect(hide)
	content.add_child(done)


func open() -> void:
	_text.text = page(sections())
	popup_centered(Vector2i(720, 600))


## The sections of data/credits.json: {title, entries: [{work, author, source, license,
## license_url, files}]}. Empty when the file is missing or broken.
static func sections(path: String = PATH) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var data: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return result
	var list: Variant = (data as Dictionary).get("sections", [])
	if not list is Array:
		return result
	for section: Variant in list:
		if section is Dictionary:
			result.append(section)
	return result


## The credits as BBCode: per work its title, author, page and license, with links.
static func page(list: Array[Dictionary]) -> String:
	var lines := PackedStringArray()
	lines.append(TranslationServer.translate("Music and sounds of Black Day are the work of:"))
	for section in list:
		lines.append("")
		lines.append("[b]%s[/b]" % TranslationServer.translate(str(section.get("title", ""))))
		var entries: Variant = section.get("entries", [])
		if not entries is Array:
			continue
		for item: Variant in entries:
			if item is Dictionary:
				lines.append(_entry(item as Dictionary))
	lines.append("")
	lines.append(
		TranslationServer.translate(
			(
				"The recordings were trimmed, evened in loudness and converted to Ogg Vorbis for"
				+ " the game; nothing else was changed."
			)
		)
	)
	lines.append(TranslationServer.translate("Thank you to every author who shares their work."))
	return "\n".join(lines)


static func _entry(item: Dictionary) -> String:
	var work := _plain(str(item.get("work", "")))
	var author := _plain(str(item.get("author", "")))
	var source := str(item.get("source", ""))
	var license := str(item.get("license", ""))
	var license_url := str(item.get("license_url", ""))
	return (
		"• %s — [url=%s]OpenGameArt[/url] — [url=%s]%s[/url]"
		% [
			TranslationServer.translate('"%s" by %s') % [work, author],
			source,
			license_url,
			license,
		]
	)


## Square brackets in a title would start a BBCode tag.
static func _plain(text: String) -> String:
	return text.replace("[", "(").replace("]", ")")


func _open_link(meta: Variant) -> void:
	var url := str(meta)
	if url.begins_with("https://"):
		OS.shell_open(url)
