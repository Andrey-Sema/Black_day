extends RefCounted
## An opt-in first-day defender. The native owner is already running when this reads the
## projection. It sends only ordinary UI commands and records only commands the owner accepts.

const PULSE_TICKS: int = SimWorld.TICK_RATE
const RESERVE_LIMIT: int = 2

var accepted: int = 0
var _replay: Replay
var _closed: Dictionary[int, bool] = {}
var _shooters: Dictionary[int, bool] = {}
var _posts: Dictionary[int, bool] = {}
var _reserve: Dictionary[int, int] = {}


func _init(replay: Replay) -> void:
	_replay = replay


func act(runner: SimRunner) -> bool:
	var world := runner.world
	if runner.live == null or world.siege == null or world.assault_player != null:
		return false
	return _close_gate(runner) or _post_shooter(runner) or _cover_passage(runner)


func _submit(runner: SimRunner, command: SimCommand) -> bool:
	if not command.validate(runner.world).is_empty() or not runner.queue_command(command):
		return false
	_replay.record(command)
	accepted += 1
	return true


func _close_gate(runner: SimRunner) -> bool:
	var world := runner.world
	for gate in world.siege.fortress.gates:
		if gate.hp <= 0 or gate.captured or not gate.leaves_open or _closed.has(gate.index):
			continue
		_closed[gate.index] = true
		var order := SiegeCommand.create(world.tick + 1, SiegeCommand.Action.CLOSE_GATE, gate.index)
		if _submit(runner, order):
			return true
	return false


func _post_shooter(runner: SimRunner) -> bool:
	var world := runner.world
	var wall := world.siege.fortress
	var keep := world.siege.keep.point
	var gate := _passage(wall, keep)
	for squad in world.allied_squads(0):
		if not _available(squad) or not squad.def.is_ranged() or _shooters.has(squad.id):
			continue
		var post := _post_at(wall, gate, keep)
		if post == null:
			return false
		_shooters[squad.id] = true
		var order := SiegeCommand.create(
			world.tick + 1, SiegeCommand.Action.MOUNT, post.index, PackedInt32Array([squad.id])
		)
		if _submit(runner, order):
			_posts[post.index] = true
			return true
	return false


func _post_at(wall: SiegeFortress, gate: SiegeSegment, keep: Vector2) -> SiegeSegment:
	var best: SiegeSegment
	var distance := INF
	for section in _sections(wall):
		if (
			section.gate
			or section.captured
			or section.hp <= 0
			or _posts.has(section.index)
			or not wall.same_run(section, gate)
		):
			continue
		var gap := wall.center(section).distance_squared_to(keep)
		if gap < distance:
			best = section
			distance = gap
	return best


func _cover_passage(runner: SimRunner) -> bool:
	var world := runner.world
	var wall := world.siege.fortress
	var passage := _passage(wall, world.siege.keep.point)
	var court := wall.courtyard_bounds()
	var used := 0
	for squad in world.allied_squads(0):
		if not _available(squad) or squad.def.is_ranged() or squad.def.has_tag(&"hero"):
			continue
		used += 1
		if used > RESERVE_LIMIT:
			break
		if _reserve.get(squad.id, -1) == passage.index:
			continue
		_reserve[squad.id] = passage.index
		var point := wall.face(passage, 0, 4.0 * squad.def.radius)
		var flank := (passage.band.y - passage.band.x) * (0.5 if used == 1 else -0.5)
		point += wall.outward(passage).orthogonal() * flank
		point.x = clampf(point.x, court.position.x + 1.0, court.end.x - 1.0)
		point.y = clampf(point.y, court.position.y + 1.0, court.end.y - 1.0)
		point = point.round()
		if squad.anchor.distance_squared_to(point) <= 1.0:
			continue
		var order := MoveCommand.create(world.tick + 1, PackedInt32Array([squad.id]), point)
		if _submit(runner, order):
			return true
	return false


## Defend an open approach first; otherwise use the gate closest to the keep.
func _passage(wall: SiegeFortress, keep: Vector2) -> SiegeSegment:
	var best := wall.segments[wall.gate_index]
	var distance := INF
	var is_open := false
	for section in _sections(wall):
		var open := section.passable() or section.captured
		if (not open and not section.gate) or (is_open and not open):
			continue
		var gap := wall.center(section).distance_squared_to(keep)
		if (open and not is_open) or gap < distance:
			best = section
			distance = gap
			is_open = open
	return best


func _sections(wall: SiegeFortress) -> Array[SiegeSegment]:
	var sections: Array[SiegeSegment] = wall.segments.duplicate()
	if wall.west_field and wall.ring != null:
		sections.append_array(wall.ring.pieces)
	return sections


func _available(squad: SimSquad) -> bool:
	return (
		squad.is_alive()
		and squad.wall_section < 0
		and not squad.routed
		and not squad.autonomous_guard
		and not squad.def.civilian
	)
