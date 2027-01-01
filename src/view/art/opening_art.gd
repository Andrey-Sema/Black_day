class_name OpeningArt
extends RefCounted
## The opening task's mark on the field (SimWorld.opening): the reserve's circle filling up as
## squads hold it, or the escort's cart and its ring. Drawn over the fortress on every tick.

const GOLD_CARGO := preload("res://assets/art/fortress/citadel/supply_cart_gold.png")
const POWDER_CARGO := preload("res://assets/art/fortress/citadel/supply_cart_powder.png")


static func paint(canvas: Node2D, world: SimWorld, light: Color) -> void:
	_evacuation_cargo(canvas, world, light)
	var task := world.opening
	if task == null or task.complete or task.kind == "relief":
		return
	var foot := BattleSpace.project(task.point)
	var color := Color("d8b96a") if task.escorted and not task.blocked else Color("947d5a")
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, BattleSpace.DEPTH))
	if task.kind == "reserve":
		# A marked zone, not a stray line: a soft fill, a firm rim and the hold filling it up.
		var zone := Color("f0cc6a")
		canvas.draw_circle(Vector2.ZERO, task.radius, Color(zone, 0.2), true, -1.0, true)
		canvas.draw_arc(Vector2.ZERO, task.radius, 0.0, TAU, 64, Color(0, 0, 0, 0.45), 6.0, true)
		canvas.draw_arc(Vector2.ZERO, task.radius, 0.0, TAU, 64, zone, 3.0, true)
		var share := clampf(float(task.held) / maxf(1.0, float(task.needed)), 0.0, 1.0)
		if share > 0.0:
			var arc := -PI * 0.5 + TAU * share
			canvas.draw_arc(
				Vector2.ZERO, task.radius - 8.0, -PI * 0.5, arc, 48, Color.WHITE, 5.0, true
			)
	else:
		canvas.draw_arc(Vector2.ZERO, task.radius, 0.0, TAU, 48, Color(color, 0.58), 2.5, true)
	canvas.draw_set_transform(Vector2.ZERO)
	if task.kind == "escort":
		var whole := world.siege.scripted != null  # the battle is about it, not a side task
		var width := 104.0 if whole else 66.0
		CitadelBuildings.paint(canvas, CitadelCourt.SUPPLY_CART, foot, width, light)
		if whole:
			var name := UiText.t("Caravan")
			var font := ThemeDB.fallback_font
			var wide := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			var over := foot + Vector2(-wide * 0.5, -width * 0.7)
			SiegeView._label(canvas, over + Vector2(1.5, 1.5), name, Color(0, 0, 0, 0.85), 18)
			SiegeView._label(canvas, over, name, Color("ffe08a"), 18)
	else:
		var text := UiText.t("Reserve") + ": " + UiText.t("Keep a squad in the reserve circle")
		var size := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
		var at := foot + Vector2(-size.x * 0.5, 6.0)
		SiegeView._label(canvas, at + Vector2(1.5, 1.5), text, Color(0, 0, 0, 0.85), 16)
		SiegeView._label(canvas, at, text, Color("fff1c8"), 16)


## These are selectable native resident squads, not a second moving entity.
## Draw the existing supply cart at the loaded company's anchor; the renderer
## never decides whether a company or cargo has survived.
static func _evacuation_cargo(canvas: Node2D, world: SimWorld, light: Color) -> void:
	var script := world.siege.scripted
	if script == null or script.cargo.is_empty() or not script.open:
		return
	var kinds: Array[String] = []
	for kind: String in StoryOperationCargo.COMMODITIES:
		if DataConvert.to_int(script.cargo.get(kind)) > 0:
			kinds.append(kind)
	for index in mini(kinds.size(), script.resident_company_ids.size()):
		var squad := world.get_squad(script.resident_company_ids[index])
		var kind := kinds[index]
		if squad == null or not squad.is_alive():
			continue
		var foot := BattleSpace.project(squad.anchor)
		CitadelBuildings.paint(canvas, cargo_texture(kind), foot, 82.0, light)
		var caption := (
			UiText.t("Gold convoy: %d") if kind == "gold" else UiText.t("Powder convoy: %d")
		)
		var name := caption % DataConvert.to_int(script.cargo[kind])
		var wide := ThemeDB.fallback_font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var at := foot + Vector2(-wide * 0.5, -58.0)
		SiegeView._label(canvas, at + Vector2(1.5, 1.5), name, Color(0, 0, 0, 0.9), 16)
		SiegeView._label(canvas, at, name, Color("ffe08a"), 16)


## Display art only: no delivery inference and no extra moving entity.
static func cargo_texture(kind: String) -> Texture2D:
	match kind:
		"gold":
			return GOLD_CARGO
		"powder":
			return POWDER_CARGO
	return CitadelCourt.SUPPLY_CART
