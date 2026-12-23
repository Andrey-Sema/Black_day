extends RefCounted
## The infantry kept behind the walls, for the tool defender. It used to muster the whole
## reserve at the breach under the most pressure, in retreat (so without fighting on the way),
## and to attack from there: a hundred pikemen ran out through the northern gap after its
## column while the men who had climbed the eastern wall took an empty keep
## (docs/ACT1_CPP.md). Now each squad attacks straight from where it stands, the enemy nearest
## the keep is met first and by enough men only, and whoever chased outside is called back.


## The next order of the reserve, null when nobody is needed. [param ready] says whether a
## squad may take an order now.
static func order(w: SimWorld, ready: Callable) -> SimCommand:
	var wall := w.siege.fortress
	var court := wall.courtyard_bounds()
	var intruders := _intruders(w, court)
	if intruders.is_empty():
		return null
	var rules := w.db.rules.act1_bot
	for squad in w.allied_squads(0):
		if _reserve(squad) and not court.has_point(squad.anchor) and ready.call(squad):
			var home := _within(court, squad, w.siege.keep.point)
			if squad.order != SimSquad.Order.MOVE:
				return MoveCommand.create(w.tick + 1, PackedInt32Array([squad.id]), home)
	var near := rules.intruder_radius * (wall.segments[0].band.y - wall.segments[0].band.x)
	for intruder in intruders:
		var needed := _strength(intruders, intruder.anchor, near) * rules.reserve_answer_percent
		if _answering(w, court, intruder.anchor, near) * 100 >= needed:
			continue
		var best: SimSquad
		for squad in w.allied_squads(0):
			if (
				_reserve(squad)
				and squad.order == SimSquad.Order.NONE
				and court.has_point(squad.anchor)
				and squad.anchor.distance_to(intruder.anchor) > near
				and squad.members.size() * 100 >= squad.initial_members * rules.minimum_fit_percent
				and ready.call(squad)
				and (
					best == null
					or (
						squad.anchor.distance_squared_to(intruder.anchor)
						< best.anchor.distance_squared_to(intruder.anchor)
					)
				)
			):
				best = squad
		if best != null:
			return AttackMoveCommand.create(
				w.tick + 1, PackedInt32Array([best.id]), _within(court, best, intruder.anchor)
			)
	return null


## Whether enemies fight in the courtyard: nobody climbs back to the walls until they are gone.
static func besieged(w: SimWorld) -> bool:
	return not _intruders(w, w.siege.fortress.courtyard_bounds()).is_empty()


## Enemies on foot in the courtyard, the nearest to the keep first.
static func _intruders(w: SimWorld, court: Rect2) -> Array[SimSquad]:
	var found: Array[SimSquad] = []
	for enemy in w.allied_squads(1):
		if (
			enemy.is_alive()
			and not enemy.routed
			and enemy.wall_section < 0
			and court.has_point(enemy.anchor)
		):
			found.append(enemy)
	var keep := w.siege.keep.point
	found.sort_custom(
		func(a: SimSquad, b: SimSquad) -> bool:
			var da := a.anchor.distance_squared_to(keep)
			var dbb := b.anchor.distance_squared_to(keep)
			return a.id < b.id if is_equal_approx(da, dbb) else da < dbb
	)
	return found


static func _reserve(squad: SimSquad) -> bool:
	return (
		squad.is_alive()
		and squad.wall_section < 0
		and not squad.def.is_ranged()
		and not squad.def.has_tag(&"hero")
	)


static func _strength(squads: Array[SimSquad], at: Vector2, near: float) -> int:
	var men := 0
	for squad in squads:
		if squad.anchor.distance_to(at) <= near:
			men += squad.members.size()
	return men


## Reserve men already there or on their way.
static func _answering(w: SimWorld, court: Rect2, at: Vector2, near: float) -> int:
	var men := 0
	for squad in w.allied_squads(0):
		if not _reserve(squad) or squad.routed or not court.has_point(squad.anchor):
			continue
		var goal := squad.anchor
		if squad.order == SimSquad.Order.ATTACK_MOVE:
			goal = squad.order_point
		if goal.distance_to(at) <= near:
			men += squad.members.size()
	return men


static func _within(court: Rect2, squad: SimSquad, point: Vector2) -> Vector2:
	var safe := court.grow(-squad.def.radius * 2.0)
	return point.clamp(safe.position, safe.end).round()
