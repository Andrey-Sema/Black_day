class_name FieldDamageRuins
extends RefCounted
## Drawable remnants of field walls this view saw fall (walls are still ephemeral).
## Purchased tower ruins are now actual durable works, not visual history.

var walls: Array[FieldWall] = []
var revision: int = 0
var _world: SimWorld
var _works_revision: int = -1
var _standing_walls: Array[FieldWall] = []


func collect(world: SimWorld) -> void:
	if world != _world:
		_world = world
		_works_revision = -1
		walls.clear()
		_standing_walls.clear()
		revision += 1
	if world.siege == null:
		return
	var works := world.siege.works
	if works.revision == _works_revision:
		return
	_works_revision = works.revision
	var old_size := walls.size()
	var fallen := _remember_fallen(works)
	_clear_rebuilt(works)
	if fallen or old_size != walls.size():
		revision += 1
	_standing_walls = works.walls.duplicate()


## Both legacy damage and native projection set zero on a field wall before removal.
## A sold or deliberately cleared work still has health, so its disappearance is not a ruin.
func _remember_fallen(works: FieldWorks) -> bool:
	var changed := false
	for wall in _standing_walls:
		if wall.hp == 0 and wall not in works.walls and wall not in walls:
			walls.append(wall)
			changed = true
	return changed


func _clear_rebuilt(works: FieldWorks) -> void:
	if walls.is_empty():
		return
	var occupied: Array[Rect2] = []
	for wall in works.walls:
		if wall.hp > 0:
			occupied.append(works.wall_rect(wall))
	for tower in works.towers:
		if tower.hp > 0:
			occupied.append(works.tower_rect(tower))
	for i in range(walls.size() - 1, -1, -1):
		var bounds := works.wall_rect(walls[i])
		if occupied.any(func(other: Rect2) -> bool: return bounds.intersects(other)):
			walls.remove_at(i)
