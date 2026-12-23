class_name RaidHireCommand
extends SimCommand
## Night raid reinforcements: the player hires a squad during the raid (at most
## BattleSupplies.raid_room, rules economy.raid_hires). In current fortress replays it musters
## by the well.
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
	if world.castle_balance and not world.db.get_unit(profile).is_player_offer():
		return "This squad is unavailable."
	var capped := HolyOrders.field_refusal(world, 0, profile)
	if not capped.is_empty():
		return capped
	return _validate_offer(world.db.get_unit(profile), supplies)


func _validate_offer(def: UnitDef, supplies: BattleSupplies) -> String:
	if def.has_tag(&"mercenary"):
		return "mercenaries are hired at their camp in the morning"
	var quoted := supplies.raid_price(profile)
	if quoted < 0:
		return "This squad is unavailable."
	if price != quoted:
		return "invalid raid hire price"
	if quoted > supplies.starting_gold - supplies.raid_spent():
		return "not enough gold"
	return ""


func apply(world: SimWorld) -> void:
	if not validate(world).is_empty():
		return  # the second of two hires sent in the same tick
	var supplies := world.supplies
	var keep_clear := Rect2()
	if supplies.well_mustering and world.siege.fortress.ring != null:
		keep_clear = CampaignDeployment.muster_clearance(world)
	var muster := DefenderGround.muster(
		world, world.db.get_unit(profile), muster_point(world), keep_clear
	)
	if not muster.is_finite():
		world.siege.message("No free ground for another squad.")
		return
	var squad := world.spawn_squad(profile, 0, muster, Vector2.RIGHT)
	BattleSupplies.drill_garrison(world, squad)
	supplies.record_raid_hire(squad, price)
	world.report("Raid: hired %s for %d gold" % [profile, price])


## Around the courtyard well, with the old gate lane preserved for saved legacy replays.
static func muster_point(world: SimWorld) -> Vector2:
	return muster_at(world, world.supplies.raid_squads.size())


## Where the raid's [param hired]-th hire (from 0) gathers.
static func muster_at(world: SimWorld, hired: int) -> Vector2:
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	if world.supplies.well_mustering and wall.ring != null:
		return CampaignDeployment.well_muster(world, hired)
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
