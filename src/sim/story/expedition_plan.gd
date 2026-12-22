class_name ExpeditionPlan
extends RefCounted
## Morning construction is paid in the campaign ledger. This plan describes only the
## sites; at battle start the replay places them without touching the treasury again.


static func buy(state: CampaignState, world: SimWorld, kind: StringName, point: Vector2) -> String:
	if not state.story_assault or state.phase != CampaignState.Phase.MORNING:
		return "Build in the expedition camp during preparations."
	if world.assault_player == null:
		return "Build in the expedition camp during preparations."
	var camp := world.assault_player.field_camp
	var denial := camp.blocker(world, kind, point)
	if not denial.is_empty():
		return denial
	if state.expedition_works.has(kind):
		return "This camp building was already bought today."
	var price := camp.offers[kind]
	if price > state.gold:
		return "Not enough gold for this camp building."
	# UI requests from one frame see the same world. Reserve already accepted sites
	# before it is rebuilt so two queued orders cannot overlap.
	if (
		_overlaps(state.expedition_works, point)
		or ExpeditionEngineStage.reserved(state.expedition_stage, StoryFieldCamp.footprint(point))
	):
		return "The site is occupied."
	state.pay("build", price)
	state.expedition_works[kind] = point
	return ""


## An unstarted project can be moved for its original cost. Live works are never refunded.
static func refund(state: CampaignState, world: SimWorld, kind: StringName) -> String:
	if (
		not state.story_assault
		or state.phase != CampaignState.Phase.MORNING
		or world.assault_player == null
	):
		return "Only preparation works can be refunded."
	var price: int = world.assault_player.field_camp.offers.get(kind, 0)
	if price <= 0 or not state.expedition_works.erase(kind):
		return "There is no prepared work to refund."
	state.earn("demolish", price)
	return ""


static func write(plan: Dictionary[StringName, Vector2]) -> Dictionary:
	var data := {}
	for kind in StoryFieldCamp.BUILDINGS:
		if plan.has(kind):
			var point := plan[kind]
			data[String(kind)] = [point.x, point.y]
	return data


## Null on invalid data, including unknown keys, out-of-bounds and intersecting placements.
static func read(raw: Variant, wall: SiegeFortress) -> Variant:
	var plan: Dictionary[StringName, Vector2] = {}
	if not raw is Dictionary:
		return null
	var data := raw as Dictionary
	var zone := StoryAssault.camp_area(wall)
	for kind in StoryFieldCamp.BUILDINGS:
		var key := String(kind)
		if not data.has(key):
			continue
		var point := SquadCommand.read_point(data[key])
		if (
			not point.is_finite()
			or not zone.encloses(StoryFieldCamp.footprint(point))
			or _overlaps(plan, point)
		):
			return null
		plan[kind] = point
	return plan if plan.size() == data.size() else null


static func _overlaps(plan: Dictionary[StringName, Vector2], point: Vector2) -> bool:
	var pad := StoryFieldCamp.footprint(point).grow(FieldWorks.DETOUR_MARGIN)
	for built: Vector2 in plan.values():
		if pad.intersects(StoryFieldCamp.footprint(built)):
			return true
	return false


static func install(world: SimWorld, raw: Variant) -> void:
	if not raw is Dictionary or (raw as Dictionary).is_empty():
		return
	var plan: Variant = read(raw, world.siege.fortress)
	if plan == null:
		world.report("invalid expedition camp plan")
		return
	var sites: Dictionary[StringName, Vector2] = plan
	var camp := world.assault_player.field_camp
	for kind in StoryFieldCamp.BUILDINGS:
		if sites.has(kind) and camp.offers.has(kind):
			camp.place_prepaid(world, kind, sites[kind])
