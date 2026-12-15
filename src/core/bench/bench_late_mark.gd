extends Node
## Measurement only (docs/performance/FRAME_TRACE.md): runs after every other _process of the
## frame and stamps the time, so a frame trace can tell the other nodes' _process from the
## deferred work (_draw, layout) that follows before frame_pre_draw.


func _ready() -> void:
	process_priority = 1_000_000


func _process(_delta: float) -> void:
	DrawProbe.process_end = Time.get_ticks_usec()
