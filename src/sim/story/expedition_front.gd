class_name ExpeditionFront
extends RefCounted
## Dusk-to-dawn contract. The profile holds the siege front separately from its home fort.
## The next day has a new field train and treasury; masonry and paid survivors stay put.
const SUMMARY := "The keep held. Regroup for another assault."
const LAST := "Five days are over. The enemy still holds the keep."


static func withdraw(state: CampaignState, world: SimWorld) -> bool:
	state.powder = mini(state.powder_cap(), world.supplies.powder)
	state.mana = world.supplies.mana
	CampaignCasualties.update_after_battle(state, world)
	if state.day >= state.duration:
		state.phase = CampaignState.Phase.DEFEAT
		state.summary = LAST
		return true
	## The enemy director buys its own batteries; they are not player-owned ruins.
	var front := CampaignFort.snapshot(world.siege, false)
	if world.siege.ring_turrets != null:
		front[CampaignFort.CASTLE] = world.siege.ring_turrets.act_id
	front["keep_hp"] = world.siege.keep.hp
	front["rank"] = world.siege.keep.level
	front["policy"] = world.assault_player.director.policy
	var survivors: Array[Dictionary] = []
	for squad in world.allied_squads(0):
		# Temporary summons are not a second, free army at dawn.
		if not world.assault_player.director.enlisted.has(squad.id):
			continue
		var fit := 0
		for member in squad.members:
			fit += int(member.is_alive())
		if fit > 0 and not squad.routed:
			survivors.append({"kind": String(squad.def.id), "fit": fit})
	front["guards"] = survivors
	var camp := world.assault_player.field_camp
	var works: Dictionary[StringName, Vector2] = {}
	var health := {}
	for kind in StoryFieldCamp.BUILDINGS:
		if camp.at(kind).is_finite():
			works[kind] = camp.at(kind)
			health[String(kind)] = camp.entries[kind].hp
	front["camp"] = ExpeditionPlan.write(works)
	front["camp_hp"] = health
	state.expedition_front = front
	if not state.expedition_stage.is_empty():
		var wall := world.siege.fortress
		var inherited: Dictionary = front["camp"]
		state.expedition_stage = ExpeditionEngineStage.read(
			ExpeditionEngineStage.write(state.expedition_stage), wall, {}, inherited
		)
	state.phase = CampaignState.Phase.NIGHT
	state.advance()
	StoryAssault.fund(state, world.db)
	state.summary = SUMMARY
	return true


static func read(state: CampaignState, data: Dictionary, db: GameDB) -> bool:
	if data.has("expedition_front"):
		if not state.story_assault or not valid(data["expedition_front"], db, state.story_id):
			return false
		state.expedition_front = data["expedition_front"]
		if state.phase == CampaignState.Phase.MORNING:
			state.summary = SUMMARY
	if data.has("expedition_works"):
		if not state.story_assault or db.siege == null:
			return false
		var wall := SiegeFortress.new(db.siege, db.siege.march_field())
		var works: Variant = ExpeditionPlan.read(data["expedition_works"], wall)
		if works == null:
			return false
		state.expedition_works = works
		var inherited: Dictionary = state.expedition_front.get("camp", {})
		for key: String in inherited:
			if (
				state.expedition_works.has(StringName(key))
				or ExpeditionPlan._overlaps(
					state.expedition_works, SquadCommand.read_point(inherited[key])
				)
			):
				return false
	if data.has(ExpeditionEngineStage.KEY):
		if not state.story_assault or db.siege == null:
			return false
		var wall := SiegeFortress.new(db.siege, db.siege.march_field())
		var inherited: Dictionary = state.expedition_front.get("camp", {})
		state.expedition_stage = ExpeditionEngineStage.read(
			data[ExpeditionEngineStage.KEY],
			wall,
			ExpeditionPlan.write(state.expedition_works),
			inherited
		)
		if state.expedition_stage.is_empty():
			return false
	return true


static func valid(raw: Variant, db: GameDB, id: String) -> bool:
	if not raw is Dictionary:
		return false
	var data := raw as Dictionary
	var act := DataConvert.to_int(db.story.nodes[id]["act"])
	var rank := DataConvert.to_int(data.get("rank"), -1)
	if (
		rank not in [0, 1, 2]
		or DataConvert.to_int(data.get("policy"), -1) not in range(ExpeditionDirector.COUNT)
	):
		return false
	if (
		DataConvert.to_int(data.get("keep_hp"), -1) < 1
		or DataConvert.to_int(data["keep_hp"]) > SiegeKeep.capacity(db.siege, rank)
	):
		return false
	if (
		CampaignFort.field_for(db, data) != db.siege.march_field()
		or not CampaignCodec._valid_fort(data, db, DataConvert.to_int(data.get("warehouse")) > 0)
	):
		return false
	var guards: Variant = data.get("guards")
	if (
		not guards is Array
		or (guards as Array).size() > db.rules.director.story_garrison_squads[act - 1]
	):
		return false
	for item: Variant in guards as Array:
		if not item is Dictionary:
			return false
		var row := item as Dictionary
		var kind := StringName(str(row.get("kind")))
		var fit := DataConvert.to_int(row.get("fit"))
		if not db.has_unit(kind) or fit < 1 or fit > db.get_unit(kind).squad_size:
			return false
	var plan: Variant = ExpeditionPlan.read(
		data.get("camp"), SiegeFortress.new(db.siege, db.siege.march_field())
	)
	if plan == null or not data.get("camp_hp") is Dictionary:
		return false
	var health: Dictionary = data["camp_hp"]
	for key: StringName in plan as Dictionary:
		var hp := DataConvert.to_int(health.get(String(key)))
		if hp <= 0 or hp > db.rules.camp.building_hp:
			return false
	return health.size() == (plan as Dictionary).size()


static func restore_camp(world: SimWorld, data: Dictionary) -> void:
	if data.is_empty():
		return
	ExpeditionPlan.install(world, data["camp"])
	var camp := world.assault_player.field_camp
	var health: Dictionary = data["camp_hp"]
	for key in camp.entries:
		camp.inherited.append(key)
		camp.entries[key].hp = DataConvert.to_int(health[String(key)])
