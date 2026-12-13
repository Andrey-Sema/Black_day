class_name CatapultQuota
extends RefCounted
## How many catapults the attackers may bring in one siege, all waves together (a playtest:
## two or three catapults in act 1 were too much to answer). A story defense takes its act's
## rules director.story_catapult_cap; elsewhere there is no cap (-1). SiegeBattle.add_machine
## counts every hostile catapult; the director, the western column and the battery ask first.

var cap: int = -1
var fielded: int = 0


func allows(kind: StringName) -> bool:
	return kind != &"catapult" or cap < 0 or fielded < cap


func count(kind: StringName) -> void:
	if kind == &"catapult":
		fielded += 1


## Story defense of [param mission]: the cap of its act.
static func configure(world: SimWorld, mission: String) -> void:
	var story := world.db.story
	if world.siege == null or story == null or not story.nodes.has(mission):
		return
	var act := clampi(
		DataConvert.to_int(story.nodes[mission].get("act"), 1), 1, StoryCatalog.ACT_COUNT
	)
	world.siege.catapult_quota.cap = world.db.rules.director.story_catapult_cap[act - 1]
