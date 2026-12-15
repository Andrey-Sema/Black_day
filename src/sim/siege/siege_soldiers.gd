class_name SiegeSoldiers
extends RefCounted
## Opt-in ground formations only. The regular field path retires even when this is active.
## This controller borrows its packet layout, never its field-only stepping method.

const HEADER := 8

static var enabled := false
static var clock := Callable()

var _batch: SoldierBatch
var _mirror: TargetMirror
var _install: Callable
var _step: Callable
var _stamp := SiegeSegment.PassageStamp.new()
var _passage := -1
var _revision := -1
var _shape := -1
var _works_id := -1
var _fortress_id := -1
var _east_buildings := false
var _disabled := false
var _packets := 0
var _accepted := 0
var _targets := 0
var _movement := 0
var _refused_target := 0
var _refused_movement := 0
var _handed_back := 0
var _resumes := 0
var _pack_us := 0
var _compute_us := 0
var _apply_us := 0
var _epochs := 0
var _rejected := 0


static func create(batch: SoldierBatch, mirror: TargetMirror) -> SiegeSoldiers:
	if batch == null or mirror == null:
		return null
	var kernel := mirror.siege_kernel()
	if kernel == null:
		return null
	var result := SiegeSoldiers.new()
	result._batch = batch
	result._mirror = mirror
	result._install = Callable(kernel, &"install_siege")
	result._step = Callable(kernel, &"siege_soldiers")
	return result


func takes(world: SimWorld, squad: SimSquad) -> bool:
	return (
		not _disabled
		and world.siege != null
		and world.front == null
		and world.water == null
		and world.grid.target_mirror == _mirror
		and not squad.def.flyer
		and not squad.def.burrower
		and SoldierBatch.takes(world, squad)
	)


## Count actual committed decisions, not packets submitted. A retained target is not a
## search. A blocked move is still a movement decision. Skipped squads never enter the ABI.
func counters() -> Dictionary:
	return {
		"packets": _packets,
		"accepted_rows": _accepted,
		"handed_back": _handed_back,
		"resumes": _resumes,
		"attempted_target": _targets + _refused_target,
		"accepted_target": _targets,
		"fallback_target_handoff": _refused_target,
		"attempted_movement": _movement + _refused_movement,
		"accepted_movement": _movement,
		"fallback_movement_handoff": _refused_movement,
		"pack_us": _pack_us,
		"compute_us": _compute_us,
		"apply_us": _apply_us,
		"epochs": _epochs,
		"rejected_packets": _rejected
	}


func _refresh(siege: SiegeBattle) -> bool:
	var wall := siege.fortress
	var ring := wall.ring
	var shape := ring.shape_id if ring != null else 0
	var works := siege.works
	if (
		_passage == _stamp.revision
		and _revision == works.revision
		and _shape == shape
		and _works_id == works.get_instance_id()
		and _fortress_id == wall.get_instance_id()
	):
		return true
	for piece in wall.segments:
		piece.siege_stamp = _stamp
	if ring != null:
		for piece in ring.pieces:
			piece.siege_stamp = _stamp
	_passage = _stamp.revision
	_revision = works.revision
	_shape = shape
	_works_id = works.get_instance_id()
	_fortress_id = wall.get_instance_id()
	_east_buildings = false
	for building in works.buildings:
		if building.point.x >= wall.x:
			_east_buildings = true
			break
	_epochs += 1
	return _install.call(SiegeLayout.capture(siege))


func _retire(world: SimWorld) -> void:
	_rejected += 1
	_disabled = true
	# The cache might have advanced on an invalid reply. Do not use it for any later
	# search. The authoritative world only contains previously accepted prefixes.
	world.grid.target_mirror = null


func update(
	world: SimWorld, squad: SimSquad, query: Array[SimUnit], marching: bool, settled: bool
) -> bool:
	var members := squad.members
	var count := members.size()
	var start := 0
	var stalled := 0
	while start < count:
		var begin := DataConvert.to_int(clock.call(), 0) if clock.is_valid() else 0
		if not _refresh(world.siege) or not _mirror.flush():
			_retire(world)
			return SoldierBatch._reference(world, squad, query, marching, start, settled)
		var packet := _batch.pack_siege(world, squad, marching, settled, start)
		var siege := world.siege
		var east := (
			_east_buildings or (siege.powder_hp > 0 and siege.powder_position.x >= siege.fortress.x)
		)
		var sent := DataConvert.to_int(clock.call(), 0) if clock.is_valid() else 0
		var reply: PackedFloat64Array = _step.call(
			packet, start, world.army_balance, east, WallAssault.MELEE_SLACK
		)
		var received := DataConvert.to_int(clock.call(), 0) if clock.is_valid() else 0
		_packets += 1
		var stop := int(reply[0]) if reply.size() >= HEADER else -1
		var rows := int(reply[2]) if reply.size() >= HEADER else -1
		if (
			stop < start
			or stop > count
			or rows < 0
			or rows > stop - start
			or reply.size() != HEADER + rows * SoldierBatch.OUT_STRIDE
		):
			_retire(world)
			return SoldierBatch._reference(world, squad, query, marching, start, settled)
		var last := start - 1
		for i in rows:
			var at := HEADER + i * SoldierBatch.OUT_STRIDE
			var index := int(reply[at])
			if (
				index <= last
				or index >= stop
				or not Vector2(reply[at + 10], reply[at + 11]).is_finite()
			):
				_retire(world)
				return SoldierBatch._reference(world, squad, query, marching, start, settled)
			last = index
		if reply[1] != 0.0:
			settled = false
		SoldierBatch.apply_rows(members, world.grid, reply, HEADER, rows)
		_accepted += int(reply[3])
		_targets += int(reply[4])
		_movement += int(reply[5])
		_refused_target += int(reply[6])
		_refused_movement += int(reply[7])
		if clock.is_valid():
			_pack_us += sent - begin
			_compute_us += received - sent
			_apply_us += DataConvert.to_int(clock.call(), 0) - received
		if stop == count:
			break
		# A blow or a special actor is handled exactly once. It may alter the wall, kill
		# a target, or invalidate other members. Never consume a pre-blow suffix.
		stalled = stalled + 1 if stop == start else 0
		for i in range(stop, count):
			members[i].soldier_dirty = true
		var member := members[stop]
		UnitAI.update(world, member, squad, query, marching)
		_handed_back += 1
		if settled and (member.pos != member.prev_pos or not UnitAI.at_rest(member)):
			settled = false
		start = stop + 1
		if start < count:
			if stalled >= 2:
				return SoldierBatch._reference(world, squad, query, marching, start, settled)
			_resumes += 1
	return settled
