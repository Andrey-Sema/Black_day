class_name MusicButton
extends Button
## A small button with a drawn sign of the player (play, next, move up...): the interface's
## font has no such letters.

enum Sign { PLAY, PAUSE, NEXT, PREVIOUS, UP, DOWN, REMOVE, ADD }

var sign_shown: Sign = Sign.PLAY:
	set(value):
		sign_shown = value
		queue_redraw()


func _init(what: Sign = Sign.PLAY, hint: String = "", side: float = 34.0) -> void:
	sign_shown = what
	tooltip_text = hint
	custom_minimum_size = Vector2(side, side)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _draw() -> void:
	var ink := UiTheme.GOLD
	if disabled:
		ink = Color(UiTheme.MUTED, 0.35)
	elif is_hovered():
		ink = Color.WHITE
	var at := size * 0.5
	var r := minf(size.x, size.y) * 0.22
	match sign_shown:
		Sign.PLAY:
			_arrow(at + Vector2(r * 0.15, 0.0), Vector2(r, 0.0), ink)
		Sign.PAUSE:
			for side: float in [-0.55, 0.55]:
				var bar := Rect2(at + Vector2(side * r - r * 0.28, -r), Vector2(r * 0.56, r * 2.0))
				draw_rect(bar, ink)
		Sign.NEXT, Sign.PREVIOUS:
			var way := 1.0 if sign_shown == Sign.NEXT else -1.0
			_arrow(at - Vector2(way * r * 0.25, 0.0), Vector2(way * r * 0.9, 0.0), ink)
			var bar := at + Vector2(way * r * 0.85, 0.0)
			draw_line(bar - Vector2(0, r), bar + Vector2(0, r), ink, maxf(2.0, r * 0.3))
		Sign.UP, Sign.DOWN:
			var tip := Vector2(0.0, -r * 0.5 if sign_shown == Sign.UP else r * 0.5)
			var wing := Vector2(r * 0.8, 0.0)
			draw_polyline(
				PackedVector2Array([at - tip - wing, at + tip, at - tip + wing]), ink, 2.0, true
			)
		Sign.REMOVE:
			var arm := Vector2(r, r) * 0.7
			draw_line(at - arm, at + arm, ink, 2.0, true)
			draw_line(at + Vector2(-arm.x, arm.y), at + Vector2(arm.x, -arm.y), ink, 2.0, true)
		Sign.ADD:
			draw_line(at - Vector2(r, 0), at + Vector2(r, 0), ink, 2.0)
			draw_line(at - Vector2(0, r), at + Vector2(0, r), ink, 2.0)


func _arrow(at: Vector2, tip: Vector2, ink: Color) -> void:
	var side := tip.orthogonal()
	draw_colored_polygon(
		PackedVector2Array([at + tip, at - tip * 0.8 + side, at - tip * 0.8 - side]), ink
	)
