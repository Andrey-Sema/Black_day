extends RefCounted
## A castle of rank 2 on the C++ owner (NativeSiegeSession::castle_events, battle_castle.cpp):
## CastleSiegeEvents' vassal cavalry, the corrupt official's gold and Ferdinand's Guard.
## Sent once at tick 0, after the keep: the day's record, the rules, three garrison-drilled
## troop types and the fortress geometry the reference reads (route, well, courtyard, walls
## and towers it watches). The receipt and the projection rebuild the spawned squads through
## SiegeSessionDay._slot and copy the event state back into CastleSiegeEvents.

const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const HEAD: int = 7
## The kinds the owner spawns, in its type order: the cavalry, then the two guards.
const KINDS: Array[StringName] = [&"dragoon", &"greatsword", &"swordsman"]


## Whether the owner can run the castle's events of [param w]: none, or a rank-2 castle whose
## watched towers stand on the wall or in the field.
static func fits(w: SimWorld) -> bool:
	var e := w.siege.castle_events
	if e == null:
		return true
	return (
		w.siege.keep.level == 2
		and w.siege.keep.defense != null
		and w.supplies != null
		and CastleSiegeEvents.CAVALRY == KINDS[0]
		and CastleSiegeEvents.GUARD == KINDS.slice(1)
		and e.record.breaches.size() <= CastleEventRecord.MAX_TRACKED
		and e.record.hit_towers.size() <= CastleEventRecord.MAX_TRACKED
	)


## Appends the three types to [param session]'s table and sends the packet.
static func configure(
	session: SiegeSession, source: SimWorld, templates: SimWorld, tables: Array
) -> bool:
	var e := source.siege.castle_events
	if e == null:
		return true
	if not fits(source) or not session._native.has_method(&"castle_events"):
		return false
	var rules := source.db.rules.events
	var p := source.supplies
	var wall := source.siege.fortress
	var keep := source.siege.keep
	var seed_value := source.rng_seed
	var route := e._route(source)
	var walls := _walls(source)
	var towers := _towers(source)
	var data := PackedFloat64Array(
		[
			e.day,
			e.room,
			seed_value & 0xFFFFFFFF,
			(seed_value >> 32) & 0xFFFFFFFF,
			e.record.cavalry_day,
			e.record.gold_day,
			1 if e.record.guard_used else 0,
			rules.vassal_period_ticks,
			rules.vassal_chance,
			rules.vassal_spacing_ticks,
			rules.vassal_march_speed / SimWorld.TICK_RATE,
			rules.corruption_period_ticks,
			rules.corruption_chance,
			rules.corruption_gold_min,
			rules.corruption_gold_max,
			maxi(0, p.costs.gold_limit - p.starting_gold),
			rules.guard_lost_walls,
			rules.guard_hit_towers,
			route.size(),
			walls.size() / 4,
			towers.size() / 5,
			e.record.breaches.size(),
			e.record.hit_towers.size(),
			1 if source.talk != null else 0,
			0
		]
	)
	var defs := PackedFloat64Array()
	var row := 0
	var held := templates.supplies
	templates.supplies = p
	for kind in KINDS:
		var shape := templates.spawn_squad(kind, 0, templates.bounds.get_center(), Vector2.RIGHT, 1)
		if shape == null or shape.members.is_empty():
			templates.supplies = held
			return false
		BattleSupplies.drill_garrison(templates, shape)
		var stats := SiegeSession._definition(shape, source.db)
		if stats.is_empty():
			templates.supplies = held
			return false
		row = stats.size()
		defs.append_array(stats)
		var d := shape.drill if shape.drill != null else SquadDrill.new()
		data.append_array(
			PackedFloat64Array(
				(
					[
						shape.def.morale,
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
					+ Raid._voice(source, shape)
				)
			)
		)
	templates.supplies = held
	var court := wall.yard
	for point: Vector2 in [
		CampaignDeployment.well_muster(source, 0), CampaignDeployment.well_muster(source, 1)
	]:
		data.append_array(PackedFloat64Array([point.x, point.y]))
	for box: Rect2 in [CampaignDeployment.muster_clearance(source), court, court.grow(-42.0)]:
		data.append_array(
			PackedFloat64Array([box.position.x, box.position.y, box.size.x, box.size.y])
		)
	for index in 2:
		var origin := keep.point + Vector2(keep.radius + 45.0, (index * 2 - 1) * 55.0)
		data.append_array(PackedFloat64Array([origin.x, origin.y]))
	for point in route:
		data.append_array(PackedFloat64Array([point.x, point.y]))
	data.append_array(walls)
	data.append_array(towers)
	for id in e.record.breaches:
		data.append(id)
	for site in e.record.hit_towers:
		data.append(site)
	var known: PackedFloat64Array = tables[0]
	var first := maxi(known.size() / maxi(1, row), session._types.size())
	if not session._native.call(&"castle_events", session._generation, defs, data):
		return false
	while session._types.size() < first:
		session._types.append(&"")
	session._types.append_array(KINDS)
	return true


## [section, breach id, guard target] of every wall piece the reference watches.
static func _walls(w: SimWorld) -> PackedFloat64Array:
	var wall := w.siege.fortress
	var pieces: Array[SiegeSegment] = []
	pieces.append_array(wall.segments)
	if wall.ring != null:
		pieces.append_array(wall.ring.pieces)
	var out := PackedFloat64Array()
	for piece in pieces:
		if piece.hp <= 0 or piece.gate or piece.dismantled or wall.segment(piece.index) != piece:
			continue
		var target := wall.face(piece, 0, 42.0)
		out.append_array(PackedFloat64Array([piece.index, piece.index, target.x, target.y]))
	return out


## [owner index, site, start HP, guard target] of every standing tower the player raised, in the
## owner's order.
static func _towers(w: SimWorld) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var index := 0
	var towers: Array[SiegeTower] = []
	towers.assign(w.siege.towers.values())
	towers.append_array(w.siege.works.towers)
	for tower in towers:
		if tower.hp > 0:
			var target := tower.point(w.siege.fortress)
			out.append_array(PackedFloat64Array([index, tower.site, tower.hp, target.x, target.y]))
		index += 1
	return out


## The squad ids the owner spawned for the castle, as id -> kind (the record's lists).
static func spawned(record: PackedInt64Array) -> Dictionary:
	var out := {}
	var lists := _lists(record)
	if lists.is_empty():
		return out
	for id: int in lists[2]:
		out[id] = KINDS[0]
	var guards := lists[3]
	for i in guards.size():
		out[guards[i]] = KINDS[1 + mini(i, 1)]
	return out


## Copies the owner's record into [param e]: the day's record, the riders and the gold.
static func mirror(e: CastleSiegeEvents, record: PackedInt64Array) -> bool:
	var lists := _lists(record)
	if lists.is_empty() or record[4] < 0 or record[4] > CastleSiegeEvents.CAVALRY_COUNT:
		return false
	e.record.cavalry_day = record[0]
	e.record.gold_day = record[1]
	e.record.guard_used = record[2] != 0
	e.corruption_gold = record[3]
	e._pending_cavalry = record[4]
	e._roll_start = record[5]
	e._guard_next = record[6]
	e.record.breaches = PackedInt32Array(Array(lists[0]))
	e.record.hit_towers = PackedInt32Array(Array(lists[1]))
	e.cavalry_ids = PackedInt32Array(Array(lists[2]))
	return true


static func _lists(record: PackedInt64Array) -> Array[PackedInt64Array]:
	var out: Array[PackedInt64Array] = []
	if record.size() < HEAD:
		return out
	var at := HEAD
	for k in 4:
		if at >= record.size() or record[at] < 0 or at + 1 + record[at] > record.size():
			return [] as Array[PackedInt64Array]
		out.append(record.slice(at + 1, at + 1 + record[at]))
		at += 1 + record[at]
	if at != record.size():
		out.clear()
	return out
