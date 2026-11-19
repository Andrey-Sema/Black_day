class_name SimEvent
extends RefCounted
## Something that happened during a tick, for views (sound, VFX, UI). Carries data BY VALUE:
## the units involved may already be removed when the view reads it.
## Views only read events; they never feed anything back into the simulation.

enum Type { ATTACK, HIT, MISS, DIED }

var type: Type
var source_id: int = -1
var target_id: int = -1
var source_team: int = -1
var from: Vector2 = Vector2.ZERO
var to: Vector2 = Vector2.ZERO
var amount: int = 0
var ranged: bool = false


static func create(p_type: Type, source: SimUnit, target: SimUnit, p_amount: int = 0) -> SimEvent:
	var event := SimEvent.new()
	event.type = p_type
	event.amount = p_amount
	if source != null:
		event.source_id = source.id
		event.source_team = source.team
		event.from = source.pos
		event.ranged = source.def.is_ranged()
	if target != null:
		event.target_id = target.id
		event.to = target.pos
	return event
