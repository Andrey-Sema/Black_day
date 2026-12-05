class_name AssaultGaps
extends RefCounted
## Gaps in the player's field works (0.21.0, a playtest: two "fronts" behind one outer wall
## filed through its single gap and were one front under the towers). A lane whose way in turns
## through the same gap as the main section's is not a second front: its squads cut their own way
## through the works (SimSquad.cut_through, FieldWorks.detour) instead.

## A lane's way in is judged from this far out (px); two ways turning within SAME_GAP px of each
## other round the player's field works file through one gap.
const APPROACH_DEPTH: float = 720.0
const SAME_GAP: float = 160.0
## Radius (px) the way is weighed for: an ordinary soldier.
const WALKER: float = 9.0


## True when the way in to [param lane] turns through the same gap as the way to [param main].
static func shared(world: SimWorld, main: int, lane: int) -> bool:
	var siege := world.siege
	if siege == null or lane < 0 or main < 0 or lane == main or siege.works.walls.is_empty():
		return false
	var wall := siege.fortress
	if lane >= wall.segments.size() or main >= wall.segments.size():
		return false
	var main_gap := gap(world, main)
	var other := gap(world, lane)
	return main_gap.is_finite() and other.is_finite() and main_gap.distance_to(other) < SAME_GAP


## The first turn of the way in to [param lane] round the field works (dangers not weighed), or
## INF when the way is straight.
static func gap(world: SimWorld, lane: int) -> Vector2:
	var wall := world.siege.fortress
	var section := wall.segments[lane]
	var start := world.clamp_to_field(wall.face(section, 1, APPROACH_DEPTH))
	var goal := wall.face(section, 1, 20.0)
	var way := world.siege.works.detour(start, goal, WALKER)
	if way.is_equal_approx(goal) or way.is_equal_approx(start):
		return Vector2.INF
	return way
