class_name TalkMood
extends RefCounted
## What battle chatter does to morale (0.15.0): heart, steadying, fear and taunts, with the
## rank weight, the fading of repeated words and the caps. Static helpers of BattleTalk.


## Rank of a speaker: veterans by their grade, heroes from level 3, captains and bosses 3.
static func rank_of(squad: SimSquad) -> int:
	var rank := squad.veteran_grade
	if squad.def.has_tag(&"hero") and squad.hero_level >= 3:
		rank = maxi(rank, 3)
	if squad.def.has_tag(&"captain") or squad.def.has_tag(&"boss"):
		rank = maxi(rank, 3)
	elif squad.def.has_tag(&"elite"):
		rank = maxi(rank, 2)
	return rank


static func apply(
	talk: BattleTalk,
	world: SimWorld,
	speaker: SimSquad,
	profile: TalkCatalog.Profile,
	effect: BattleTalk.Effect
) -> void:
	if effect == BattleTalk.Effect.NONE or world.morale == null:
		return
	var weight := talk.rules.rank_factor if rank_of(speaker) >= talk.rules.rank_threshold else 1.0
	var reach := talk.rules.effect_range * weight
	var enemies := effect == BattleTalk.Effect.TAUNT
	var heard := hearers(talk, world, speaker, reach, enemies)
	for squad in heard:
		var listener := talk.catalog.profile_of(squad.def)
		var faded := fade(talk, world, squad)
		match effect:
			BattleTalk.Effect.CHEER:
				hearten(talk, squad, talk.rules.cheer_heart * weight * faded)
			BattleTalk.Effect.STEADY:
				squad.shock = maxi(
					0, squad.shock - roundi(talk.rules.steady_shock * weight * faded)
				)
			BattleTalk.Effect.FEAR:
				frighten(talk, squad, listener, talk.rules.fear_shock * weight * faded)
			BattleTalk.Effect.TAUNT:
				taunted(
					talk,
					squad,
					listener,
					talk.rules.taunt_shock * talk.rules.enemy_factor * weight * faded
				)
	if effect == BattleTalk.Effect.FEAR or effect == BattleTalk.Effect.STEADY:
		# The speaker hears himself too: a shaken squad's own cry, an officer's own resolve.
		if effect == BattleTalk.Effect.FEAR:
			frighten(talk, speaker, profile, talk.rules.fear_shock * fade(talk, world, speaker))


static func hearers(
	talk: BattleTalk, world: SimWorld, speaker: SimSquad, reach: float, enemies: bool
) -> Array[SimSquad]:
	talk.heard.clear()
	var found: Array[SimSquad] = []
	talk.query.clear()
	world.grid.query_radius(speaker.anchor, reach, talk.query)
	for unit in talk.query:
		if talk.heard.has(unit.squad_id) or not unit.is_alive():
			continue
		if (unit.team != speaker.team) != enemies or unit.squad_id == speaker.id:
			continue
		if unit.pos.distance_to(speaker.anchor) > reach:
			continue
		talk.heard[unit.squad_id] = true
		var squad := world.get_squad(unit.squad_id)
		if squad != null and not squad.routed:
			found.append(squad)
	found.sort_custom(
		func(a: SimSquad, b: SimSquad) -> bool:
			var da := a.anchor.distance_squared_to(speaker.anchor)
			var db := b.anchor.distance_squared_to(speaker.anchor)
			return da < db or (da == db and a.id < b.id)
	)
	if found.size() > talk.rules.max_recipients:
		found.resize(talk.rules.max_recipients)
	return found


## 1 / (1 + words talk.heard lately): repeated words reach a squad weaker and weaker.
static func fade(talk: BattleTalk, world: SimWorld, squad: SimSquad) -> float:
	if world.tick > squad.heat_until:
		squad.talk_heat = 0
	var share := 1.0 / (1.0 + squad.talk_heat)
	squad.talk_heat += 1
	squad.heat_until = world.tick + talk.rules.heat_ticks
	return share


static func hearten(talk: BattleTalk, squad: SimSquad, amount: float) -> void:
	squad.heart = mini(talk.rules.heart_cap, squad.heart + roundi(amount))


static func frighten(
	_talk: BattleTalk, squad: SimSquad, listener: TalkCatalog.Profile, amount: float
) -> void:
	if listener == null or squad.shock >= BattleTalk.FEAR_CEILING:
		return
	var felt := roundi(amount * listener.susceptible)
	squad.shock = mini(BattleTalk.FEAR_CEILING, squad.shock + felt)


static func taunted(
	talk: BattleTalk, squad: SimSquad, listener: TalkCatalog.Profile, amount: float
) -> void:
	if listener == null:
		return
	match listener.takes_taunt:
		&"provoked":
			hearten(talk, squad, amount * 0.5)
		&"fear":
			frighten(talk, squad, listener, amount)

# --- conversations ------------------------------------------------------------------------
