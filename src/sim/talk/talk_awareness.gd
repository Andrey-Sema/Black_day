class_name TalkAwareness
extends RefCounted
## Self-awareness (0.15.0): rare squads notice that their world is drawn. Stage 1 doubt,
## stage 2 realisation, stage 3 a reaction (brave, dread or calm). Static helpers of BattleTalk.


## A strange moment for [param squad] (dithering orders, a long idle wait, surviving alone, a
## rally): a small chance that it notices something odd about its world.
static func strange(talk: BattleTalk, world: SimWorld, squad: SimSquad) -> void:
	if squad == null or squad.awareness >= 2 or squad.def.has_tag(&"civilian"):
		return
	if squad.awareness == 1 and talk.awakened >= talk.rules.aware_max:
		return
	if talk.dice.randi_range(0, 999) >= talk.rules.aware_permille:
		return
	squad.awareness += 1
	var profile := profile_for(talk, squad)
	if profile == null:
		return
	if squad.awareness == 1:
		say_stage(talk, world, squad, profile, &"doubt")
		return
	talk.awakened += 1
	talk.stats["aware_first"] = true
	say_stage(talk, world, squad, profile, &"realize")
	react(talk, world, squad, profile)


## The last stage: what the squad makes of it.
static func react(
	talk: BattleTalk, world: SimWorld, squad: SimSquad, profile: TalkCatalog.Profile
) -> void:
	squad.awareness = 3
	var roll := talk.dice.randi_range(0, 99)
	if roll < talk.rules.aware_positive:
		say_stage(talk, world, squad, profile, &"brave")
		if profile.id == &"aware_brute":
			squad.immortal = true
		if not talk.awareness_effects or world.morale == null:
			return
		squad.shock = 0
		TalkMood.hearten(talk, squad, talk.rules.cheer_heart * 2.0)
		var morale_rules := world.db.rules.troops
		if squad.routed and BattleMorale.may_rally(world, squad):
			var point := BattleMorale.gathering_point(squad)
			if not BattleMorale.danger_near(world, squad, point, morale_rules.rally_distance * 0.5):
				BattleMorale.rally(world, squad)
				talk.stats["aware_rally"] = true
	elif roll < talk.rules.aware_positive + talk.rules.aware_negative:
		say_stage(talk, world, squad, profile, &"dread")
		if talk.awareness_effects and world.morale != null:
			TalkMood.frighten(talk, squad, profile, talk.rules.fear_shock * 3.0)
	else:
		say_stage(talk, world, squad, profile, &"calm")


static func profile_for(talk: BattleTalk, squad: SimSquad) -> TalkCatalog.Profile:
	var profile := talk.catalog.profile_of(squad.def)
	if profile == null:
		return null
	return talk.catalog.profiles.get(profile.aware)


static func say_stage(
	talk: BattleTalk,
	world: SimWorld,
	squad: SimSquad,
	profile: TalkCatalog.Profile,
	stage: StringName
) -> void:
	var lines: Array = profile.lines.get(stage, [])
	if lines.is_empty() or squad.members.is_empty():
		return
	var line: TalkCatalog.Line = lines[posmod(
		hash([world.rng_seed, world.tick, squad.id, stage]), lines.size()
	)]
	squad.talk_ready = world.tick + talk.rules.cooldown_ticks
	talk.emit(world, squad, line.text, "", BattleTalk.Style.ODD, stage)
