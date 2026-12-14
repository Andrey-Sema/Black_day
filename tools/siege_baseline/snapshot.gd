extends RefCounted
## Ordered raw rows, independent of rounded checksums and native-only dirty bits.
## Preserve the row and field names in every diagnostic file.
const FIELDS := {
	"unit":
	(
		"id pos target_id state hp cooldown_ticks z prev_pos velocity rampart_slot "
		+ "squad_id slot_index team max_hp withdrawing slow_until slow_factor "
		+ "cursed_until retarget_phase run_ticks still_ticks engaged_ticks push_carry "
		+ "push_later push_last shoved squeezing blocked_ticks blocked_gap flank_until "
		+ "flank_side grid_cell in_grid"
	),
	"squad":
	(
		"id anchor prev_anchor facing mode stance order order_point order_target_id "
		+ "target_squad_id resolve wall_section routed"
	),
	"projectile":
	(
		"id kind team source_id origin target arc_height origin_height target_height "
		+ "launch_tick arrive_tick crit_aim drill_percent drill_flat "
		+ "school_shot_percent school_kill_gold"
	),
	"event":
	(
		"source_id type source_team target_id from to amount ranged critical source_z "
		+ "target_z projectile_kind line plain priority wink"
	),
	"section":
	(
		"index band hp max_hp level dismantled tower_profile gate leaves_open "
		+ "grate_raised captured heat_until"
	),
	"wall": "id center across hp max_hp level",
	"world": "tick rng checksum",
}


static func capture(world: SimWorld) -> Dictionary:
	var units := []
	for u in world.units:
		units.append(
			[
				u.id,
				u.pos,
				u.target_id,
				u.state,
				u.hp,
				u.cooldown_ticks,
				u.z,
				u.prev_pos,
				u.velocity,
				u.rampart_slot,
				u.squad_id,
				u.slot_index,
				u.team,
				u.max_hp,
				u.withdrawing,
				u.slow_until,
				u.slow_factor,
				u.cursed_until,
				u.retarget_phase,
				u.run_ticks,
				u.still_ticks,
				u.engaged_ticks,
				u.push_carry,
				u.push_later,
				u.push_last,
				u.shoved,
				u.squeezing,
				u.blocked_ticks,
				u.blocked_gap,
				u.flank_until,
				u.flank_side,
				u.grid_cell,
				u.in_grid
			]
		)
	var squads := []
	for s in world.squads:
		squads.append(
			[
				s.id,
				s.anchor,
				s.prev_anchor,
				s.facing,
				s.mode,
				s.stance,
				s.order,
				s.order_point,
				s.order_target_id,
				s.target_squad_id,
				s.resolve,
				s.wall_section,
				s.routed
			]
		)
	var projectiles := []
	for p in world.projectiles.active:
		projectiles.append(
			[
				p.id,
				p.kind,
				p.team,
				p.source_id,
				p.origin,
				p.target,
				p.arc_height,
				p.origin_height,
				p.target_height,
				p.launch_tick,
				p.arrive_tick,
				p.crit_aim,
				p.drill_percent,
				p.drill_flat,
				p.school_shot_percent,
				p.school_kill_gold
			]
		)
	var events := []
	for e in world.events:
		events.append(
			[
				e.source_id,
				e.type,
				e.source_team,
				e.target_id,
				e.from,
				e.to,
				e.amount,
				e.ranged,
				e.critical,
				e.source_z,
				e.target_z,
				e.projectile_kind,
				e.line,
				e.plain,
				e.priority,
				e.wink
			]
		)
	var sections := []
	var walls := []
	if world.siege != null:
		for segment in world.siege.fortress.segments:
			sections.append(_section(segment))
		if world.siege.fortress.ring != null:
			for segment in world.siege.fortress.ring.pieces:
				sections.append(_section(segment))
		for wall in world.siege.works.walls:
			walls.append([wall.id, wall.center, wall.across, wall.hp, wall.max_hp, wall.level])
	return {
		"unit": units,
		"squad": squads,
		"projectile": projectiles,
		"event": events,
		"section": sections,
		"wall": walls,
		"world": [[world.tick, world.rng.state, world.checksum()]]
	}


static func _section(s: SiegeSegment) -> Array:
	return [
		s.index,
		s.band,
		s.hp,
		s.max_hp,
		s.level,
		s.dismantled,
		s.tower_profile,
		s.gate,
		s.leaves_open,
		s.grate_raised,
		s.captured,
		s.heat_until
	]


static func difference(a: Dictionary, b: Dictionary) -> Dictionary:
	if var_to_bytes(a) == var_to_bytes(b):
		return {}
	for group: String in FIELDS:
		var left: Array = a[group]
		var right: Array = b[group]
		var fields := str(FIELDS[group]).split(" ")
		for row in mini(left.size(), right.size()):
			var x: Array = left[row]
			var y: Array = right[row]
			for i in fields.size():
				if var_to_bytes(x[i]) != var_to_bytes(y[i]):
					return {
						"group": group,
						"row": row,
						"id": x[0],
						"field": fields[i],
						"before": var_to_bytes(x[i]).hex_encode(),
						"after": var_to_bytes(y[i]).hex_encode()
					}
		if left.size() != right.size():
			var extra: Array = (
				left[right.size()] if left.size() > right.size() else right[left.size()]
			)
			return {
				"group": group,
				"id": extra[0],
				"field": "row_count",
				"before": left.size(),
				"after": right.size()
			}
	return {"field": "unknown_raw_difference"}
