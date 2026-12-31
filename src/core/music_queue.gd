class_name MusicQueue
extends RefCounted
## The order pieces follow each other in a list: as listed, shuffled or one again and again.
## Shuffled, every piece is heard once before any comes back, and none is heard twice running.

const MAX_HISTORY: int = 64

var list: PackedStringArray = []
var index: int = -1
var _bag: PackedInt32Array = []
var _history: PackedInt32Array = []
var _dice := RandomNumberGenerator.new()


func _init(seed_value: int = -1) -> void:
	if seed_value < 0:
		_dice.randomize()
	else:
		_dice.seed = seed_value


func current() -> String:
	return list[index] if index >= 0 and index < list.size() else ""


## Takes [param tracks] as the list. The piece being played keeps its place when it is still
## there, so moving a track does not start the music again. Returns whether it is.
func set_list(tracks: PackedStringArray) -> bool:
	if tracks == list:
		return index >= 0
	var playing := current()
	list = tracks.duplicate()
	_bag.clear()
	_history.clear()
	if current() != playing or playing.is_empty():
		index = list.find(playing) if not playing.is_empty() else -1
	return index >= 0


## The first piece of the list (any of them when shuffled), not [param after] if it can be helped.
func begin(order: MusicChoice.Order, after: String = "") -> String:
	_bag.clear()
	_history.clear()
	index = -1
	if list.is_empty():
		return ""
	index = _draw(after) if order == MusicChoice.Order.SHUFFLE else 0
	return current()


func play_at(position: int) -> String:
	if position < 0 or position >= list.size():
		return ""
	_remember()
	index = position
	var waiting := _bag.find(position)
	if waiting >= 0:
		_bag.remove_at(waiting)
	return current()


## The next piece. Asked by the player ([param asked]) it moves on even from a repeated one.
func next(order: MusicChoice.Order, asked: bool = false) -> String:
	if list.is_empty():
		return ""
	if order == MusicChoice.Order.REPEAT_ONE and not asked and index >= 0:
		return current()
	_remember()
	if order == MusicChoice.Order.SHUFFLE:
		index = _draw(current())
	else:
		index = (index + 1) % list.size()
	return current()


## The piece heard before; without one, the previous in the list.
func previous() -> String:
	if list.is_empty():
		return ""
	if _history.is_empty():
		index = posmod(index - 1, list.size())
	else:
		index = _history[-1]
		_history.remove_at(_history.size() - 1)
	return current()


func _remember() -> void:
	if index < 0:
		return
	_history.append(index)
	if _history.size() > MAX_HISTORY:
		_history.remove_at(0)


func _draw(after: String) -> int:
	if _bag.is_empty():
		for i in list.size():
			_bag.append(i)
		for i in range(_bag.size() - 1, 0, -1):
			var other := _dice.randi_range(0, i)
			var kept := _bag[i]
			_bag[i] = _bag[other]
			_bag[other] = kept
	# Another piece than the last one, looking on through the bag, then through the whole list.
	for i in range(_bag.size() - 1, -1, -1):
		if list[_bag[i]] != after:
			var drawn := _bag[i]
			_bag.remove_at(i)
			return drawn
	_bag.clear()
	var others := PackedInt32Array()
	for i in list.size():
		if list[i] != after:
			others.append(i)
	return others[_dice.randi_range(0, others.size() - 1)] if not others.is_empty() else 0
