class_name SiegeMachine
extends RefCounted
## Siege engines and specialist attackers share a lifecycle with data-driven work actions.

enum State { APPROACH, WORK, ACCESS, SPENT, DESTROYED }

const NO_AIM: int = 1 << 30

var id: int
var profile: SiegeProfile
var target_section: int
var pos: Vector2
var state: State = State.APPROACH
var hp: int
var max_hp: int
## Share (percent) of soldiers' blows and shots that tells on it (tents: camp.tent_troop_percent).
var troop_percent: int = 100
var ready_at: int = 0
var heat_until: int = 0
var shots: int = 0
var slow_until: int = 0
var marked_until: int = 0
## Forced march from the field edge, as for squads (SimSquad.march_x).
var player_ordered: bool = false
## Explicit player camp identity; EnemyCamp's own works do not set this.
var expedition_work: StringName
var march_x: float = 0.0
var march_speed: float = 1.0
## Squad that carries this ladder (LadderCrew.attach), or -1 for an engine that moves on
## its own. A carried ladder rides with its crew and falls once the whole crew is dead.
var bearers: int = -1
## Last tick it moved, worked or changed state (SiegeWarfare): an engine stuck longer than
## SiegeOrders.STALL_TICKS no longer holds waiting infantry.
var moved_at: int = 0
## Stone- and bolt-throwers: site of the tower this engine shoots at (EngineAim; field towers
## have negative sites), NO_AIM for none, and how often it moved to reach another tower.
var aim_site: int = NO_AIM
## The corner of a field work the engine rolls to on its way round it (EngineRoute); INF:
## none. Kept until reached, so the engine does not swing between two corners.
var waypoint: Vector2 = Vector2.INF
var aim_moves: int = 0


func _init(p_id: int, p_profile: SiegeProfile, target: int, position: Vector2) -> void:
	id = p_id
	profile = p_profile
	target_section = target
	pos = position
	hp = profile.hp
	max_hp = profile.hp


func active() -> bool:
	return state < State.SPENT


## A ladder still on its crew's shoulders: only its bearers can be hit, not the ladder.
func carried() -> bool:
	return bearers >= 0 and state == State.APPROACH


## Removes the engine at once (pushed off the wall, countermined, its crew killed).
func destroy() -> void:
	if active():
		hp = 0
		state = State.DESTROYED


func damage(amount: int, arrows: bool = false) -> void:
	if not active() or carried():
		return
	var applied := maxi(1, roundi(amount * profile.cover)) if arrows else amount
	hp = maxi(0, hp - maxi(0, applied))
	if hp == 0:
		state = State.DESTROYED
