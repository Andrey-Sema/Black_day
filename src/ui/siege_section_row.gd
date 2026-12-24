class_name SiegeSectionRow
extends RefCounted
## The rows of wall section buttons on the siege panel. Every fortification order binds the
## panel to a rebuilt battle: the buttons stay while the wall has the same plan.


## What the buttons of [param wall] show; equal plans need no new buttons.
static func plan(wall: SiegeFortress) -> Array:
	var out: Array = [TranslationServer.get_locale()]
	for segment in wall.segments:
		out.append([segment.gate, UiText.place(wall, segment.index)])
	return out


## Fills each of [param rows] with one button a section; [param choose] gets its index.
static func fill(
	rows: Array[HBoxContainer], wall: SiegeFortress, choose: Callable
) -> Array[Button]:
	var made: Array[Button] = []
	for row in rows:
		for child in row.get_children():
			if child is Button:
				row.remove_child(child)
				child.queue_free()
		for segment in wall.segments:
			var button := Button.new()
			button.text = "⌂" if segment.gate else ""
			button.tooltip_text = UiText.place(wall, segment.index)
			button.custom_minimum_size = Vector2(34, 28)
			UiTiles.paint(button, &"gate" if segment.gate else &"neutral")
			button.toggle_mode = true
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(choose.bind(segment.index))
			row.add_child(button)
			made.append(button)
	return made
