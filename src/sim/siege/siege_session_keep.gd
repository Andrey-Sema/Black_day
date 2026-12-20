extends RefCounted
## The cold-start data of the real campaign keep, before either simulation takes a tick.


static func _swords(world: SimWorld) -> SimSquad:
	var keep := world.siege.keep
	if keep.level != 2:
		return null
	var wall := world.siege.fortress
	var point := wall.face(wall.segments[wall.gate_index], 0, 70.0)
	var squad := world.get_squad(2)
	return (
		squad
		if (
			squad != null
			and squad.team == 0
			and squad.def.id == &"swordsman"
			and squad.anchor == world.clamp_to_field(point)
			and squad.facing == Vector2.RIGHT
			and squad.members.size() == squad.def.squad_size
			and squad.stance == SimSquad.Stance.HOLD_GROUND
			and squad.mode == SimSquad.Mode.HOLD
		)
		else null
	)


static func _guard(world: SimWorld) -> SimSquad:
	var keep := world.siege.keep
	var squad := world.get_squad(1)
	return (
		squad
		if (
			keep.defense != null
			and squad != null
			and squad.team == 0
			and squad.autonomous_guard
			and squad.def.id == KeepDefense.GUARD
			and squad.anchor == keep.defense.guard_post
			and squad.facing == Vector2.DOWN
			and squad.members.size() == squad.def.squad_size
			and squad.stance == SimSquad.Stance.DEFENSIVE
			and squad.mode == SimSquad.Mode.HOLD
		)
		else null
	)


## Only the stock campaign garrison may start in its authored HOLD state.
static func role(world: SimWorld, squad: SimSquad) -> int:
	if world.siege.keep.level < 1 or world.siege.keep.defense == null:
		return 0
	if squad.id == 1 and squad == _guard(world):
		return 1
	if squad.id == 2 and squad == _swords(world):
		return 2
	return 0


static func fits(world: SimWorld) -> bool:
	var keep := world.siege.keep
	if keep.level == 0:
		return keep.defense == null and world.siege.castle_events == null
	var events := world.siege.castle_events
	if keep.level not in [1, 2] or _guard(world) == null:
		return false
	if keep.level == 1 and events != null:
		return false
	if (
		keep.level == 2
		and (
			events == null
			or _swords(world) == null
			or events.corruption_gold != 0
			or events._roll_start != 0
			or events._pending_cavalry != 0
			or events._guard_next != 0
			or events._guard_target.is_finite()
			or not events.cavalry_ids.is_empty()
		)
	):
		return false
	return (
		world.assault_player == null
		and keep.hp > 0
		and keep.max_hp >= SiegeKeep.capacity(world.db.siege, keep.level)
		and keep.defense._ready == PackedInt32Array([0, 0])
	)


## The emitter is not a squad in the live army. A template exists only to make
## its raw archer definition available to the owner's normal projectile code.
static func encode(world: SimWorld, templates: SimWorld, roster: Array) -> PackedFloat64Array:
	var keep := world.siege.keep
	if keep.level == 0:
		return PackedFloat64Array([0])
	if not fits(world):
		return PackedFloat64Array()
	var soldier := templates.spawn_squad(
		KeepDefense.SHOOTER, 0, templates.bounds.get_center(), Vector2.RIGHT, 1
	)
	var archer := world.db.get_unit(KeepDefense.SHOOTER)
	if soldier == null or archer == null or soldier.members.is_empty():
		return PackedFloat64Array()
	soldier.def = archer
	soldier.members[0].def = archer
	soldier.members[0].max_hp = archer.max_hp
	soldier.members[0].hp = archer.max_hp
	var stats := SiegeSession._definition(soldier, world.db)
	if stats.is_empty():
		return PackedFloat64Array()
	var index := templates.squads.size() - 1
	var defs: PackedFloat64Array = roster[0]
	defs.append_array(stats)
	roster[0] = defs
	var guard := _guard(world)
	var swords := _swords(world)
	var packed := PackedFloat64Array(
		[
			keep.level,
			guard.id,
			swords.id if swords != null else 0,
			index,
			roundi(world.db.siege.number("keep_arrows_per_tower")),
			SquadAI.RETARGET_PERIOD,
			KeepDefense.TOWER_X,
			KeepDefense.TOWER_Z,
			world.db.siege.number("keep_guard_range"),
			keep.defense.guard_post.x,
			keep.defense.guard_post.y,
		]
	)
	if keep.level == 2 and not _encode_events(world, templates, roster, packed):
		return PackedFloat64Array()
	return packed


static func _encode_events(
	world: SimWorld, templates: SimWorld, roster: Array, packed: PackedFloat64Array
) -> bool:
	var events := world.siege.castle_events
	var row := events.record
	var rules := world.db.rules.events
	var well := CampaignDeployment.well_footprint(world)
	packed.append_array(
		PackedFloat64Array(
			[
				events.day,
				events.room,
				row.cavalry_day,
				row.gold_day,
				int(row.guard_used),
				rules.vassal_period_ticks,
				rules.vassal_chance,
				rules.vassal_march_speed,
				rules.vassal_spacing_ticks,
				rules.corruption_period_ticks,
				rules.corruption_chance,
				rules.corruption_gold_min,
				rules.corruption_gold_max,
				maxi(0, world.supplies.costs.gold_limit - world.supplies.starting_gold),
				rules.guard_lost_walls,
				rules.guard_hit_towers,
				45.0,
				55.0,
				42.0,
				well.position.x,
				well.position.y,
				well.size.x,
				well.size.y
			]
		)
	)
	for i in CastleSiegeEvents.CAVALRY_COUNT:
		var at := CampaignDeployment.well_muster(world, i)
		packed.append_array(PackedFloat64Array([at.x, at.y]))
	var route := events._route(world)
	packed.append(route.size())
	for at in route:
		packed.append_array(PackedFloat64Array([at.x, at.y]))
	for list: PackedInt32Array in [row.breaches, row.hit_towers]:
		packed.append(list.size())
		for value in list:
			packed.append(value)
	for kind: StringName in [CastleSiegeEvents.CAVALRY] + CastleSiegeEvents.GUARD:
		var unit := templates.spawn_squad(kind, 0, templates.bounds.get_center(), Vector2.RIGHT)
		if unit == null:
			return false
		BattleSupplies.drill_garrison(world, unit)
		var stats := SiegeSession._definition(unit, world.db)
		if stats.is_empty():
			return false
		var defs: PackedFloat64Array = roster[0]
		defs.append_array(stats)
		roster[0] = defs
		var d := unit.drill if unit.drill != null else SquadDrill.new()
		packed.append_array(
			PackedFloat64Array(
				[
					templates.squads.size() - 1,
					unit.def.morale,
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
					d.undead_ward
				]
			)
		)
	return true


static func _bits(value: float) -> int:
	var buffer := PackedByteArray()
	buffer.resize(8)
	buffer.encode_double(0, value)
	return buffer.decode_s64(0)


static func event_state(world: SimWorld) -> PackedInt64Array:
	var e := world.siege.castle_events
	if e == null:
		return PackedInt64Array()
	var out := PackedInt64Array(
		[
			e.day,
			e.record.cavalry_day,
			e.record.gold_day,
			int(e.record.guard_used),
			e.corruption_gold,
			e._roll_start,
			e._pending_cavalry,
			e._guard_next,
			int(e._guard_target.is_finite())
		]
	)
	if e._guard_target.is_finite():
		out.append_array(PackedInt64Array([_bits(e._guard_target.x), _bits(e._guard_target.y)]))
	for list: PackedInt32Array in [
		e.record.breaches, e.record.hit_towers, e.cavalry_ids, e.native_guard_ids
	]:
		out.append(list.size())
		for value in list:
			out.append(value)
	return out


## Checked receipt/frame details. This function does not spawn or simulate combat.
static func read_events(world: SimWorld, packet: Variant) -> Dictionary:
	if world.siege.castle_events == null:
		return {"new": {}} if packet == null else {}
	if not packet is PackedInt64Array:
		return {}
	var data: PackedInt64Array = packet
	var e := world.siege.castle_events
	if (
		data.size() < 13
		or data[0] != e.day
		or data[1] not in range(e.day + 1)
		or data[2] not in range(e.day + 1)
		or data[3] not in [0, 1]
		or data[4] < 0
		or data[4] > world.db.rules.events.corruption_gold_max
		or data[5] < 0
		or data[6] not in [0, 1, 2]
		or data[7] not in [0, 1, 2]
		or data[8] not in [0, 1]
	):
		return {}
	var at := 9
	var target := Vector2.INF
	if data[8]:
		if data.size() < at + 6:
			return {}
		var buffer := PackedByteArray()
		buffer.resize(16)
		buffer.encode_s64(0, data[at])
		buffer.encode_s64(8, data[at + 1])
		target = Vector2(buffer.decode_double(0), buffer.decode_double(8))
		if not target.is_finite() or not world.bounds.has_point(target):
			return {}
		at += 2
	var lists: Array[PackedInt32Array] = []
	var joined: Dictionary[int, StringName] = {}
	var lower := [0, -10000, 1, 1]
	var upper := [512, 30000, 10000, 10000]
	var cap := [128, 128, 2, 2]
	for list_index in 4:
		if at >= data.size():
			return {}
		var count := data[at]
		at += 1
		if count < 0 or count > cap[list_index] or at + count > data.size():
			return {}
		var list := PackedInt32Array()
		for i in count:
			var id := data[at]
			at += 1
			if id < lower[list_index] or id > upper[list_index] or id in list:
				return {}
			if list_index >= 2:
				if joined.has(id) or (not list.is_empty() and id <= list[-1]):
					return {}
				joined[id] = (
					CastleSiegeEvents.CAVALRY if list_index == 2 else CastleSiegeEvents.GUARD[i]
				)
			list.append(id)
		lists.append(list)
	if (
		at != data.size()
		or lists[2].size() + data[6] > 2
		or lists[3].size() + data[7] > 2
		or (data[7] > 0 and not data[3])
		or (data[5] > 0 and data[0] != data[1])
	):
		return {}
	return {"new": joined, "state": data, "target": target, "lists": lists}


static func apply_events(world: SimWorld, parsed: Dictionary, announce: bool = false) -> void:
	var e := world.siege.castle_events
	if e == null:
		return
	var row: PackedInt64Array = parsed.state
	var lists: Array[PackedInt32Array] = parsed.lists
	if announce:
		if e._roll_start == 0 and row[5] > 0:
			world.siege.message("Vassal's Loyalty: two cavalry squads ride for the north gate")
		if e._pending_cavalry > 0 and row[6] == 0:
			world.siege.message("Vassal's cavalry assembled at the well")
		if row[4] > e.corruption_gold:
			world.siege.message("Corrupt official exposed: +%d gold", [row[4]])
		if row[3] and not e.record.guard_used:
			world.siege.message("Ferdinand's Guard: reinforcements are rushing to the breach!")
	e.record.cavalry_day = row[1]
	e.record.gold_day = row[2]
	e.record.guard_used = bool(row[3])
	world.supplies.starting_gold += row[4] - e.corruption_gold
	if row[5] > 0:
		world.supplies.raid_room = mini(
			world.supplies.raid_room, e.room - CastleSiegeEvents.CAVALRY_COUNT
		)
	e.corruption_gold = row[4]
	e._roll_start = row[5]
	e._pending_cavalry = row[6]
	e._guard_next = row[7]
	e._guard_target = parsed.target
	e.record.breaches = lists[0]
	e.record.hit_towers = lists[1]
	e.cavalry_ids = lists[2]
	e.native_guard_ids = lists[3]


static func record(world: SimWorld, out: PackedInt64Array) -> void:
	var keep := world.siege.keep
	if keep.defense != null:
		var guard := _guard(world)
		var swords := _swords(world)
		out.append_array(
			PackedInt64Array(
				[
					keep.level,
					guard.id if guard != null else 1,
					swords.id if swords != null else 0,
					keep.defense._ready[0],
					keep.defense._ready[1]
				]
			)
		)
		out.append_array(event_state(world))
