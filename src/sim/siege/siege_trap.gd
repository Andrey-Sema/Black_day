class_name SiegeTrap
extends RefCounted
## A fixed defensive slot ahead of the wall.

var section: int
var profile: SiegeProfile
var position: Vector2
var spent: bool = false
var hp: int
var ready_at: int = 0
var heat_until: int = 0


func _init(index: int, definition: SiegeProfile, point: Vector2) -> void:
	section = index
	profile = definition
	position = point
	hp = profile.hp


func damage(amount: int) -> void:
	hp = maxi(0, hp - amount)
	if hp == 0:
		spent = true
		heat_until = 0


## Scouts see surface works on this front, not hidden mines or traps behind the curtain wall.
## Physical contact and the hazard rules still apply to every trap.
func scouted_from_front(wall: SiegeFortress) -> bool:
	return not spent and profile.mode != &"mine" and wall.open_approach(position)
