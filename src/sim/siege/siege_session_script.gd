extends RefCounted
## Sends a battle written out by the campaign's author (ScriptedBattle) to the C++ owner
## (NativeSiegeSession::battle_script, battle_script.cpp), once at tick 0, after the castle's
## events: the two kinds only it brings (the residents and the general), the way out and the
## columns by the clock.

const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")


## The first native snapshot checks actors and walls, not the written rules that will
## run later. Equal seeds and initial pieces cannot prove an equal objective.
static func matches(owner: SimWorld, presentation: SimWorld) -> bool:
	if presentation == null:
		return true
	if owner.siege == null or presentation.siege == null:
		return false
	var left := owner.siege.scripted
	var right := presentation.siege.scripted
	if left == null or right == null:
		return left == right
	if owner.commander == null or presentation.commander == null:
		return false
	return (
		_terms(owner) == _terms(presentation)
		and _opening(owner.opening) == _opening(presentation.opening)
	)


static func _terms(world: SimWorld) -> Array:
	var script := world.siege.scripted
	return [
		world.siege.assault_end,
		world.commander.wave_gap_ticks,
		world.commander.purse_hidden,
		script.marches,
		script.goal,
		script.exit_tick,
		script.exit_point,
		script.exit_radius,
		script.share,
		script.grace_ticks,
		script.crowd,
		script.residents,
		script.cargo,
		script.patience_ticks,
		script.exact_plan,
		script.plan_prices,
		script.plan_tiers,
	]


static func _opening(opening: StoryOpening) -> Array:
	if opening == null:
		return []
	return [
		opening.kind,
		opening.point,
		opening.goal,
		opening.radius,
		opening.speed,
		opening.distance,
		opening.deadline,
		opening.needed,
		opening.reserve_count,
	]


static func configure(
	session: SiegeSession, source: SimWorld, templates: SimWorld, tables: Array
) -> bool:
	var script := source.siege.scripted
	if script == null:
		return true
	if not session._native.has_method(&"battle_script"):
		return false
	var kinds: Array[StringName] = [ScriptedBattle.RESIDENT, ScriptedBattle.GENERAL]
	var defs := PackedFloat64Array()
	var voices := PackedFloat64Array()
	var row := 0
	for team in kinds.size():
		var shape := templates.spawn_squad(
			kinds[team], team, templates.bounds.get_center(), Vector2.LEFT, 1
		)
		if shape == null or shape.members.is_empty():
			return false
		var stats := SiegeSession._definition(shape, source.db)
		if stats.is_empty():
			return false
		row = stats.size()
		defs.append_array(stats)
		voices.append_array(PackedFloat64Array(Raid._voice(source, shape)))
	var general := source.db.get_unit(ScriptedBattle.GENERAL)
	var court := source.siege.fortress.yard
	var clear := CampaignDeployment.muster_clearance(source)
	var muster := CampaignDeployment.well_muster(source, 0)
	var data := PackedFloat64Array(
		[
			script.exit_tick,
			script.exit_point.x,
			script.exit_point.y,
			script.exit_radius,
			script.share,
			script.grace_ticks,
			script.crowd,
			script.residents,
			muster.x,
			muster.y,
			court.position.x,
			court.position.y,
			court.size.x,
			court.size.y,
			clear.position.x,
			clear.position.y,
			clear.size.x,
			clear.size.y,
			SideStats.enemy_soldier_pace(source),
			general.morale,
			script.marches.size(),
			script.goal,
			script.patience_ticks
		]
	)
	data.append_array(voices)
	var troops := Director._troops(source)
	for march: Array in script.marches:
		var kind: StringName = march[2]
		var index := troops.find(kind)
		if kind in ScriptedBattle.ENGINES:
			index = -1 - ScriptedBattle.ENGINES.find(kind)
		elif index < 0:
			return false
		data.append_array(PackedFloat64Array([march[0], march[1], index, march[3]]))
	if not script.exact_plan.is_empty():
		data.append_array(
			PackedFloat64Array(
				[1, script.gold, script.exact_plan.min_tier, script.exact_plan.max_tier]
			)
		)
		for i in script.marches.size():
			data.append_array(PackedFloat64Array([script.plan_prices[i], script.plan_tiers[i]]))
	var known: PackedFloat64Array = tables[0]
	var first := maxi(known.size() / maxi(1, row), session._types.size())
	if not session._native.call(&"battle_script", session._generation, defs, data):
		return false
	while session._types.size() < first:
		session._types.append(&"")
	session._types.append_array(kinds)
	return true


## Whether [param kind] of [param team] joined by the script: people of the castle.
static func resident(world: SimWorld, kind: StringName, team: int) -> bool:
	return world.siege.scripted != null and team == 0 and kind == ScriptedBattle.RESIDENT
