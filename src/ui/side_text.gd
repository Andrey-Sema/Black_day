class_name SideText
extends RefCounted
## What the player reads about the sides of the castle: the plan of the waves while preparing,
## the next wave and the columns in sight during a battle (SideForecast).

const PLAN_HINT := (
	"Shares of each wave's gold, roughly. A column for the north or south picks the weaker of"
	+ " the two walls when it enters the field: squads on a wall, towers and whole masonry"
	+ " send it to the other one. When both are named, a column comes at each, on half of that gold."
)


## Every wave of the coming assault, a line each; empty when there is nothing to foresee.
static func plan(world: SimWorld) -> String:
	var written := ScriptText.sides(world)
	if not written.is_empty():
		return UiText.t("Columns are expected from: %s") % written
	if not SideForecast.known(world) or not world.commander.west_front:
		return ""
	var lines := PackedStringArray()
	for index in range(world.commander.waves, world.commander.wave_count):
		lines.append(UiText.t("Wave %d: %s") % [index + 1, fronts(world, index)])
	return "\n".join(lines)


## The next wave with its countdown and the columns in sight.
static func battle(world: SimWorld) -> String:
	var lines := PackedStringArray()
	# A written battle's columns do not follow the director's shares.
	var forecast := SideForecast.known(world) and ScriptText.sides(world).is_empty()
	if forecast and world.commander.west_front:
		var d := world.commander
		if d.waves < d.wave_count:
			var seconds := ceili(float(maxi(0, d.next_wave - world.tick)) / SimWorld.TICK_RATE)
			lines.append(UiText.t("Next wave in %d s: %s") % [seconds, fronts(world, d.waves)])
		else:
			lines.append(UiText.t("The last wave is on the field"))
	for column in SideForecast.columns(world):
		var place := UiText.place(world.siege.fortress, column.section.index)
		lines.append(UiText.t("Enemy column: %s · %d men") % [place, column.men])
	return "\n".join(lines)


## The lines of battle() in a small label right under the panel's heading.
static func fill(heading: Label, world: SimWorld, fighting: bool) -> void:
	var label := heading.get_parent().get_node_or_null("Sides") as Label
	if label == null:
		label = Label.new()
		label.name = "Sides"
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.add_theme_font_size_override("font_size", 16)
		heading.add_sibling(label)
	label.text = battle(world) if fighting else ""
	label.visible = not label.text.is_empty()


static func fronts(world: SimWorld, index: int) -> String:
	var other := SideForecast.share(world)
	match SideForecast.second(world, index):
		SideForecast.Second.WEST:
			return UiText.t("east ~%d%%, west ~%d%%") % [100 - other, other]
		SideForecast.Second.NORTH_OR_SOUTH:
			return UiText.t("east ~%d%%, north or south ~%d%%") % [100 - other, other]
		SideForecast.Second.NORTH_AND_SOUTH:
			return UiText.t("east ~%d%%, north and south ~%d%%") % [100 - other, other]
	return UiText.t("east only")
