class_name FieldRamparts
extends RefCounted
## Wall walks on the defenders' own field walls (FieldWorks) in a castle ring. Each standing
## wall is two modules in the fortress's section index space past [constant BASE], so a squad
## mounts it like the keep's curtain: WallPlaces plans the modules, WallGarrison posts the
## soldiers on the parapet, they shoot over it and cannot be reached by blades from the ground.

## Field modules are numbered from here: BASE + wall id * MODULES + module along the wall.
const BASE: int = 100000
const MODULES: int = 2

## Height of the wall walk (px), data/siege.json "field_wall_height".
var height: float
## Weak: the works own the fortress, and the fortress owns these ramparts.
var _works: WeakRef
var _revision: int = -1
var _modules: Dictionary[int, SiegeSegment] = {}
var _walls: Dictionary[int, FieldWall] = {}
## Unit normal of each wall away from the keep: the side its defenders look out over.
var _outward: Dictionary[int, Vector2] = {}
var _half_width: float


func _init(works: FieldWorks) -> void:
	_works = weakref(works)
	height = works.catalog.number("field_wall_height")
	_half_width = works.catalog.number("field_wall_thickness") * 0.5


static func is_field(index: int) -> bool:
	return index >= BASE


static func first_module(wall: FieldWall) -> int:
	return BASE + wall.id * MODULES


## The module of [param index], its health that of its wall. Null once the wall is gone.
func segment(index: int) -> SiegeSegment:
	_sync()
	var module: SiegeSegment = _modules.get(index)
	if module == null:
		return null
	var wall := _walls[index]
	module.max_hp = wall.max_hp
	module.hp = wall.hp
	module.level = wall.level
	return module


func wall_of(module: SiegeSegment) -> FieldWall:
	_sync()
	return _walls.get(module.index)


## The module of standing wall [param wall] nearest field point [param point].
func module_at(wall: FieldWall, point: Vector2) -> int:
	var along := point.x if wall.across else point.y
	var middle := wall.center.x if wall.across else wall.center.y
	return first_module(wall) + int(along >= middle)


func center(module: SiegeSegment) -> Vector2:
	return position_on(module, module.center())


func position_on(module: SiegeSegment, along: float, offset: float = 0.0) -> Vector2:
	var wall := _walls[module.index]
	var spine := Vector2(along, wall.center.y) if wall.across else Vector2(wall.center.x, along)
	return spine + outward(module) * offset


func outward(module: SiegeSegment) -> Vector2:
	return _outward[module.index]


func half_width() -> float:
	return _half_width


func same_wall(a: SiegeSegment, b: SiegeSegment) -> bool:
	return (a.index - BASE) / MODULES == (b.index - BASE) / MODULES


## The foot of the wall on [param team]'s side: defenders climb up from the keep's side.
func face(module: SiegeSegment, team: int, padding: float) -> Vector2:
	var direction := -1.0 if team == 0 else 1.0
	return center(module) + outward(module) * direction * (half_width() + padding)


func area(module: SiegeSegment) -> Rect2:
	var wall := _walls[module.index]
	var thickness := half_width() * 2.0
	var length := module.band.y - module.band.x
	var size := Vector2(length, thickness) if wall.across else Vector2(thickness, length)
	return Rect2(center(module) - size * 0.5, size)


func _sync() -> void:
	var works := _works.get_ref() as FieldWorks
	if works == null or _revision == works.revision:
		return
	_revision = works.revision
	_modules.clear()
	_walls.clear()
	_outward.clear()
	var keep := works.fortress.courtyard_bounds().get_center()
	for wall in works.walls:
		var area_rect := works.wall_rect(wall)
		var start := area_rect.position.x if wall.across else area_rect.position.y
		var length := area_rect.size.x if wall.across else area_rect.size.y
		var away := wall.center.y - keep.y if wall.across else wall.center.x - keep.x
		var normal := Vector2(0.0, signf(away)) if wall.across else Vector2(signf(away), 0.0)
		if normal == Vector2.ZERO:
			normal = Vector2.DOWN if wall.across else Vector2.RIGHT
		for k in MODULES:
			var index := first_module(wall) + k
			var from := start + length * float(k) / MODULES
			var band := Vector2(from, from + length / MODULES)
			_modules[index] = SiegeSegment.new(index, band, wall.max_hp, false)
			_walls[index] = wall
			_outward[index] = normal
