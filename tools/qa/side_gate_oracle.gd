extends RefCounted
## Observe mirrored body positions, not native order/route intent. A path counts only
## when each original body crosses the actual gate plane inside the radius-shrunk
## aperture and ends clear of the local masonry. The local face at x may be different
## on neighboring swollen modules; the nominal gate y is not a ground-side oracle.

const EPSILON := 0.25

var crossed: Dictionary[int, bool] = {}
var rejected: Array[Dictionary] = []
var missing: Array[Dictionary] = []
var live_count := 0
var arrived := 0
var _wall: SiegeFortress
var _gate: SiegeSegment
var _out: float
var _toward: float
var _before: Dictionary[int, Vector2] = {}


func _init(wall: SiegeFortress, gate: SiegeSegment, outward: bool) -> void:
	_wall = wall
	_gate = gate
	_out = wall.outward(gate).y
	_toward = _out if outward else -_out


func observe(w: SimWorld, ids: PackedInt32Array) -> void:
	live_count = 0
	arrived = 0
	missing.clear()
	for id: int in ids:
		var squad := w.get_squad(id)
		if squad == null:
			continue
		for body: SimUnit in squad.members:
			if body.hp <= 0:
				continue
			live_count += 1
			_crossing(body, w.tick)
			_before[body.id] = body.pos
			var bounds := face_span(_wall, _gate, body.pos.x, body.def.radius)
			var along := body.pos.y * _out
			var clear := (
				along - body.def.radius >= bounds.y - EPSILON
				if _toward == _out
				else along + body.def.radius <= bounds.x + EPSILON
			)
			if clear and crossed.has(body.id):
				arrived += 1
			else:
				(
					missing
					. append(
						{
							"squad": id,
							"body": body.id,
							"pos": [body.pos.x, body.pos.y],
							"frontier": [bounds.x, bounds.y],
							"radius": body.def.radius,
							"crossed": crossed.has(body.id),
							"clear_destination_face": clear,
							"target": body.target_id,
							"order": squad.order,
						}
					)
				)


func _crossing(body: SimUnit, tick: int) -> void:
	if not _before.has(body.id):
		return
	var previous: Vector2 = _before[body.id]
	var line := _wall.center(_gate).y
	var a := (previous.y - line) * _toward
	var b := (body.pos.y - line) * _toward
	if a > 0.0 or b <= 0.0:
		return
	var x := lerpf(previous.x, body.pos.x, a / (a - b))
	if x < _gate.band.x or x > _gate.band.y:
		return  # Infinite line outside this selected module is not this gate.
	var radius := body.def.radius
	if _wall.passage_contains(_gate, x, maxf(0.0, radius - EPSILON)):
		crossed[body.id] = true
	else:
		(
			rejected
			. append(
				{
					"tick": tick,
					"body": body.id,
					"gate": _gate.index,
					"x": x,
					"radius": radius,
					"passable": _gate.passable(),
				}
			)
		)


## Coordinates along the outward normal. x is the most inward part of the
## masonry touched by the body span, y the most outward. A 64px side module
## can meet a narrower or deeper neighbor within a single body's radius.
static func face_span(wall: SiegeFortress, gate: SiegeSegment, x: float, radius: float) -> Vector2:
	var normal := wall.outward(gate).y
	var faces := Vector2(INF, -INF)
	for sample: float in [x - radius, x, x + radius]:
		var section := wall.ring.side_section_at(sample, normal < 0.0)
		var rect := wall.ring.rect(section)
		var lo := rect.position.y * normal
		var hi := rect.end.y * normal
		faces.x = minf(faces.x, minf(lo, hi))
		faces.y = maxf(faces.y, maxf(lo, hi))
	return faces
