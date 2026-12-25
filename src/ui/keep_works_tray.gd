class_name KeepWorksTray
extends PanelContainer
## Keep works on the story map: renown to spend and the next rank of each branch.

signal bought(branch: String)


## Builds the tray's words and buttons; returns the buttons for the map's own style.
func fill(rules: KeepRules, profile: StoryProfile, catalog: StoryCatalog) -> Array[Button]:
	var renown := profile.renown(rules, catalog)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	add_child(content)
	var title := Label.new()
	title.text = tr("Keep upgrades · Renown: %d") % renown
	title.tooltip_text = tr("Gain 1 renown per siege won, plus 1 for defeating a boss.")
	title.add_theme_color_override("font_color", Color("e8cca0"))
	content.add_child(title)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 6)
	content.add_child(row)
	var buttons: Array[Button] = []
	for branch in KeepWorks.BRANCHES:
		var rank := KeepWorks.rank(profile.keep, branch)
		var cost := KeepWorks.next_cost(rules, profile.keep, branch)
		var button := Button.new()
		button.text = (
			tr("%s %d/%d · complete") % [tr(branch.capitalize()), rank, KeepWorks.MAX_RANK]
			if cost == 0
			else (
				tr("%s %d/%d → rank %d · %d renown")
				% [tr(branch.capitalize()), rank, KeepWorks.MAX_RANK, rank + 1, cost]
			)
		)
		button.tooltip_text = tr(UiHints.KEEP_WORKS[branch])
		button.disabled = cost == 0 or renown < cost
		button.pressed.connect(func() -> void: bought.emit(branch))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
		buttons.append(button)
	return buttons
