extends RefCounted


## The scenes a campaign has won before [param id]: a whole route from the story's start,
## through the first scene that leads to each step. The route's length is the campaign's
## progress (StoryProfile.route_progress), which sets the enemy's escalation, as in a real
## campaign: White Mill comes after two won scenes, Pale Bridge after five.
static func predecessors(story: StoryCatalog, id: String) -> PackedStringArray:
	return TrialPowers.predecessors(story, id)
