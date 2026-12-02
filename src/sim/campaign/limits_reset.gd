class_name LimitsReset
extends RefCounted
## "Reset all limits!": on a rare new day the keep wakes up as if its limits were reset (a nod
## to the assistants this chronicle was written with, whose limits reset now and then). Every
## damaged wall, tower and building is mended, a broken gate too, and every squad of the
## roster stands at full strength again, its wounded back in the ranks.
## Each new day (a dawn of the campaign, the next scene of the story) rolls
## rules.events.limits_reset_chance, limits_reset_hard_chance in the hard mode; after more than
## limits_reset_drought_days days in a row without it, the chance is doubled (once).
## The roll is a hash of the campaign's seed and day (TownLife.roll), never world.rng.

const NOTE: String = (
	"Reset all limits! Every wall, tower and building stands whole again, and every squad is"
	+ " at full strength."
)


## The chance of the event today, in hundredths of a percent.
static func chance(state: CampaignState) -> int:
	var rules := state.event_rules
	if rules == null:
		return 0
	var base := (
		rules.limits_reset_hard_chance if CampaignEvents.hard(state) else rules.limits_reset_chance
	)
	return base * 2 if state.limits_quiet > rules.limits_reset_drought_days else base


## Rolls the event for the new day; true (and the keep restored) when it came.
static func dawn(state: CampaignState, db: GameDB) -> bool:
	state.limits_reset = false
	if state.event_rules == null:
		return false
	if TownLife.roll(state, "limits_reset", 0, 10000) >= chance(state):
		state.limits_quiet += 1
		return false
	state.limits_quiet = 0
	restore(state, db)
	return true


## What the event does: whole walls and buildings, full squads.
static func restore(state: CampaignState, db: GameDB) -> void:
	state.limits_reset = true
	for row in state.roster:
		var kind := StringName(str(row["kind"]))
		if db.has_unit(kind):
			row["fit"] = db.get_unit(kind).squad_size
			row["wounded"] = []
	state.gate_broken = false
	state.idle_buildings.clear()
	if state.siege_catalog != null and state.fort.has("walls"):
		MasonRepairs.everything(state)
	state.summary = NOTE if state.summary.is_empty() else state.summary + "\n" + NOTE
