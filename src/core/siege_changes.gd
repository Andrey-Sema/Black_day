extends RefCounted
## The short way for SiegeProjection: only the soldiers and squads the C++ owner says changed
## since the state shown before. Whenever that does not fit (another reader took a state in
## between, a soldier came and fell between two frames, an older library) apply() returns false
## and the caller writes the whole army, as it always did.
## tests/sim/test_siege_changes.gd: both ways lead to the same world.

const Rows = preload("res://src/core/siege_squad_rows.gd")
const ACTOR := 23
const SQUAD := 26
## The rows of orders whose first number is the squad: name -> width.
const ORDERS := {"pending": 8, "intents": 7, "stances": 3, "frontages": 3, "modules": 2, "path": 2}

static var enabled: bool = true

var frames: int = 0  ## states taken the short way
var _serial: int = 0  ## the state the world holds, 0 none
var _told: Dictionary[int, bool] = {}  ## squads with orders in that state


func whole(p: Dictionary) -> void:
	_serial = DataConvert.to_int(p.get("serial", 0))
	_told = _with_orders(p)


func apply(w: SimWorld, p: Dictionary) -> bool:
	if not enabled or _serial <= 0 or DataConvert.to_int(p.get("base", -1)) != _serial:
		return false
	_serial = 0
	for id in p.actor_gone as PackedInt32Array:
		var fallen := w.get_unit(id)
		if fallen == null:
			return false
		fallen.hp = 0
		fallen.state = SimUnit.State.DEAD
	if not (p.actor_gone as PackedInt32Array).is_empty():
		w._remove_dead()
	var actors: PackedFloat64Array = p.actors
	var squads: PackedFloat64Array = p.squads
	if w.units.size() * ACTOR != actors.size() or w.squads.size() * SQUAD != squads.size():
		return false
	if not _facts(w, actors, p.actor_facts as PackedInt32Array):
		return false
	_moves(w, p.actor_moves as PackedInt32Array, p.actor_places as PackedVector2Array)
	_clocks(w, p.actor_steps as PackedInt32Array, p.actor_guards as PackedInt32Array)
	if not _squads(w, squads, p):
		return false
	_serial = p.serial
	frames += 1
	return true


static func _facts(w: SimWorld, r: PackedFloat64Array, rows: PackedInt32Array) -> bool:
	var units := w.units
	for index in rows:
		var u := units[index]
		var at := index * ACTOR
		if u.id != int(r[at]) or u.squad_id != int(r[at + 1]) or u.team != int(r[at + 3]):
			return false
		u.hp = int(r[at + 4])
		u.max_hp = int(r[at + 5])
		u.z = r[at + 8]
		u.rampart_slot = Vector2.INF
		if u.z > 0 and not u.def.flyer:
			u.rampart_slot = Vector2(r[at + 6], r[at + 7])
		u.state = int(r[at + 11]) as SimUnit.State
		u.target_id = int(r[at + 12])
		u.cursed_until = int(r[at + 14])
		u.withdrawing = r[at + 15] != 0
		u.slow_until = int(r[at + 16])
		u.slow_factor = r[at + 17]
	return true


static func _moves(w: SimWorld, rows: PackedInt32Array, places: PackedVector2Array) -> void:
	var units := w.units
	var grid := w.grid
	var cell := Vector2(grid.cell_size, grid.cell_size)
	var at := 0
	for index in rows:
		var u := units[index]
		var pos := places[at]
		u.pos = pos
		u.prev_pos = places[at + 1]
		u.velocity = places[at + 2]
		at += 3
		if u.z > 0 and not u.def.flyer:
			u.rampart_slot = pos
		if Vector2i((pos / cell).floor()) != u.grid_cell:
			grid.move(u)


static func _clocks(w: SimWorld, steps: PackedInt32Array, guards: PackedInt32Array) -> void:
	var units := w.units
	for at in range(0, steps.size(), 3):
		var u := units[steps[at]]
		u.run_ticks = steps[at + 1]
		u.still_ticks = steps[at + 2]
	for at in range(0, guards.size(), 3):
		var u := units[guards[at]]
		u.cooldown_ticks = guards[at + 1]
		u.engaged_ticks = guards[at + 2]


func _squads(w: SimWorld, r: PackedFloat64Array, p: Dictionary) -> bool:
	for index in p.squad_changes as PackedInt32Array:
		var s := w.squads[index]
		var at := index * SQUAD
		if s.id != int(r[at]):
			return false
		Rows.place_squad(s, r, at)
		s.refresh_formation()
	if p.orders_same:
		return true
	var told := _with_orders(p)
	_told.merge(told)
	for id in _told:
		var s := w.get_squad(id)
		if s != null:
			Rows.forget_orders(w, s)
			s.refresh_formation()
	_told = told
	return Rows.tell(w, p)


static func _with_orders(p: Dictionary) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for key: String in ORDERS:
		var rows: PackedFloat64Array = p.get(key, PackedFloat64Array())
		for at in range(0, rows.size(), ORDERS[key] as int):
			out[int(rows[at])] = true
	return out
