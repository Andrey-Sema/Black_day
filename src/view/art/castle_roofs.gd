class_name CastleRoofs
extends Node2D
## The tops of the castle's towers, over the soldiers: the castle's own picture lies under
## them (LandscapeLayer), and a man behind a tower would seem to stand on its roof.

var _landscape: LandscapeLayer
var _world: SimWorld
var _seen: int = -1


## Repaints when the masonry below was repainted.
func sync(world: SimWorld, landscape: LandscapeLayer) -> void:
	if world == _world and landscape.redraws == _seen:
		return
	_world = world
	_landscape = landscape
	_seen = landscape.redraws
	material = landscape.material
	queue_redraw()


func _draw() -> void:
	if _world == null or _world.siege == null:
		return
	var art := CastleArt.of(_world.siege.fortress)
	if art != null:
		art.tops(self, _world.siege, BattleLight.at(_world.front))


## The corner towers and gatehouses (CastleArt.tower_key) that have lost their tops.
static func gone(siege: SiegeBattle) -> Dictionary[String, bool]:
	var out: Dictionary[String, bool] = {}
	if siege.ring_turrets != null:
		for row in siege.ring_turrets.plan:
			var tower := siege.ring_turrets.towers[row.phase]
			if tower.hp <= 0 or tower.ring_masked:
				out[CastleArt.tower_key(siege.fortress, row)] = true
	return out
