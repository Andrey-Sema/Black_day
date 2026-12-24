class_name StructureDamageWatch
extends RefCounted
## Observes published HP, not impact locations guessed from projectile events. The visual
## payload is copied before starting the next SimRunner job and is safe on held frames.

## First three materials are paired atlases; the last two are honest single-material fallbacks.
enum Surface { STONE_TIMBER, TIMBER_GLASS, STONE_GLASS, STONE, TIMBER }

const PULSE_TICKS: int = 5


class Entry:
	var hp: int
	var seen: int
	var burst: int = -PULSE_TICKS


class Hit:
	var key: int
	var seed: int
	var foot: Vector2
	var away: Vector2
	var height: float
	var surface: Surface
	var force: float
	var collapsed: bool


var hits: Array[Hit] = []
var _world: SimWorld
var _tick: int = -1
var _snapshot: Dictionary[RefCounted, Entry] = {}
var _removed: Array[RefCounted] = []
var _previous: int = -1
var _seen: int = 0


func reset() -> void:
	_world = null
	_tick = -1
	_snapshot.clear()
	_removed.clear()
	hits.clear()


## At most one comparison per published tick. Attach/rewind establishes a baseline.
func collect(world: SimWorld) -> bool:
	var changed := world != _world or world.tick < _tick
	if changed:
		reset()
		_world = world
	hits.clear()
	if world.tick == _tick:
		return changed
	_previous = _tick
	_tick = world.tick
	var siege := world.siege
	if siege == null:
		return changed
	_seen = 0
	_scan(siege, world)
	if _seen < _snapshot.size():
		_remove_missing(siege)
	return changed


func _scan(siege: SiegeBattle, world: SimWorld) -> void:
	var wall := siege.fortress
	for section in wall.segments:
		_section(wall, section)
	if wall.ring != null:
		for section in wall.ring.pieces:
			_section(wall, section)
	for piece in siege.works.walls:
		_field_wall(piece)
	for site in siege.towers:
		_tower(siege, siege.towers[site], false)
	for tower in siege.works.towers:
		_tower(siege, tower, true)
	if siege.ring_turrets != null:
		for tower in siege.ring_turrets.towers:
			_tower(siege, tower, true)
	for building in siege.works.buildings:
		_building(building)
	if siege.keep != null:
		_keep(siege)
	var powder_loss := _loss(siege, siege.powder_hp)
	if powder_loss > 0:
		var capacity := roundi(siege.catalog.number("powder_hp"))
		_add(
			siege,
			force_of(powder_loss, capacity),
			siege.powder_hp == 0,
			BattleSpace.project(siege.powder_position),
			Vector2.DOWN,
			43.0,
			Surface.TIMBER
		)
	if world.assault_player != null and world.assault_player.field_camp != null:
		for kind in world.assault_player.field_camp.entries:
			_camp(world.assault_player.field_camp.entries[kind])


func _keep(siege: SiegeBattle) -> void:
	var keep_loss := _loss(siege.keep, siege.keep.hp)
	if keep_loss > 0:
		var foot := CitadelBuildings.court_point(siege) + CitadelBuildings.KEEP_FOOT
		_add(
			siege.keep,
			force_of(keep_loss, siege.keep.max_hp),
			siege.keep.hp == 0,
			foot,
			Vector2.DOWN,
			96.0,
			Surface.STONE
		)


func _section(wall: SiegeFortress, section: SiegeSegment) -> void:
	var loss := _loss(section, section.hp)
	if loss <= 0:
		return
	var outward := wall.outward(section)
	var foot := BattleSpace.project(wall.face(section, 1, 1.0))
	var projected := (BattleSpace.PROJECTION * outward).normalized()
	_add(
		section,
		force_of(loss, section.max_hp),
		section.hp == 0,
		foot,
		projected,
		wall.height * BattleSpace.HEIGHT * 0.76,
		Surface.STONE_TIMBER if section.gate else Surface.STONE
	)


func _tower(siege: SiegeBattle, tower: SiegeTower, field: bool) -> void:
	var loss := _loss(tower, tower.hp)
	if loss <= 0 or tower.ring_masked:
		return
	var foot := (
		FieldWorksArt.tower_foot(siege, tower)
		if field
		else MarchFortress.tower_foot(siege, tower.site)
	)
	var outward := Vector2.DOWN
	if not field:
		outward = (
			(BattleSpace.PROJECTION * siege.fortress.outward(siege.fortress.segment(tower.section)))
			. normalized()
		)
	_add(
		tower,
		force_of(loss, tower.max_hp(siege.catalog)),
		tower.hp == 0,
		foot,
		outward,
		76.0 if tower.ring_turret else 62.0,
		Surface.STONE if tower.ring_turret else Surface.STONE_TIMBER
	)


func _field_wall(piece: FieldWall) -> void:
	var loss := _loss(piece, piece.hp)
	if loss > 0:
		var outward := Vector2.DOWN if piece.across else Vector2.RIGHT
		var foot := BattleSpace.project(piece.center) + outward * 19.0
		_add(piece, force_of(loss, piece.max_hp), piece.hp == 0, foot, outward, 27.0, Surface.STONE)


func _building(building: SiegeBuilding) -> void:
	var loss := _loss(building, building.hp)
	if loss <= 0:
		return
	var church := building.kind in ["cathedral", "chapel"]
	var material := building_surface(building.kind)
	var height := 98.0 if building.kind == "cathedral" else (64.0 if church else 40.0)
	_add(
		building,
		force_of(loss, building.max_hp),
		building.hp == 0,
		BattleSpace.project(building.point),
		Vector2.DOWN,
		height,
		material
	)


## Match the visible construction, not faction or the name of the scenario. Only the
## building art with recognizable glazed windows emits glass. Wooden stalls and tents
## do not, nor do blank masonry walls or castle towers.
static func building_surface(kind: String) -> Surface:
	match kind:
		"cathedral", "chapel":
			return Surface.STONE_GLASS
		"house", "tenement", "guild", "infirmary", "school", "war_school":
			return Surface.TIMBER_GLASS
		"smithy", "warehouse", "barracks", "armory":
			return Surface.STONE_TIMBER
		"quarry", "castle":
			return Surface.STONE
		_:
			return Surface.TIMBER


func _camp(machine: SiegeMachine) -> void:
	var loss := _loss(machine, machine.hp)
	if loss > 0:
		_add(
			machine,
			force_of(loss, machine.max_hp),
			machine.hp == 0,
			BattleSpace.project(machine.pos) + Vector2(0.0, 2.0),
			Vector2.DOWN,
			42.0,
			Surface.TIMBER
		)


## Native removes some field works after assigning zero. Keep a one-publish reference to
## distinguish that destruction from selling/removing a still-standing object.
func _remove_missing(siege: SiegeBattle) -> void:
	_removed.clear()
	for object in _snapshot:
		var entry: Entry = _snapshot[object]
		if entry.seen == _tick:
			continue
		if (
			entry.hp > 0
			and (object is FieldWall or object is SiegeBuilding or object is SiegeTower)
		):
			if object is FieldWall and (object as FieldWall).hp == 0:
				_field_wall(object as FieldWall)
			if object is SiegeBuilding and (object as SiegeBuilding).hp == 0:
				_building(object as SiegeBuilding)
			if object is SiegeTower and (object as SiegeTower).on_field():
				var tower := object as SiegeTower
				if tower.hp == 0:
					_tower(siege, tower, true)
		_removed.append(object)
	for object in _removed:
		_snapshot.erase(object)
	_removed.clear()


func _loss(object: RefCounted, hp: int) -> int:
	var entry: Entry = _snapshot.get(object)
	if entry == null:
		_seen += 1
		entry = Entry.new()
		entry.hp = hp
		entry.seen = _tick
		_snapshot[object] = entry
		return 0
	if entry.seen != _tick:
		_seen += 1
	var loss := entry.hp - hp
	entry.hp = hp
	entry.seen = _tick
	if loss <= 0 or _previous < 0 or (hp > 0 and _tick - entry.burst < PULSE_TICKS):
		return 0
	entry.burst = _tick
	return loss


func _add(
	object: RefCounted,
	force: float,
	collapsed: bool,
	foot: Vector2,
	away: Vector2,
	height: float,
	surface: Surface
) -> void:
	var hit := Hit.new()
	hit.key = object.get_instance_id()
	hit.seed = hash(Vector3i(roundi(foot.x), roundi(foot.y), _tick + _world.rng_seed))
	hit.foot = foot
	hit.away = away
	hit.height = height
	hit.surface = surface
	hit.force = force
	hit.collapsed = collapsed
	hits.append(hit)


static func force_of(loss: int, capacity: int) -> float:
	return clampf(float(loss) / maxf(1.0, float(capacity)) * 2.4, 0.0, 1.0)
