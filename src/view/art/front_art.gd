class_name FrontArt
extends RefCounted
## Terrain shader coordinates, derived from the same thresholds as army movement.


static func layout_for(terrain: String, bounds: Rect2) -> Vector4:
	var center := bounds.get_center().y * BattleSpace.DEPTH
	match terrain:
		"ford":
			return Vector4(
				1,
				Battlefront.FORD_X,
				Battlefront.FORD_HALF_WATER,
				Battlefront.FORD_HALF_PATH * BattleSpace.DEPTH
			)
		"port":
			return Vector4(
				2,
				Battlefront.PORT_X,
				bounds.size.y * Battlefront.PORT_FRACTION * BattleSpace.DEPTH,
				0
			)
		"pass":
			return Vector4(
				3, Battlefront.PASS_X, center, Battlefront.PASS_HALF_PATH * BattleSpace.DEPTH
			)
	return Vector4.ZERO
