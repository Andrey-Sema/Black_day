extends RefCounted
## Night-raid reinforcements on the C++ owner (RaidHireCommand, the reinforcement panel).
## Sent once at tick 0, after the raid bootstrap: the campaign's offers with both prices,
## the purse and kits, the courtyard and well clearance, and the muster point of every hire.
## Each offer travels as a garrison-drilled definition (BattleSupplies.drill_garrison), so a
## hired squad fights as it would in the reference. The owner prices, lands and pays; the
## projection and the receipt rebuild the hire through SiegeSessionDay._slot.

## The king's relief (SiegeSessionRoyal, battle_royal.cpp): a join of these kinds is the
## relief, never a hire, so they are not offered on the owner.
const ROYAL: Array[StringName] = [&"guard_pike", &"winged_hussar"]


## Offers in a fixed order (by unit id), so a restored battle sends the same table. Only
## troop types the owner admits at bootstrap; any other offer stays unavailable on C++.
static func offers(w: SimWorld) -> Array[StringName]:
	var out: Array[StringName] = []
	if w.commander == null or not w.commander.raid or w.supplies == null:
		return out
	for id: StringName in w.db.units:
		var def := w.db.get_unit(id)
		if (
			id in SiegeSession.ADMITTED
			and id not in ROYAL
			and def.is_hireable()
			and not def.has_tag(&"mercenary")
			and (not w.castle_balance or def.is_player_offer())
			and w.supplies.raid_price(id) > 0
		):
			out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## Appends the offers to [param session]'s type table and records their quote indexes.
## A raid without room or offers sends nothing and needs nothing.
static func configure(
	session: SiegeSession, source: SimWorld, templates: SimWorld, tables: Array
) -> bool:
	var p := source.supplies
	var kinds := offers(source)
	if p == null or p.raid_room <= 0 or kinds.is_empty():
		return true
	var known: PackedFloat64Array = tables[0]
	var defs := PackedFloat64Array()
	var wall := source.siege.fortress
	var keep_clear := Rect2()
	if p.well_mustering and wall.ring != null:
		keep_clear = CampaignDeployment.well_footprint(source)
	var court := wall.courtyard_bounds()
	var data := PackedFloat64Array(
		[
			p.raid_room,
			p.starting_gold,
			p.raid_kits(),
			kinds.size(),
			court.position.x,
			court.position.y,
			court.size.x,
			court.size.y,
			keep_clear.position.x,
			keep_clear.position.y,
			keep_clear.size.x,
			keep_clear.size.y
		]
	)
	var row := 0
	var held := templates.supplies
	templates.supplies = p
	for kind in kinds:
		var shape := templates.spawn_squad(kind, 0, templates.bounds.get_center(), Vector2.RIGHT, 1)
		if shape == null or shape.members.is_empty():
			templates.supplies = held
			return false
		BattleSupplies.drill_garrison(templates, shape)
		var stats := SiegeSession._definition(shape, source.db)
		if stats.is_empty():
			templates.supplies = held
			return false
		row = stats.size()
		defs.append_array(stats)
		var d := shape.drill if shape.drill != null else SquadDrill.new()
		var prices: Array[int] = p.raid_quote(kind)
		data.append_array(
			PackedFloat64Array(
				(
					[
						prices[0],
						prices[1] if prices[1] > 0 and prices[1] <= prices[0] else -1,
						shape.def.morale,
						d.resolve,
						d.damage_percent,
						d.flat_damage,
						d.guard_percent,
						d.armor,
						d.aim_percent,
						d.crit,
						d.powder_save,
						d.school_crit,
						d.shot_percent,
						d.kill_gold,
						d.extra_reach,
						d.undead_ward,
						d.steady
					]
					+ _voice(source, shape)
				)
			)
		)
	templates.supplies = held
	for hired in p.raid_room:
		var at := RaidHireCommand.muster_at(source, hired)
		data.append_array(PackedFloat64Array([at.x, at.y]))
	var first := known.size() / row
	if session._types.size() > first:
		return false
	if not session._native.call(&"raid_hires", session._generation, defs, data):
		return false
	while session._types.size() < first:
		session._types.append(&"")
	for i in kinds.size():
		session._quotes[kinds[i]] = i
		session._types.append(kinds[i])
	return true


## The battle-talk archetype of a fresh hire (SiegeSessionTalk.encode): profile, rank,
## dread and stance; zeros when the battle has no talk.
static func _voice(source: SimWorld, shape: SimSquad) -> Array[float]:
	if source.talk == null:
		return [0.0, 0.0, 0.0, 0.0]
	var c := source.talk.catalog
	var p := c.profile_of(shape.def)
	var fear := (
		shape.def.has_tag(&"fear") or shape.def.has_tag(&"boss") or shape.def.has_tag(&"captain")
	)
	return [
		maxf(0.0, c.profiles.keys().find(p.id) if p != null else 0),
		TalkMood.rank_of(shape),
		1.0 if fear else 0.0,
		1.0 if shape.stance == SimSquad.Stance.HOLD_GROUND else 0.0
	]
