extends RefCounted
## The castle's upgrades on the C++ owner (NativeSiegeSession::keep_defense): rank 1 with
## KeepDefense, its battlement shots and its autonomous gate guard; rank 2 adds the gate's
## swordsmen and CastleSiegeEvents (siege_session_castle.gd). The old archer squads of a plain
## rank 1 are not admitted yet.

const Castle = preload("res://src/sim/siege/siege_session_castle.gd")
const Sides = preload("res://src/sim/siege/siege_session_sides.gd")


## Whether the keep's level is one the owner runs: none, or rank 1 or 2 with KeepDefense on
## a fortress whose corner turrets lend the battlements their archer row.
static func fits(w: SimWorld) -> bool:
	var s := w.siege
	if s.keep.level == 0:
		return s.keep.defense == null
	return (
		s.keep.level in [1, 2]
		and s.keep.defense != null
		and (s.keep.level == 2 or s.castle_events == null)
		and Castle.fits(w)
		and s.ring_turrets != null
		and _guard(w) != null
	)


## Sends the reserve's rule, the battlements and the guard to the owner before its first tick.
static func configure(
	kernel: Object, generation: int, w: SimWorld, types: Array[StringName]
) -> bool:
	if not _relieve(kernel, generation, w, types):
		return false
	var defense := w.siege.keep.defense
	if defense == null:
		return true
	var catalog := w.db.siege
	var guard := _guard(w)
	if guard == null or not kernel.has_method(&"keep_defense"):
		return false
	var data := PackedFloat64Array(
		[
			roundi(catalog.number("keep_arrows_per_tower")),
			KeepDefense.TOWER_X,
			KeepDefense.TOWER_Z,
			guard.id,
			catalog.number("keep_guard_range"),
			defense.guard_post.x,
			defense.guard_post.y,
			SquadAI.RETARGET_PERIOD
		]
	)
	return DataConvert.to_bool(kernel.call(&"keep_defense", generation, data))


## The idle reserve that goes to the keep's aid (KeepRelief): how far it comes from, the reach
## round the keep it clears, how often it looks, how much of it goes to a breached wall (on the
## days with side columns, which the GDScript simulator does not play), then the kinds of
## [param types] that answer.
static func _relieve(
	kernel: Object, generation: int, w: SimWorld, types: Array[StringName]
) -> bool:
	if w.siege.keep.relief == null:
		return true
	var catalog := w.db.siege
	var data := PackedFloat64Array(
		[
			catalog.number("keep_relief_range"),
			catalog.number("keep_guard_range"),
			SquadAI.RETARGET_PERIOD,
			catalog.number("breach_relief_percent") if Sides.due(w) else 0.0
		]
	)
	for index in types.size():
		if w.db.has_unit(types[index]) and KeepRelief.answers(w.db.get_unit(types[index])):
			data.append(index)
	return DataConvert.to_bool(kernel.call(&"keep_relief", generation, data))


static func _guard(w: SimWorld) -> SimSquad:
	var found: SimSquad
	for squad in w.squads:
		if squad.autonomous_guard:
			if found != null:
				return null
			found = squad
	return found
