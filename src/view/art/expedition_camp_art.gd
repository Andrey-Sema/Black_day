class_name ExpeditionCampArt
extends RefCounted
## The original painted field kit. Reuse its files for both sides: no duplicate bakes or
## runtime recolour. The two extra ruin poses are assembled from the same stock paintings.

const WIDTH: float = 112.0
const ROOT := "res://assets/art/fortress/camp/"
const FOOTING := preload(ROOT + "expedition_footing.png")
const FOOTING_CELL := Vector2(144.0, 56.0)
const FOOTING_COLUMNS: Dictionary[StringName, int] = {
	&"barracks": 0, &"infirmary": 1, &"workshop": 2, &"warehouse": 3
}
## First used pixel row of each original PNG, for the name's height over the cloth.
const BODY_TOP: Dictionary[StringName, float] = {
	&"barracks": 1.0, &"infirmary": 1.0, &"workshop": 0.0, &"warehouse": 1.0
}
const BUILDINGS: Dictionary[StringName, Texture2D] = {
	&"barracks": preload(ROOT + "works_barracks.png"),
	&"infirmary": preload(ROOT + "works_infirmary.png"),
	&"workshop": preload(ROOT + "camp_works.png"),
	&"warehouse": preload(ROOT + "works_warehouse.png"),
}
const RUINS: Dictionary[StringName, Texture2D] = {
	&"barracks": preload(ROOT + "barons_ruined.png"),
	&"infirmary": preload(ROOT + "expedition_infirmary_ruined.png"),
	&"workshop": preload(ROOT + "workshop_ruins.png"),
	&"warehouse": preload(ROOT + "expedition_warehouse_ruined.png"),
}


static func texture(kind: StringName, intact: bool = true) -> Texture2D:
	return (BUILDINGS if intact else RUINS).get(kind)


## Single baked layer: track, stance under the structure, and soft foot shadows.
## Painted before the buildings so adjacent footprints never cover their bodies.
static func paint_footing(canvas: Node2D, kind: StringName, foot: Vector2, light: Color) -> void:
	var column: int = FOOTING_COLUMNS.get(kind, -1)
	if column < 0:
		return
	var source := Rect2(Vector2(column * FOOTING_CELL.x, 0.0), FOOTING_CELL)
	var destination := Rect2(foot - FOOTING_CELL * 0.5, FOOTING_CELL)
	canvas.draw_texture_rect_region(FOOTING, destination, source, Color(light, 1.0))


static func paint_body(canvas: Node2D, sprite: Texture2D, foot: Vector2, light: Color) -> void:
	var size := sprite.get_size() * (WIDTH / sprite.get_width())
	canvas.draw_texture_rect(
		sprite, Rect2(foot - size * Vector2(0.5, 0.96), size), false, Color(light, 1.0)
	)


## The sprite's highest opaque row in the same projection and anchor used for its body.
static func roof_at(
	kind: StringName, world_position: Vector2, kit: CampFactionArt.Kit = CampFactionArt.Kit.LEGACY
) -> Vector2:
	var sprite := BUILDINGS[kind]
	var body_top: float = BODY_TOP[kind]
	if kit == CampFactionArt.Kit.ERENWALD:
		var dressed := &"smithy" if kind == &"workshop" else kind
		var active := CampFactionArt.texture(kit, dressed)
		if active != null:
			sprite = active
			body_top = CampFactionArt.top(kit, dressed)
	var scale_px := WIDTH / sprite.get_width()
	var top := (body_top - float(sprite.get_height()) * 0.96) * scale_px
	return BattleSpace.project(world_position) + Vector2(0.0, 2.0 + top)


## World-anchored signs drawn over troops using only the last collected camp state.
class Signs:
	extends Node2D

	const LABEL_SIZE := 17
	const FILL := Color("fff0d4")
	const OUTLINE := Color("241d17")
	const TRACK := Color("352419")
	const DAMAGED := Color("ef9a59")
	var _roofs := PackedVector2Array()
	var _health := PackedFloat32Array()
	var _locale := ""

	func _init() -> void:
		_roofs.resize(StoryFieldCamp.BUILDINGS.size())
		_health.resize(_roofs.size())
		_health.fill(-1.0)
		hide()

	func collect(camp: StoryFieldCamp, kit: CampFactionArt.Kit = CampFactionArt.Kit.LEGACY) -> void:
		if camp == null and not visible:
			return
		var changed := false
		var shown := false
		var locale := TranslationServer.get_locale()
		if locale != _locale:
			_locale = locale
			changed = true
		for i in StoryFieldCamp.BUILDINGS.size():
			var kind := StoryFieldCamp.BUILDINGS[i]
			var machine: SiegeMachine = camp.entries.get(kind) if camp != null else null
			var share := -1.0
			if machine != null and machine.active():
				shown = true
				share = float(machine.hp) / float(maxi(1, machine.max_hp))
				var roof := ExpeditionCampArt.roof_at(kind, machine.pos, kit)
				if roof != _roofs[i]:
					_roofs[i] = roof
					changed = true
			if not is_equal_approx(share, _health[i]):
				_health[i] = share
				changed = true
		visible = shown
		if changed and shown:
			queue_redraw()

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		for i in StoryFieldCamp.BUILDINGS.size():
			var hp := _health[i]
			if hp < 0.0:
				continue
			var label_text := UiText.t(StoryFieldCamp.title(StoryFieldCamp.BUILDINGS[i]))
			var width := (
				font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
			)
			var roof := _roofs[i]
			var damaged := hp < 1.0
			var baseline := roof - Vector2(width * 0.5, 16.0 if damaged else 9.0)
			draw_string_outline(font, baseline, label_text, 0, -1, LABEL_SIZE, 4, OUTLINE)
			draw_string(font, baseline, label_text, 0, -1, LABEL_SIZE, FILL)
			if damaged:
				var bar := Rect2(roof - Vector2(19.0, 11.0), Vector2(38.0, 5.0))
				draw_rect(bar, TRACK)
				draw_rect(Rect2(bar.position + Vector2.ONE, Vector2(36.0 * hp, 3.0)), DAMAGED)
