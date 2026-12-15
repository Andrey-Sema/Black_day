class_name DrawProbe
extends RefCounted
## Measurement only (docs/performance/FRAME_TRACE.md): the time the view layers spend in their
## own _draw and _process callbacks, which run after BattleSandbox._process and before
## frame_pre_draw, where FrameHistory sees one unattributed span. Off unless a bench scenario
## asks for a frame trace; FrameHistory copies and clears the slots once per frame.

enum Slot {
	SANDBOX_DRAW,
	MINIMAP,
	FEEDBACK,
	FIELD_LIFE,
	HOVER,
	TALK,
	COUNTRY_LIFE,
	ATMOSPHERE,
	SIEGE_STAGE,
	VOICE,
	GROUND,
	DRESSING,
	CAMP,
	TUTORIAL,
	GLYPH,
	ROUTE_BOARD,
	TOWNSFOLK,
	VILLAGE,
	JOURNAL,
	OTHER_UI,
	LANDSCAPE,
}

static var enabled: bool = false
static var usec := PackedInt64Array()
## Ticks usec when the last _process callback of the frame ran (BenchLateMark), or 0.
static var process_end: int = 0


static func names() -> PackedStringArray:
	var out := PackedStringArray()
	for key: String in Slot.keys():
		out.append(key.to_lower())
	return out


static func add(slot: int, started: int) -> void:
	if not enabled:
		return
	if usec.size() != Slot.size():
		usec.resize(Slot.size())
	usec[slot] += Time.get_ticks_usec() - started


## Named sub-parts (usec and calls) summed over the whole traced window.
static var parts: Dictionary[StringName, int] = {}
static var part_calls: Dictionary[StringName, int] = {}


## Adds the time since [param started] to [param key]; returns now, the next part's start.
static func part(key: StringName, started: int) -> int:
	var now := Time.get_ticks_usec()
	if enabled:
		parts[key] = parts.get(key, 0) + now - started
		part_calls[key] = part_calls.get(key, 0) + 1
	return now


static func take() -> PackedInt64Array:
	var out := usec.duplicate()
	if out.size() != Slot.size():
		out.resize(Slot.size())
	usec.fill(0)
	return out
