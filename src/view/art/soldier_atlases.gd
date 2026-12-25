class_name SoldierAtlases
extends RefCounted
## Builds the atlas of a soldier type that first shows up in the middle of a battle without
## stopping the game: SoldierArt used to do it inside the frame, 60 to 110 ms on a fast PC.
## One type at a time: the pictures load on Godot's loader threads, are read a few a frame, and
## the worker pool joins them; until then the type's soldiers are not drawn (a quarter of a
## second, and they come from the far edge of the field). Main thread only, but for the join.

## How long a frame may read pictures (us); a type is ready within a few frames then.
const READ_USEC: int = 3000

## Off: everything at once, as tests without a window expect.
static var enabled: bool = DisplayServer.get_name() != "headless"

var _queue: Array[StringName] = []
var _nodes: Dictionary[StringName, MultiMeshInstance2D] = {}
var _paths := PackedStringArray()
var _sheets: Array[Texture2D] = []
var _pictures: Array[Image] = []
var _made: Image
var _task: int = -1
var _failed: bool = false


## Gives [param node] the atlas of [param kind]: [param kept] from the last battle, or a new
## one: at once while a battle opens, else in the background ([param later]).
func dress(
	node: MultiMeshInstance2D,
	kind: StringName,
	kept: Texture2D,
	later: bool,
	history: FrameHistory = null
) -> void:
	node.texture = kept
	if kept != null:
		return
	if later and enabled:
		node.visible = false
		_nodes[kind] = node
		_queue.append(kind)
		return
	var start := Time.get_ticks_usec()
	node.texture = ArmySpriteCatalog.render_texture(kind)
	if history != null:
		history.event(FrameHistory.Event.NEW_ATLAS, start)


func busy() -> bool:
	return not _queue.is_empty()


## The next bit of work, once a frame.
func step(history: FrameHistory = null) -> void:
	if _queue.is_empty():
		return
	var start := Time.get_ticks_usec()
	var atlas: ImageTexture = null
	if _task != -1:
		atlas = _collect()
	elif _paths.is_empty():
		_request()
	elif _pictures.size() == _paths.size():
		_start_join()
	else:
		while not _failed and _pictures.size() < _paths.size() and _read_one():
			if Time.get_ticks_usec() - start > READ_USEC:
				break
	if _failed:
		atlas = ArmySpriteCatalog.render_texture(_queue[0])
	if atlas == null:
		return
	var kind: StringName = _queue.pop_front()
	var node := _nodes[kind]
	_nodes.erase(kind)
	_drop()
	node.texture = atlas
	node.visible = true
	if history != null:
		history.event(FrameHistory.Event.NEW_ATLAS, start)


func _request() -> void:
	var kind := _queue[0]
	_paths = ArmySpriteCatalog.sheets(kind, false) + ArmySpriteCatalog.sheets(kind, true)
	for path in _paths:
		_failed = _failed or ResourceLoader.load_threaded_request(path) != OK


## False when the next picture is not loaded yet.
func _read_one() -> bool:
	var path := _paths[_pictures.size()]
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		var sheet := ResourceLoader.load_threaded_get(path) as Texture2D
		_sheets.append(sheet)
		_pictures.append(sheet.get_image())
		return true
	if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		_failed = true
	return false


func _start_join() -> void:
	var kind := _queue[0]
	var cell := ArmySpriteCatalog.cell_of(kind)
	var part := ArmySpriteCatalog.trim(kind)
	var rows := ArmySpriteCatalog.atlas_row_count(kind)
	_task = WorkerThreadPool.add_task(_join.bind(_pictures, cell, part, rows))


func _collect() -> ImageTexture:
	if not WorkerThreadPool.is_task_completed(_task):
		return null
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	return ImageTexture.create_from_image(_made)


## Forgets what is not ready yet (a new battle).
func clear() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	# A requested picture must be taken, or the loader keeps it.
	for i in range(_pictures.size(), _paths.size()):
		if (
			ResourceLoader.load_threaded_get_status(_paths[i])
			!= ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
		):
			ResourceLoader.load_threaded_get(_paths[i])
	_drop()
	_queue.clear()
	_nodes.clear()


func _join(pictures: Array[Image], cell: Vector2i, part: Rect2i, rows: int) -> void:
	_made = ArmySpriteCatalog.joined(pictures, cell, part, rows)


func _drop() -> void:
	_paths.clear()
	_sheets.clear()
	_pictures = []
	_made = null
	_failed = false
