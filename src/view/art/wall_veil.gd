class_name WallVeil
extends RefCounted
## Which soldiers stand behind the northern wall of the castle. The wall is drawn before the
## soldiers, so without a mark the men at its foot would look as if they stood on its walk:
## SoldierArt draws them faint instead, and the player still sees who gathers there.

## The strip behind the wall that its masonry covers on screen, as a share of the full
## height: a man at the far end of it already shows his head and shoulders.
const SHARE: float = 0.85
## How often (ticks) the wall is looked over for new breaches.
const PERIOD: int = 10

## The outer face (field y) of each module of the northern wall, west to east; INF where
## nothing stands. Empty: this battle has no such wall.
var faces := PackedFloat32Array()
var from_x: float = 0.0
var step: float = 1.0
var depth: float = 0.0
var _read_at: int = -1


func due(tick: int) -> bool:
	return _read_at < 0 or absi(tick - _read_at) >= PERIOD


func read(world: SimWorld) -> void:
	_read_at = world.tick
	faces.clear()
	var ring := world.siege.fortress.ring if world.siege != null else null
	if ring == null or not world.siege.fortress.west_field:
		return
	from_x = ring.pieces[0].band.x
	step = ring.module_span
	depth = (
		world.db.siege.number("wall_height")
		* BattleSpace.HEIGHT
		/ BattleSpace.PROJECTION.y.y
		* SHARE
	)
	for i in ring.side_pieces:
		var piece := ring.pieces[i]
		var stands := piece.hp > 0 and not piece.dismantled
		faces.append(ring.wall_line(piece) - ring.half_width if stands else INF)


func hides(at: Vector2, height: float) -> bool:
	if height > 0.0 or faces.is_empty():
		return false
	var column := floori((at.x - from_x) / step)
	if column < 0 or column >= faces.size():
		return false
	var gap := faces[column] - at.y
	return gap >= 0.0 and gap < depth
