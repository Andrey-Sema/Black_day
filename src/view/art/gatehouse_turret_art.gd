class_name GatehouseTurretArt
extends RefCounted
## Split the already-baked west/east gate art at the masonry seam. The blue roof and its
## outer pier do not disappear when the gate itself breaks, and vice versa.

const REAR_SEAM: float = 72.0
const FRONT_SEAM: float = 121.0


static func paint(
	canvas: Node2D,
	block: SiegeSegment,
	turret: SiegeTower,
	catalog: SiegeCatalog,
	foot: Vector2,
	tint: Color,
	atlas: Texture2D,
	look: int
) -> void:
	var west := turret.facing().x < 0.0
	var origin := foot - MarchFortress.FOOT
	var size := MarchFortress.CELL
	var seam := REAR_SEAM if west else FRONT_SEAM
	var left := Rect2(origin, Vector2(seam, size.y))
	var right := Rect2(origin + Vector2(seam, 0), Vector2(size.x - seam, size.y))
	var gate := right if west else left
	var tower := left if west else right
	var previous := MarchFortress.clip
	var growth := WallGrowth.sheet(atlas, look, 0)
	_paint_piece(canvas, gate, previous, MarchFortress.gate_cell(block), foot, tint, atlas, growth)
	if turret.hp > 0 and not turret.ring_masked:
		var maximum := turret.max_hp(catalog)
		var state := 0 if turret.hp * 2 > maximum else (1 if turret.hp * 5 > maximum else 2)
		var cell := state * 4
		_paint_piece(canvas, tower, previous, cell, foot, tint, atlas, growth)
		if not previous.has_area():
			var at := BattleSpace.project(turret.ground, 154.0) - Vector2(13, 4)
			var bar := func(on: Node2D) -> void:
				if turret.hp > 0 and turret.hp < maximum and not turret.ring_masked:
					on.draw_rect(Rect2(at - Vector2.ONE, Vector2(28, 5)), Color(0.12, 0.08, 0.05))
					var width := 26.0 * turret.hp / float(maximum)
					on.draw_rect(Rect2(at, Vector2(width, 3)), Color(0.82, 0.64, 0.34))
			SiegeView.health_bar(canvas, bar)
	MarchFortress.clip = previous


static func _paint_piece(
	canvas: Node2D,
	area: Rect2,
	previous: Rect2,
	cell: int,
	foot: Vector2,
	tint: Color,
	atlas: Texture2D,
	growth: Texture2D
) -> void:
	var clip := area.intersection(previous) if previous.has_area() else area
	if not clip.has_area():
		return
	MarchFortress.clip = clip
	MarchFortress.stamp(canvas, cell, foot, tint, atlas)
	if growth != null:
		MarchFortress.stamp(canvas, cell, foot, tint, growth)
