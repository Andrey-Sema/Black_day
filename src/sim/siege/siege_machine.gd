class_name SiegeMachine
extends RefCounted
## Siege engines and specialist attackers share a lifecycle with data-driven work actions.

enum State { APPROACH, WORK, ACCESS, SPENT, DESTROYED }

var id: int
var profile: SiegeProfile
var target_section: int
var pos: Vector2
var state: State = State.APPROACH
var hp: int
var ready_at: int = 0
var heat_until: int = 0
var shots: int = 0
var slow_until: int = 0
var marked_until: int = 0
## Forced march from the field edge, as for squads (SimSquad.march_x).
var march_x: float = 0.0
var march_speed: float = 1.0


func _init(p_id: int, p_profile: SiegeProfile, target: int, position: Vector2) -> void:
	id = p_id
	profile = p_profile
	target_section = target
	pos = position
	hp = profile.hp


func active() -> bool:
	return state < State.SPENT


func damage(amount: int, arrows: bool = false) -> void:
	if not active():
		return
	var applied := maxi(1, roundi(amount * profile.cover)) if arrows else amount
	hp = maxi(0, hp - maxi(0, applied))
	if hp == 0:
		state = State.DESTROYED
