class_name KeepRelief
extends RefCounted
## The idle reserve by the keep defends it. Foot soldiers who hold ground without an order
## within keep_relief_range of the keep (data/siege.json) go for the enemies who broke
## through to it (keep_guard_range, as the gate guard does), and walk back to their post when
## the court is clear. Shooters, heroes and specialists stay; any order or siege task of the
## player's comes first. C++: NativeSiegeSession::Core::relieve_keep.

## Battle setup: the campaign's own castle has a reserve that answers.
const ACTIVE: String = "keep_relief"

## Squads fighting at the keep now: squad id → [post, stance to take up again].
var _posts: Dictionary[int, Vector2] = {}
var _stances: Dictionary[int, SimSquad.Stance] = {}
var _near: Array[SimSquad] = []


static func install(world: SimWorld, configuration: Dictionary) -> void:
	var siege := world.siege
	if DataConvert.to_bool(configuration.get(ACTIVE)) and siege.fortress.ring != null:
		siege.keep.relief = KeepRelief.new()


## Leads [param squad] this tick if the keep needs it. True when it did.
func lead(world: SimWorld, squad: SimSquad) -> bool:
	if squad.team != 0:
		return false
	var away := _posts.has(squad.id)
	if away and not _free(world, squad):
		_dismiss(squad)
		return false
	var due := (world.tick + squad.id) % SquadAI.RETARGET_PERIOD == 0
	if not away and not (due and _called(world, squad)):
		return false
	var threat := _threat(world, squad, due)
	if threat == null and not away:
		return false
	if not away:
		_posts[squad.id] = squad.anchor
		_stances[squad.id] = squad.stance
		squad.stance = SimSquad.Stance.DEFENSIVE
	squad.target_squad_id = threat.id if threat != null else -1
	squad.think_now = false
	squad.intent_moves = false
	squad.thought_pass = world.squad_passes
	squad.thought_tick = world.tick
	if threat != null:
		SquadAI._fight(world, squad, threat, SimSquad.Stance.DEFENSIVE)
		return true
	var post := _posts[squad.id]
	var arrived := SquadAI.move_anchor(world, squad, post, squad.def.radius, 1.0, true)
	squad.mode = SimSquad.Mode.HOLD if arrived else SimSquad.Mode.ADVANCE
	if arrived:
		_dismiss(squad)
	return true


## Back to ordinary decisions, from the next one on.
func _dismiss(squad: SimSquad) -> void:
	squad.stance = _stances[squad.id]
	squad.think_now = true
	_posts.erase(squad.id)
	_stances.erase(squad.id)


## Kinds of soldiers that leave their post for the keep.
static func answers(def: UnitDef) -> bool:
	return (
		not def.is_ranged()
		and not def.flyer
		and not def.civilian
		and def.has_tag(&"infantry")
		and not def.has_tag(&"hero")
		and not def.has_tag(&"specialist")
	)


func _free(world: SimWorld, squad: SimSquad) -> bool:
	return (
		squad.order == SimSquad.Order.NONE
		and squad.order_queue.is_empty()
		and squad.wall_section < 0
		and not world.siege.tasks.has(squad.id)
	)


func _called(world: SimWorld, squad: SimSquad) -> bool:
	var reach := world.siege.catalog.number("keep_relief_range")
	return (
		squad.stance != SimSquad.Stance.AGGRESSIVE
		and not squad.autonomous_guard
		and answers(squad.def)
		and _free(world, squad)
		and squad.anchor.distance_squared_to(world.siege.keep.point) <= reach * reach
	)


## The intruder at the keep nearest to [param squad]; looks for a nearer one when [param due].
func _threat(world: SimWorld, squad: SimSquad, due: bool) -> SimSquad:
	var keep := world.siege.keep.point
	var reach := world.siege.catalog.number("keep_guard_range")
	var best := world.get_squad(squad.target_squad_id)
	if not KeepDefense.intruder(world, keep, reach, best):
		best = null
	if not due:
		return best
	var distance := INF
	_near.clear()
	world.squad_grid.query(keep, reach, _near)
	for other in _near:
		if not KeepDefense.intruder(world, keep, reach, other):
			continue
		var next := squad.anchor.distance_squared_to(other.anchor)
		if next < distance or (next == distance and best != null and other.id < best.id):
			best = other
			distance = next
	return best
