extends RefCounted
## One-time import from real blueprints, before the first actor can advance.
const MODES: Array[StringName] = [
	&"rapid",
	&"pierce",
	&"ball",
	&"splash",
	&"skewer",
	&"catapult",
	&"tar",
	&"frost",
	&"fire",
	&"magic",
	&"support",
	&"watch",
	&"heal",
	&"repair"
]
const TAGS: Array[StringName] = [
	&"shield",
	&"armored",
	&"cavalry",
	&"infantry",
	&"polearm",
	&"brace",
	&"gunpowder",
	&"elite",
	&"undead",
	&"flyer",
	&"ranged",
	&"mage",
	&"magic_fire",
	&"patriarch",
	&"magic_frost",
	&"magic_curse",
	&"grenade",
	&"hunter",
	&"sapper",
	&"vital",
	&"leader",
	&"fear",
	&"fast",
	&"engine"
]

const MACHINES: Array[StringName] = [
	&"access", &"ram", &"dig", &"blast", &"gate_blast", &"lob", &"bolt", &"ball"
]
## Ids of the traps out in the field start here: those before a wall section use its number.
const FIELD_TRAP: int = 100000
## Most engines a battle starts with (the owner MAX_MACHINES).
const MAX_MACHINES: int = 64
const TRAPS: Array[StringName] = [&"stakes", &"tar", &"moat", &"mine", &"ward", &"caltrops"]


static func encode(world: SimWorld, works: Dictionary) -> PackedFloat64Array:
	for key: Variant in works:
		if key not in ["towers", "machines", "traps", "garrison"] or not works[key] is Array:
			return PackedFloat64Array()
	var data := _batteries(world, works.get("towers", []) as Array)
	if data.is_empty() or not _hardware(world, works.get("machines", []) as Array, data):
		return PackedFloat64Array()
	if not _ground(world, works.get("traps", []) as Array, data):
		return PackedFloat64Array()
	return data


## Serialize existing installations without invoking purchase or placement.
static func capture(world: SimWorld) -> PackedFloat64Array:
	var data := _batteries(world, [], true)
	if (
		data.is_empty()
		or not _hardware(world, [], data, true)
		or not _ground(world, [], data, true)
	):
		return PackedFloat64Array()
	return data


static func _batteries(world: SimWorld, orders: Array, existing := false) -> PackedFloat64Array:
	var siege := world.siege
	var c := siege.catalog
	var r := world.db.rules.misfortune
	var data := PackedFloat64Array(
		[
			r.arcane_ward,
			r.crack_chance,
			r.crack_share,
			c.number("frost_slow"),
			roundi(c.number("frost_seconds") * SimWorld.TICK_RATE),
			c.number("frost_shatter"),
			siege.tower_rate,
			siege.tower_damage + roundi(c.number("tower_crowd_percent")),
			roundi(c.number("tower_miss_percent")),
			r.jam_chance,
			c.number("skewer_length"),
			c.number("skewer_width"),
			SideStats.engine_pace(world),
			c.number("countermine_factor"),
			c.number("watch_aura"),
			c.number("watch_damage"),
			c.number("watch_reach"),
			roundi(c.number("engine_hit_repair_lock") * SimWorld.TICK_RATE),
			c.number("ram_bonus_percent") / 100.0,
			siege.towers.size() + siege.works.towers.size() if existing else orders.size()
		]
	)
	if orders.size() > siege.fortress.segments.size():
		return PackedFloat64Array()
	for raw: Variant in orders:
		if not raw is Array or (raw as Array).size() != 2:
			return PackedFloat64Array()
		var row: Array = raw
		if (
			not row[0] is int
			or not row[1] is StringName
			or not c.towers.has(row[1])
			or row[0] < 0
			or row[0] >= siege.fortress.segments.size()
		):
			return PackedFloat64Array()
		siege.build_tower(row[0] as int, row[1] as StringName)
	if not existing and siege.towers.size() != orders.size():
		return PackedFloat64Array()
	for t: SiegeTower in siege.towers.values():
		data.append_array(_tower(world, t))
	if existing:
		for t in siege.works.towers:
			data.append_array(_tower(world, t))
	return data


static func _tower(world: SimWorld, t: SiegeTower) -> PackedFloat64Array:
	var siege := world.siege
	var c := siege.catalog
	var p := t.point(siege.fortress)
	var d := t.profile
	var facing := t.facing()
	var factor := 1.0
	if d.mode in SiegeWarfare.ENGINE_FACTORS:
		factor = c.number(SiegeWarfare.ENGINE_FACTORS[d.mode])
	var row := PackedFloat64Array(
		[
			t.site,
			siege.fortress.section_at(p.y).index if t.on_field() else t.section,
			t.hp,
			p.x,
			p.y,
			int(d.wood),
			MODES.find(d.mode),
			int(t.automatic_gun(siege)),
			int(d.id in Misfortune.GUN_TOWERS),
			int(t.sector()),
			d.damage,
			t.damage_value(c),
			d.period,
			t.powder_cost(world.db.rules.economy),
			d.shock,
			d.id.hash(),
			t.aim,
			TowerLines.reach(siege, t),
			d.splash,
			d.pierce,
			d.arc_cos,
			t._outward.x,
			t._outward.y,
			facing.x,
			facing.y,
			factor,
			t.max_hp(c),
			c.number("field_tower_size") if t.on_field() else 0.0,
			d.bonus_vs.size()
		]
	)
	for tag: StringName in d.bonus_vs:
		row.append(TAGS.find(tag))
		row.append(d.bonus_vs[tag])
	return row


static func _hardware(
	world: SimWorld, orders: Array, data: PackedFloat64Array, existing := false
) -> bool:
	var siege := world.siege
	var c := siege.catalog
	var count := orders.size()
	if existing:
		count = siege.machines.size()
		if (
			world.commander != null
			and (
				world.commander.raid or (world.front != null and world.front.objective == "sortie")
			)
		):
			count = 0  # Sleeping camp or validated sortie objective travels with the director.
		if world.assault_player != null:
			count -= world.assault_player.field_camp.entries.size()
	if count < 0 or count > MAX_MACHINES:
		return false
	data.append_array(
		PackedFloat64Array(
			[
				siege.engine_rate,
				c.number("engine_aim_reach"),
				roundi(c.number("engine_aim_moves")),
				c.number("troop_engine_damage"),
				SiegeOrders.ARROW_TRAVEL,
				count
			]
		)
	)
	if existing:
		for i in count:
			append_machine(siege.machines[i], data)
		return true
	for raw: Variant in orders:
		if not raw is Array or (raw as Array).size() != 3:
			return false
		var row: Array = raw
		if (
			not row[0] is int
			or not row[1] is StringName
			or not row[2] is Vector2
			or not c.machines.has(row[1])
			or row[0] < 0
			or row[0] >= siege.fortress.segments.size()
		):
			return false
		var m := siege.add_machine(row[1] as StringName, row[0] as int, row[2] as Vector2)
		append_machine(m, data)
	return true


static func append_machine(m: SiegeMachine, data: PackedFloat64Array) -> void:
	var d := m.profile
	data.append_array(
		PackedFloat64Array(
			[
				m.id,
				m.target_section,
				m.pos.x,
				m.pos.y,
				m.hp,
				d.cover,
				int(d.wood),
				d.id.hash(),
				MACHINES.find(d.mode),
				d.damage,
				d.tower_damage,
				d.flight,
				d.period,
				d.speed,
				d.reach,
				m.march_x,
				m.march_speed
			]
		)
	)


static func _ground(
	world: SimWorld, orders: Array, data: PackedFloat64Array, existing := false
) -> bool:
	var siege := world.siege
	var c := siege.catalog
	if orders.size() > siege.fortress.segments.size():
		return false
	data.append_array(
		PackedFloat64Array(
			[
				c.number("sapper_trap_damage"),
				c.number("mine_crowd"),
				world.db.rules.economy.powder_per_mine,
				siege.traps.size() + siege.works.traps.size() if existing else orders.size()
			]
		)
	)
	for raw: Variant in orders:
		if not raw is Array or (raw as Array).size() != 2:
			return false
		var row: Array = raw
		if (
			not row[0] is int
			or not row[1] is StringName
			or not c.traps.has(row[1])
			or row[0] < 0
			or row[0] >= siege.fortress.segments.size()
		):
			return false
		siege.build_trap(row[0] as int, row[1] as StringName)
	if not existing and siege.traps.size() != orders.size():
		return false
	for t: SiegeTrap in siege.traps.values():
		data.append_array(_trap(t, t.section))
	if existing:
		for i in siege.works.traps.size():
			data.append_array(_trap(siege.works.traps[i], FIELD_TRAP + i))
	return true


## The field trap or the wall trap the owner knows as [param id], or null.
static func trap_of(siege: SiegeBattle, id: int) -> SiegeTrap:
	if id < FIELD_TRAP:
		return siege.traps.get(id)
	var index := id - FIELD_TRAP
	return siege.works.traps[index] if index < siege.works.traps.size() else null


## The tower the owner knows as [param site]: on the wall, raised in the field, or the castle's.
static func tower_of(siege: SiegeBattle, site: int) -> SiegeTower:
	if site >= 0:
		return siege.towers.get(site)
	if site <= RingTurrets.FIRST_SITE:
		return siege.ring_turrets.by_site(site) if siege.ring_turrets != null else null
	for tower in siege.works.towers:
		if tower.site == site:
			return tower
	return null


## Clears away the field towers that fell, as FieldWorks does.
static func clear_fallen(works: FieldWorks) -> void:
	for i in range(works.towers.size() - 1, -1, -1):
		if works.towers[i].hp <= 0:
			works.towers.remove_at(i)
			works.revision += 1


static func _trap(t: SiegeTrap, id: int) -> PackedFloat64Array:
	var d := t.profile
	return PackedFloat64Array(
		[
			id,
			t.hp,
			TRAPS.find(d.mode),
			t.position.x,
			t.position.y,
			d.reach,
			d.speed,
			d.period,
			d.damage,
			int(d.wood),
			t.section
		]
	)
