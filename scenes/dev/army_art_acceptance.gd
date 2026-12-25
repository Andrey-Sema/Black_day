class_name ArmyArtAcceptance
extends Node2D
## Draws the ground roster with the same instanced renderer used in battles.

const COLUMNS: int = 6
const PAGE_SIZE: int = 30
const ZOOM: float = 1.65
const BOX := Vector2(286, 157)
const PITCH := Vector2(304, 185)

var _layer := SoldierArt.new()
var _db: GameDB
var _world: SimWorld
var _page: int = 0
var _kinds: Array[StringName] = []
var _living: Array[SimUnit] = []
var _pose: SliceRig.Pose = SliceRig.Pose.IDLE
var _shown_pose: SliceRig.Pose = SliceRig.Pose.IDLE
var _shown_gallop: bool = false
var _elapsed: float = 0.0
var _color_safe: bool = false
var _frozen: bool = false
var _caption := Label.new()


func _ready() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_layer.scale = Vector2.ONE * ZOOM
	add_child(_layer)
	_caption.position = Vector2(44, 28)
	_caption.add_theme_font_size_override("font_size", 26)
	add_child(_caption)
	set_page(0)


func page_count() -> int:
	return ceili(float(ArmySpriteCatalog.KINDS.size()) / PAGE_SIZE)


func page_kinds() -> Array[StringName]:
	return _kinds


func set_page(index: int) -> void:
	_page = clampi(index, 0, page_count() - 1)
	var start := _page * PAGE_SIZE
	_kinds.assign(ArmySpriteCatalog.KINDS.keys().slice(start, start + PAGE_SIZE))
	_world = SimWorld.new(_db, 611, Rect2(0, 0, 1920, 2160))
	_layer.reset()
	for slot in _kinds.size():
		var kind := _kinds[slot]
		var corner := _corner(slot)
		for team in 2:
			var feet := corner + Vector2(68.0 + 140.0 * team, 107.0)
			var pos := BattleSpace.PROJECTION.affine_inverse() * (feet / ZOOM)
			_world.spawn_squad(kind, team, pos, Vector2.RIGHT if team == 0 else Vector2.LEFT, 1)
	_living.assign(_world.units)
	_elapsed = 0.0
	show_pose(_pose, 0)
	queue_redraw()


func _process(delta: float) -> void:
	if not _frozen:
		_elapsed += delta
		show_pose(_pose, int(_elapsed * SimWorld.TICK_RATE))


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_SPACE:
			_pose = ((_pose + 1) % SliceRig.Pose.size()) as SliceRig.Pose
			_elapsed = 0.0
		KEY_C:
			_color_safe = not _color_safe
			_layer.palettes(0, Heraldry.UNION, _color_safe)
		KEY_P:
			_frozen = not _frozen
		KEY_TAB:
			set_page((_page + 1) % page_count())
			return
	show_pose(_pose, int(_elapsed * SimWorld.TICK_RATE))


func show_pose(pose: SliceRig.Pose, tick: int, gallop: bool = false) -> void:
	# Direct pose changes and scrubbing begin a new preview sequence.
	if pose != _shown_pose or gallop != _shown_gallop or tick < _world.tick:
		_layer.reset()
	_shown_pose = pose
	_shown_gallop = gallop
	_world.tick = tick
	_world.corpses.clear()
	_world.units.assign(_living)
	_layer.flashes.clear()
	_layer.strikes.clear()
	for unit in _living:
		_demo_state(unit, pose, tick)
		unit.run_ticks = 0
		if gallop and pose == SliceRig.Pose.WALK and unit.def.id in ArmySpriteCatalog.CAVALRY:
			unit.velocity = Vector2(unit.def.speed, 0.0)
			unit.run_ticks = 4
	if pose == SliceRig.Pose.DEATH:
		_world.units.clear()
	_layer.render(_world, 1.0, Rect2(Vector2.ZERO, Vector2(1920, 1080) / ZOOM))
	_caption.text = (
		"BLACK DAY   /   %d of %d   %s        Tab  Roster     Space  Pose     C  Palette     P  Pause"
		% [_page + 1, page_count(), SliceRig.Pose.keys()[pose]]
	)


func _demo_state(unit: SimUnit, pose: SliceRig.Pose, tick: int) -> void:
	unit.velocity = Vector2(20, 0) if pose == SliceRig.Pose.WALK else Vector2.ZERO
	unit.state = SimUnit.State.BRACING if pose == SliceRig.Pose.READY else SimUnit.State.IDLE
	unit.cooldown_ticks = 0
	match pose:
		SliceRig.Pose.ATTACK:
			_layer.strikes[unit.id] = tick + SoldierArt.ATTACK_TICKS - tick % 17
			if _layer.strikes[unit.id] <= tick:
				_layer.strikes.erase(unit.id)
		SliceRig.Pose.HIT:
			_layer.flashes[unit.id] = tick + SoldierArt.HIT_TICKS - tick % 13
			if _layer.flashes[unit.id] <= tick:
				_layer.flashes.erase(unit.id)
		SliceRig.Pose.RELOAD:
			unit.cooldown_ticks = (
				unit.def.attack_interval_ticks - tick % maxi(1, unit.def.attack_interval_ticks)
			)
		SliceRig.Pose.DEATH:
			var body := SimCorpse.new(unit.pos, unit.def, unit.team, tick - tick % 19)
			_world.corpses.append(body)


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), Color("222722"))
	var index := 0
	for kind in _kinds:
		var corner := _corner(index)
		draw_rect(Rect2(corner, BOX), Color("424a35") if index % 2 == 0 else Color("383e35"))
		draw_string(
			ThemeDB.fallback_font,
			corner + Vector2(15, 143),
			UiText.unit(kind),
			HORIZONTAL_ALIGNMENT_LEFT,
			256.0,
			19,
			Color("eee5ce")
		)
		index += 1


static func _corner(index: int) -> Vector2:
	return Vector2(54, 83) + PITCH * Vector2(index % COLUMNS, index / COLUMNS)
