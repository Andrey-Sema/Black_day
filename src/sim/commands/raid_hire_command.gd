class_name RaidHireCommand
extends SimCommand
## Night raid reinforcements: the player hires a squad during the raid (at most
## BattleSupplies.raid_room, rules economy.raid_hires). The squad musters behind the gate.
## The price is the campaign's (CampaignState.hire_price) and must fit in the gold the battle
## began with; the campaign pays it and enlists the squad when the raid is over
## (CampaignBattle.settle), so a replay needs nothing but this command.

var profile: StringName
var price: int


static func create(p_tick: int, kind: StringName, p_price: int) -> RaidHireCommand:
	var command := RaidHireCommand.new()
	command.tick = p_tick
	command.profile = kind
	command.price = p_price
	return command


func get_kind() -> String:
	return "raid_hire"


func validate(world: SimWorld) -> String:
	var supplies := world.supplies
	if world.commander == null or not world.commander.raid or world.siege == null:
		return "requires a night raid"
	if supplies == null or supplies.raid_squads.size() >= supplies.raid_room:
		return "no more squads tonight"
	if not world.db.has_unit(profile) or not world.db.get_unit(profile).is_hireable():
		return "unknown squad"
	if world.db.get_unit(profile).has_tag(&"mercenary"):
		return "mercenaries are hired at their camp in the morning"
	if price < 0 or price > supplies.starting_gold - supplies.raid_spent():
		return "not enough gold"
	return ""


func apply(world: SimWorld) -> void:
	if not validate(world).is_empty():
		return  # the second of two hires sent in the same tick
	var supplies := world.supplies
	var squad := world.spawn_squad(profile, 0, muster_point(world), Vector2.RIGHT)
	BattleSupplies.drill_garrison(world, squad)
	supplies.raid_squads.append(squad.id)
	supplies.raid_kinds.append(String(profile))
	supplies.raid_prices.append(price)
	world.report("Raid: hired %s for %d gold" % [profile, price])


## Behind the gate, a little apart for each squad hired tonight.
static func muster_point(world: SimWorld) -> Vector2:
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var hired := world.supplies.raid_squads.size()
	var side := float(hired % 2 * 2 - 1) * 75.0
	return world.clamp_to_field(wall.face(gate, 0, 170.0) + Vector2(0.0, side))


func to_dict() -> Dictionary:
	return {"type": get_kind(), "tick": tick, "profile": String(profile), "price": price}


static func from_dict(data: Dictionary) -> RaidHireCommand:
	return create(
		SquadCommand.read_int(data.get("tick"), 0),
		StringName(str(data.get("profile", ""))),
		SquadCommand.read_int(data.get("price"), 0)
	)
