class_name EnemyCaptains
extends RefCounted
## Enemy captains (0.15.0; numbers in rules.json "captains"). An assault may bring captains:
## each marches with an escort squad of his faction and is paid, with it, from his wave's gold,
## so the army does not grow past its budget. Three kinds:
##   drill captain  — keeps his men in step: allied squads near him fight the enemy he fights;
##   war captain    — leads from the front and frightens (tag fear); when a squad near him
##                    breaks, his war cry steadies the others;
##   shield captain — the rock of the line: routed attackers near him may rally.
## Every captain lends resolve like a banner, his death shakes his side (BattleMorale), and a
## second captain nearby softens that blow (chain of command). The plan is rolled once per
## assault from the battle seed with its own generator: the combat dice never see it.

const NOTICES: Dictionary[StringName, String] = {
	&"drill_captain": "An enemy drill captain takes the field",
	&"war_captain": "An enemy war captain takes the field",
	&"shield_captain": "An enemy shield captain takes the field",
}


## The captains of the assault [param director] is about to send (rolled once per assault).
static func plan(world: SimWorld, director: AssaultDirector) -> void:
	var assault := director.waves if director.endless else 0
	if director.captain_assault == assault:
		return
	director.captain_assault = assault
	director.captain_kinds.clear()
	director.captain_waves.clear()
	var rules := world.db.rules.captains
	if director.raid and rules.in_raids == 0:
		return
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([world.rng_seed, "captains", assault])
	var first := rules.hard_guaranteed if hard(director) else 0
	var later := 0
	if hard(director):
		if dice.randi_range(0, 99) < rules.hard_extra_chance_percent:
			later = rules.hard_extra
	elif dice.randi_range(0, 99) < rules.chance_percent:
		first = 1
	var kinds := faction_captains(world)
	var last_wave := 0 if director.endless else maxi(0, director.wave_count - 1)
	for i in first + later:
		director.captain_kinds.append(kinds[dice.randi_range(0, kinds.size() - 1)])
		# The guaranteed captains are there from the start; the extra ones come with the
		# second wave (or the first, when there is only one).
		director.captain_waves.append(0 if i < first or director.endless else mini(1, last_wave))


## Whether [param director] fights at the hard difficulty (oathbound).
static func hard(director: AssaultDirector) -> bool:
	return director.difficulty >= AssaultDirector.Difficulty.OATHBOUND


## Hires the captains planned for the wave [param director] is sending, each with his escort,
## while [param limit] (the wave's gold) covers both; the rest of the wave shrinks to match.
static func deploy(world: SimWorld, director: AssaultDirector, lane: int, limit: int) -> void:
	plan(world, director)
	var wave := 0 if director.endless else director.waves
	var faction := faction_row(world)
	var escort_kind := StringName(str(faction["retinue"]))
	var look := faction_look(world)
	for index in director.captain_kinds.size():
		if director.captain_waves[index] != wave:
			continue
		var kind := director.captain_kinds[index]
		var price := world.db.get_unit(kind).cost_gold + world.db.get_unit(escort_kind).cost_gold
		if director.spent + price > limit:
			continue  # the wave's gold does not stretch to him
		var offset := 18.0 * float(index % 3)
		var guard := director.hire(world, escort_kind, lane, limit, 205.0 + offset)
		var captain := director.hire(world, kind, lane, limit, 255.0 + offset)
		if captain == null or guard == null:
			continue
		captain.escort_id = guard.id
		captain.look = look
		guard.look = look
		var notice: String = NOTICES.get(kind, "An enemy captain takes the field")
		AssaultDirector.announce(world, notice)


## The captain kinds the attacking faction fields (factions.json "captains").
static func faction_captains(world: SimWorld) -> Array[StringName]:
	var kinds: Array[StringName] = []
	for kind: Variant in faction_row(world)["captains"]:
		kinds.append(StringName(str(kind)))
	return kinds


static func faction_row(world: SimWorld) -> Dictionary:
	if world.front != null:
		return world.front.faction
	return world.db.factions.factions["barons"]


## Index of the attacking faction (FactionCatalog.IDS): which of the five looks a captain wears.
static func faction_look(world: SimWorld) -> int:
	var row := faction_row(world)
	for index in FactionCatalog.IDS.size():
		if world.db.factions.factions[FactionCatalog.IDS[index]] == row:
			return index
	return 0


## Drill and shield captains walk behind their escort until it reaches the fight; war captains
## lead. True when the captain's move this tick is decided here.
static func escort(world: SimWorld, squad: SimSquad) -> bool:
	if squad.escort_id < 0 or squad.def.has_tag(&"warcry"):
		return false
	var guard := world.get_squad(squad.escort_id)
	if guard == null or guard.routed or guard.wall_section >= 0 or TargetChoice.in_melee(guard):
		return false
	var wall := world.siege.fortress if world.siege != null else null
	var behind := Vector2.RIGHT if wall == null or wall.side(guard.anchor) >= 0.0 else Vector2.LEFT
	var point := guard.anchor + behind * world.db.rules.captains.escort_gap
	if squad.anchor.distance_to(point) <= squad.def.radius:
		return false
	SquadAI.move_for_siege(world, squad, point, squad.def.radius)
	return true


## Resolve a captain squad lends to allies within morale support range.
static func support(world: SimWorld, def: UnitDef) -> int:
	return world.db.rules.captains.support if def.has_tag(&"captain") else 0


## The enemy the nearest friendly drill captain within command range fights (-1: none).
static func focus(world: SimWorld, squad: SimSquad) -> int:
	if squad.def.has_tag(&"captain"):
		return -1
	if world.captain_squads.is_empty():
		return -1
	var reach := world.db.rules.captains.command_range
	var best := -1
	var best_distance := reach * reach
	for other in world.captain_squads:
		if other.team != squad.team or other.routed or not other.def.has_tag(&"drill"):
			continue
		var distance := other.anchor.distance_squared_to(squad.anchor)
		if distance <= best_distance and other.target_squad_id >= 0:
			best = other.target_squad_id
			best_distance = distance
	return best


## A squad of [param broken]'s side just broke: a war captain near it with his cry ready takes
## shock off the squads around him.
static func war_cry(world: SimWorld, broken: SimSquad) -> void:
	var rules := world.db.rules.captains
	var reach_sq := rules.command_range * rules.command_range
	for captain in world.squads:
		if (
			captain.team != broken.team
			or captain.routed
			or not captain.def.has_tag(&"warcry")
			or captain.ability_ready > world.tick
			or captain.anchor.distance_squared_to(broken.anchor) > reach_sq
		):
			continue
		captain.ability_ready = world.tick + rules.cry_cooldown_ticks
		for other in world.squads:
			if other.team == captain.team and not other.routed:
				if other.anchor.distance_squared_to(captain.anchor) <= reach_sq:
					other.shock = maxi(0, other.shock - rules.cry_shock)
		world.report("Captain: war cry of team %d" % captain.team)
		return


## Whether a routed squad of the attackers that has used [param base] rallies may still rally:
## a shield captain stands near it and lends it rules.captains.bulwark_rallies more.
static func bulwark_near(world: SimWorld, squad: SimSquad, point: Vector2, base: int = 0) -> bool:
	var rules := world.db.rules.captains
	if squad.rallies >= base + rules.bulwark_rallies:
		return false
	var reach_sq := rules.command_range * rules.command_range
	for other in world.squads:
		if other.team == squad.team and not other.routed and other.def.has_tag(&"bulwark"):
			if other.anchor.distance_squared_to(point) <= reach_sq:
				return true
	return false


## Another living captain of [param squad]'s side near it (chain of command), not [param fallen].
static func other_captain_near(world: SimWorld, squad: SimSquad, fallen: SimUnit) -> bool:
	var reach_sq := world.db.rules.captains.command_range ** 2
	for other in world.squads:
		if other.team != squad.team or other.routed or other.id == fallen.squad_id:
			continue
		if (
			other.def.has_tag(&"captain")
			and other.anchor.distance_squared_to(squad.anchor) <= reach_sq
		):
			return true
	return false
