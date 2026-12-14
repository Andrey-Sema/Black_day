class_name SiegeDisplayFeed
extends RefCounted
## Producer half of the siege display: reads the owner's presentation (SiegePublication from
## the native owner, or SiegeTestSource) and hands it to a SiegeDisplay. Runs on whatever
## thread steps the owner, after its job of ticks (SimRunner's worker in the game): it starts
## no thread and never steps the battle itself.
##
## The owner's message log is acknowledged only once the display holds every message of the
## batch, so a display that falls behind or refuses a batch loses nothing: the owner keeps it
## and pending() repeats it next time.

const Publication = preload("res://src/sim/siege/siege_publication.gd")

## state(), pending(), acknowledge(generation, through): SiegePublication or SiegeTestSource.
var source: Object
var display: SiegeDisplay
var generation: int
## Highest serial acknowledged to the owner.
var acknowledged: int = 0


func _init(p_source: Object, p_display: SiegeDisplay, p_generation: int) -> void:
	source = p_source
	display = p_display
	generation = p_generation


## The only reader of [param owner]'s presentation, registered at tick 0 (the owner allows
## one), and [param display] switched to its battle. Null if either refuses.
static func attach(
	owner: SiegeSession, world: SimWorld, p_display: SiegeDisplay
) -> SiegeDisplayFeed:
	var publication := Publication.new()
	if not publication.connect_owner(owner, world) or not p_display.begin(owner._generation):
		return null
	return SiegeDisplayFeed.new(publication, p_display, owner._generation)


## One delivery after a job of ticks. REFUSED also when the owner's packets are empty
## (not read between steps, or another generation).
func deliver() -> SiegeDisplay.Result:
	var state: Dictionary = source.call(&"state")
	var batch: Dictionary = source.call(&"pending")
	if state.is_empty() or batch.is_empty():
		return SiegeDisplay.Result.REFUSED
	var result := display.publish_stream(state, batch)
	var through: int = batch.through
	if (
		result in [SiegeDisplay.Result.ACCEPTED, SiegeDisplay.Result.REPEATED]
		and through > acknowledged
		and display.current_generation() == generation
		and display.cursor() >= through
		and source.call(&"acknowledge", generation, through)
	):
		acknowledged = through
	return result
