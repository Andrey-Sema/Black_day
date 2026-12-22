class_name ExpeditionEngineStage
extends RefCounted
## Exact starting sites for the four expedition kit engines, not orders or extra machines.
## Stable kit order preserves the machine IDs used by replay and native publications.

const KEY := "expedition_engine_stage"
const REFUSED := "The formation does not fit in your expedition camp."
const READY := "Formation staged: %d squads and %d siege engines."
## The camp already reserves this footprint for a parked engine when placing its works.
const PAD_MARGIN := FieldWorks.DETOUR_MARGIN


static func write(sites: PackedVector2Array) -> Array:
	var rows: Array = []
	for point in sites:
		rows.append([point.x, point.y])
	return rows


static func read(
	raw: Variant, wall: SiegeFortress, paid: Dictionary, inherited: Dictionary
) -> PackedVector2Array:
	if not raw is Array or (raw as Array).size() != StoryAssault.KIT.size():
		return PackedVector2Array()
	var sites := PackedVector2Array()
	for row: Variant in raw as Array:
		var point := SquadCommand.read_point(row)
		if not point.is_finite() or not StoryAssault.camp_area(wall).encloses(pad(point)):
			return PackedVector2Array()
		for previous in sites:
			if pad(previous).intersects(pad(point)):
				return PackedVector2Array()
		sites.append(point)
	for works: Dictionary in [paid, inherited]:
		for row: Variant in works.values():
			var point := SquadCommand.read_point(row)
			if not point.is_finite() or reserved(sites, StoryFieldCamp.footprint(point)):
				return PackedVector2Array()
	return sites


static func pad(point: Vector2) -> Rect2:
	return StoryFieldCamp.footprint(point).grow(PAD_MARGIN)


static func reserved(sites: PackedVector2Array, occupied: Rect2) -> bool:
	for point in sites:
		if pad(point).intersects(occupied):
			return true
	return false


static func ground_clear(world: SimWorld, sites: PackedVector2Array) -> bool:
	var walls := world.siege.works.solids()
	for point in sites:
		var area := pad(point)
		for solid: Rect2 in walls:
			if solid.intersects(area):
				return false
		if world.water != null:
			for bank in world.water.areas:
				if bank.intersects(area, true):
					return false
		for machine in world.siege.machines:
			if machine.active() and StoryFieldCamp.footprint(machine.pos).intersects(area):
				return false
	return true


## Simulate neither a tick nor a purchase. Rebuild the exact deterministic morning
## setup on a scratch world to check actual muster, before changing any roster post.
static func prepare(state: CampaignState, db: GameDB, raw: Variant) -> Dictionary:
	if not state.story_assault or state.phase != CampaignState.Phase.MORNING:
		return {}
	if not raw is Dictionary or not (raw as Dictionary).get("posts") is Dictionary:
		return {}
	var request := raw as Dictionary
	var front: Dictionary = state.expedition_front.get("camp", {})
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var sites := read(
		request.get("engines"), wall, ExpeditionPlan.write(state.expedition_works), front
	)
	if sites.is_empty():
		return {}
	var replay := CampaignBattle.scenario(state, db)
	var config: Dictionary = replay.setup["campaign"]
	config[KEY] = write(sites)
	var rows: Array[Dictionary] = config["roster"]
	var raw_posts: Dictionary = request["posts"]
	var posts := _apply_posts(rows, raw_posts, wall)
	if posts.size() != raw_posts.size():
		return {}
	var candidate := BattleSetup.from_replay(db, replay)
	if not _fits_roster(candidate, rows, posts):
		return {}
	state.expedition_stage = sites
	for entry in state.roster:
		var id := DataConvert.to_int(entry["id"])
		if posts.has(id):
			_post(entry, posts[id])
	return {"posts": PackedInt32Array(posts.keys()), "engines": sites.size()}


static func _apply_posts(
	rows: Array[Dictionary], raw: Dictionary, wall: SiegeFortress
) -> Dictionary[int, Vector2]:
	var posts: Dictionary[int, Vector2] = {}
	for entry in rows:
		var id := DataConvert.to_int(entry["id"])
		if not raw.has(str(id)):
			continue
		var point := SquadCommand.read_point(raw[str(id)])
		if point.is_finite() and StoryAssault.camp_area(wall).has_point(point):
			posts[id] = point
			_post(entry, point)
	return posts


static func _post(entry: Dictionary, point: Vector2) -> void:
	entry.erase(CampaignDeployment.WALL)
	entry.erase(CampaignDeployment.MODULES)
	entry.erase(CampaignDeployment.SEATS)
	entry[CampaignDeployment.SPOT] = [point.x, point.y]


static func _fits_roster(
	world: SimWorld, rows: Array[Dictionary], posts: Dictionary[int, Vector2]
) -> bool:
	if (
		world.supplies == null
		or world.supplies.officer_deployment_failed
		or not world.diagnostics.is_empty()
	):
		return false
	for entry in rows:
		var id := DataConvert.to_int(entry["id"])
		if not posts.has(id):
			continue
		var deployed: int = world.supplies.deployment.get(id, -1)
		var squad := world.get_squad(deployed)
		if squad == null or not squad.anchor.is_equal_approx(posts[id]):
			return false
	return true
