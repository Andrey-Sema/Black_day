class_name GroundPainter
extends Node2D
## The ground shader's canvas inside StonewatchGround's off-screen image (reduced detail):
## one rect over the camera's area, in the ground's own coordinates.

var area := Rect2():
	set(value):
		if not value.is_equal_approx(area):
			area = value
			queue_redraw()


func _draw() -> void:
	var probe_at := Time.get_ticks_usec()
	_probe_draw()
	DrawProbe.add(DrawProbe.Slot.GROUND, probe_at)


func _probe_draw() -> void:
	draw_rect(area, Color.WHITE)
