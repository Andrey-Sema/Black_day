class_name StoryGarrisonResponse
extends RefCounted
## Ground reserves of the expedition's AI-held keep. They respond to enemies physically
## present in the courtyard, not to a click, the player's orders or invisible troops outside.

var _near: Array[SimSquad] = []
var _responders: Array[SimSquad] = []


func update(world: SimWorld) -> void:
	if world.assault_player.director != null:
		world.assault_player.director.update(world)
	var rules := world.db.rules.camp
	if world.tick % rules.infirmary_ticks != 0:
		return
	var siege := world.siege
	var keep := siege.keep.point
	var court := siege.fortress.courtyard_bounds()
	var radius := float(rules.field_defense_radius)
	var distance := radius * radius
	_near.clear()
	world.squad_grid.query(keep, radius, _near)
	var intruder: SimSquad
	for squad in _near:
		if squad.team != 1 or not _grounded(squad, court):
			continue
		var square := keep.distance_squared_to(squad.anchor)
		if (
			square < distance
			or (intruder != null and square == distance and squad.id < intruder.id)
		):
			distance = square
			intruder = squad
	if intruder == null:
		return
	_responders.clear()
	for squad in _near:
		if (
			squad.team == 0
			and _grounded(squad, court)
			and not squad.def.is_ranged()
			and squad.order == SimSquad.Order.NONE
			and not siege.tasks.has(squad.id)
			and keep.distance_squared_to(squad.anchor) <= radius * radius
			and not keep.is_equal_approx(squad.anchor)
		):
			_responders.append(squad)
	_responders.sort_custom(
		func(left: SimSquad, right: SimSquad) -> bool:
			var a := intruder.anchor.distance_squared_to(left.anchor)
			var b := intruder.anchor.distance_squared_to(right.anchor)
			return a < b or (a == b and left.id < right.id)
	)
	var intercept := keep.lerp(intruder.anchor, 0.55)
	for i in mini(rules.field_defense_squads, _responders.size()):
		var squad := _responders[i]
		var at := intercept + Vector2(0.0, (i - 1.5) * squad.def.radius * 2.0)
		at = at.clamp(
			court.position + Vector2.ONE * squad.def.radius,
			court.end - Vector2.ONE * squad.def.radius
		)
		var facing := at.direction_to(intruder.anchor)
		if facing.is_zero_approx():
			facing = Vector2.RIGHT
		squad.issue(SquadOrder.new(SimSquad.Order.ATTACK_MOVE, at, facing), false)


static func _grounded(squad: SimSquad, court: Rect2) -> bool:
	return (
		squad.is_alive()
		and not squad.routed
		and not squad.def.flyer
		and squad.wall_section < 0
		and court.has_point(squad.anchor)
		and (not squad.def.has_tag(&"civilian"))
	)
