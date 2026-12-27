extends RefCounted
const Hard = preload("res://src/sim/siege/siege_session_hard.gd")
## The escort opening on the C++ owner (NativeSiegeSession::escort_opening): the Salt Road's
## convoy walks from the road to the gate on an ordinary recruit day. The owner moves it and
## reports whether it arrived; the campaign pays the reward (StoryOpening.finish).


## A fresh escort: the convoy waits on the road, nobody has held or blocked its circle yet.
static func fits(w: SimWorld) -> bool:
	var o := w.opening
	var d := w.commander
	if o == null or o.kind != "escort" or d == null or w.siege == null:
		return false
	var wall := w.siege.fortress
	var gate := wall.segments[wall.gate_index]
	return (
		not o.complete
		and not o.blocked
		and not o.escorted
		and o.held == 0
		and o.reserve_count == 0
		and o.radius > 0.0
		and o.speed > 0.0
		and o.point == wall.face(gate, 1, o.distance)
		and o.goal == wall.face(gate, 0, 85.0)
		and not d.raid
		and (
			Hard.fits(w)
			or (d.difficulty == 0 and (d.oaths & ~AssaultDirector.Oath.NIGHT_RAIDS) == 0)
		)
	)


## The packet of StoryOpening.update: the threshold is the line a closed gate stops the
## convoy at, the speed is in pixels a tick.
static func packet(w: SimWorld) -> PackedFloat64Array:
	var o := w.opening
	var wall := w.siege.fortress
	var gate := wall.segments[wall.gate_index]
	return PackedFloat64Array(
		[
			o.point.x,
			o.point.y,
			o.goal.x,
			o.goal.y,
			o.radius,
			o.speed / SimWorld.TICK_RATE,
			wall.center(gate).x + wall.half_width + 12.0,
			gate.index
		]
	)


## No escort: nothing to send. An escort the owner cannot take refuses the battle.
static func configure(kernel: Object, generation: int, w: SimWorld) -> bool:
	if w.opening == null or w.opening.kind != "escort":
		return true
	if not fits(w) or not kernel.has_method(&"escort_opening"):
		return false
	return DataConvert.to_bool(kernel.call(&"escort_opening", generation, packet(w)))
