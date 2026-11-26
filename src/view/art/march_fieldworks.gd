class_name MarchFieldworks
extends RefCounted

const DITCH := preload("res://assets/art/fortress/march/ditch.png")
const STAKES := preload("res://assets/art/fortress/march/stakes.png")
const PITCH := preload("res://assets/art/fortress/march/pitch.png")


static func hazard(canvas: Node2D, trap: SiegeTrap, tick: int, frozen: bool) -> void:
	var pos := BattleSpace.project(trap.position)
	var r := trap.profile.reach
	var shape := Rect2(pos - Vector2(r, r * 0.65), Vector2(r * 2.0, r * 1.24))
	match trap.profile.mode:
		&"moat":
			var tint := Color("c7dce6") if frozen else Color.WHITE
			canvas.draw_texture_rect(DITCH, shape, false, tint)
			if not frozen:
				for i in 3:
					var t := fposmod(tick * 0.023 + i * 0.38, 1.0)
					var crest := pos + Vector2((i - 1) * r * 0.32 + 8 * t, (i - 1) * 4 + 6)
					canvas.draw_line(
						crest,
						crest + Vector2(10 * sin(PI * t), 1.5),
						Color(0.81, 0.90, 0.77, sin(PI * t) * 0.6),
						1.0,
						true
					)
		&"stakes":
			canvas.draw_texture_rect(STAKES, shape, false)
		&"tar":
			canvas.draw_texture_rect(
				PITCH, shape, false, Color("847f75") if trap.spent else Color.WHITE
			)
		&"caltrops":
			for i in 13:
				var pin := (
					pos
					+ (
						Vector2.from_angle(i * 2.4)
						* sqrt(float(i) / 13.0)
						* Vector2(r, r * BattleSpace.DEPTH)
					)
				)
				canvas.draw_line(pin - Vector2(3, 0), pin + Vector2(2, -5), Color("4b4940"), 2)
				canvas.draw_line(pin - Vector2(3, 4), pin + Vector2(2, -5), Color("cab99b"), 1.3)
		&"ward":
			canvas.draw_set_transform(pos, 0.0, Vector2(1, BattleSpace.DEPTH))
			canvas.draw_arc(Vector2.ZERO, r, 0, TAU, 56, Color(0.48, 0.70, 0.79, 0.55), 2.0)
			for i in 8:
				var rune := Vector2.from_angle(i * TAU / 8) * r
				canvas.draw_line(rune, rune * .91, Color("b2d9d5"), 2.8)
			canvas.draw_set_transform(Vector2.ZERO)
		&"mine":
			# Retain the inconspicuous mound while the charge is buried.
			canvas.draw_set_transform(pos, 0.0, Vector2(1, BattleSpace.DEPTH))
			canvas.draw_circle(Vector2.ZERO, r * (0.49 if trap.spent else 0.24), Color("60513c"))
			canvas.draw_set_transform(Vector2.ZERO)
