extends RefCounted
## The display is intentionally incomplete: it cannot produce an honest
## gameplay checksum. Serialize at a save or final verdict only, with a
## domain-separated digest and a canonical (session-independent) generation.
const Checked = preload("res://src/core/siege_checked_state.gd")
# The saved assault fields have not changed with the new command transport.
# Keep v18 saves verifiable even when the executable reports ABI v19.
const DOMAIN := "siege-v18:"
const ASSAULT_SCHEMA := 18
const DEFENSE_DOMAIN := "defense-v22:"


static func _digest(data: PackedInt64Array, defense := false) -> String:
	if data.size() < 5:
		return ""
	data[0] = 22 if defense else ASSAULT_SCHEMA
	var context := HashingContext.new()
	if (
		context.start(HashingContext.HASH_SHA256) != OK
		or context.update(data.to_byte_array()) != OK
	):
		return ""
	return (DEFENSE_DOMAIN if defense else DOMAIN) + context.finish().hex_encode()


static func claim(w: SimWorld) -> String:
	if w.cpp_generation == 0:
		return str(w.checksum())
	if w.cpp_failed or w.cpp_owner == null or w.cpp_ticks != w.tick:
		return ""
	var state := w.cpp_owner.snapshot()
	if (
		state.size() < 5
		or state[1] != w.cpp_generation
		or state[2] != w.tick
		or state[4] != w.get_winner()
	):
		return ""
	state[1] = 1
	return _digest(state, w.assault_player == null)


static func matches(w: SimWorld, expected: String) -> bool:
	if w.cpp_generation != 0 or expected.is_empty():
		return false
	if expected.begins_with(DEFENSE_DOMAIN):
		if w.assault_player != null or w.siege == null or w.commander == null or w.supplies == null:
			return false
		return expected == _digest(Checked.new().capture(w, 1), true)
	if not expected.begins_with(DOMAIN):
		return str(w.checksum()) == expected
	if w.assault_player == null or w.siege == null or w.assault_player.director == null:
		return false
	return expected == _digest(Checked.new().capture(w, 1))
