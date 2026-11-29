extends TestCase
## Every text the player sees in Russian is Russian: builds the whole HUD in the "ru" locale,
## opens every command page and the field guide, and looks for words left in English.

## Words that stay English on purpose (the battle rating) or are not words (units, keys).
const ALLOWED: PackedStringArray = [
	"Excellent", "Good", "Normal", "HP", "Esc", "Ctrl", "Shift", "Alt", "LMB", "RMB", "MMB", "Space"
]


func test_the_command_pages_and_the_guide_are_translated() -> void:
	var locale := TranslationServer.get_locale()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 3, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var script: GDScript = load("res://src/ui/battle_hud.gd")
	var hud: CanvasLayer = script.new()
	(hud.get("options") as GameOptions).language = "ru"  # the HUD composes texts in it
	tree.root.add_child(hud)
	hud.call("build", InputConfig.new("user://test_translations_bindings.cfg"))
	TranslationServer.set_locale("ru")
	var campaign: CampaignPanel = hud.get("campaign_panel")
	campaign.bind(db, state)
	campaign.update_state(state, world, "")
	var siege: SiegePanel = hud.get("siege_panel")
	siege.bind_scenario(world.siege)
	siege.update_scenario(world, [] as Array[SimSquad], true)
	var guide: FieldGuide = hud.get("field_guide")
	guide.bind(db)
	var bar: CommandBar = hud.get("bar")
	hud.call("update_tabs", true, true)
	var found: Dictionary[String, bool] = {}
	for page in bar.page_ids():
		bar.show_page(page)
		_collect(hud, found)
	bar.show_page(&"army")
	for kind: StringName in UiTiles.TROOP_CLASSES + [CampaignPanel.SQUADS]:
		campaign.show_class(kind)
		_collect(hud, found)
	guide.toggle()
	for kind: StringName in UiTiles.TROOP_CLASSES + [FieldGuide.ENEMIES]:
		guide.show_class(kind)
		_collect(guide, found)
	guide._tabs.current_tab = 1
	for index in GuideText.TOPICS.size():
		guide.show_topic(index)
		_collect(guide, found)
	hud.free()
	TranslationServer.set_locale(locale)
	var missing: PackedStringArray = found.keys()
	missing.sort()
	assert_true(missing.is_empty(), "untranslated:\n  " + "\n  ".join(missing))


## Every shown text of [param root] and its children with an English word in Russian.
func _collect(root: Node, found: Dictionary[String, bool]) -> void:
	for text in _texts(root):
		if _english(text):
			found[text] = true
	for child in root.get_children():
		_collect(child, found)


func _texts(node: Node) -> PackedStringArray:
	var texts: PackedStringArray = []
	var control := node as Control
	if control == null or not control.is_visible_in_tree():
		return texts
	for property: String in ["text", "tooltip_text"]:
		if property in node:
			var raw := str(node.get(property))
			texts.append(String(node.tr(raw)) if node.can_auto_translate() else raw)
	if node is TabContainer:
		var tabs := node as TabContainer
		for index in tabs.get_tab_count():
			texts.append(String(node.tr(tabs.get_tab_title(index))))
	return texts


func _english(text: String) -> bool:
	var regex := RegEx.create_from_string("[A-Za-z]{3,}")
	for found in regex.search_all(text):
		if found.get_string() not in ALLOWED:
			return true
	return false
