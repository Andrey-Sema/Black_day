extends SceneTree
## Emit recorded requests and exact post-action state. No native return data enters this process.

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
	&"engine",
]
var _db: GameDB
var _world: SimWorld
var _query: Array[SimUnit] = []
var _buffer := PackedByteArray()
var _section: SiegeSegment
var _machine: SiegeMachine
var _tower: SiegeTower
var _trap: SiegeTrap
var _extended := false
var _marching := false


func _row(key: String, values: Array = []) -> void:
	var line := "B4 " + key
	for item: Variant in values:
		if item is float:
			var number: float = item
			_buffer.encode_double(0, number)
			line += " " + str(_buffer.decode_s64(0))
		else:
			line += " " + str(item) if not item is bool else (" 1" if item else " 0")
	print(line)


func _record() -> void:
	var w := _world
	var r := _db.rules.combat
	var m := _db.rules.magic
	_row(
		"BEGIN",
		[
			w.rng_seed,
			w.tick,
			w.rng.state,
			w.supplies.powder,
			w.bounds.position.x,
			w.bounds.position.y,
			w.bounds.end.x,
			w.bounds.end.y,
			w.supplies.armor,
			_db.rules.economy.powder_per_shot,
			_db.rules.doctrine.kill_crystal_cap,
			r.crit_aim_ticks,
			r.crit_aimed,
			r.crit_cap,
			r.crit_busy,
			r.crit_flank,
			r.crit_rear,
			r.crit_broken,
			r.crit_elite_guard,
			r.crit_shock,
			r.crit_shock_cap,
			r.charge_shock,
			r.charge_shock_cap,
			r.crit_far_share,
			r.crit_armor_guard,
			r.crit_armor_ignore,
			r.guard_damage_factor,
			r.mounted_guard_factor,
			r.arrow_ward_factor,
			r.shield_projectile_factor,
			r.cavalry_missile_factor,
			m.ward_range,
			m.ward_damage_factor,
			m.frost_slow,
			m.fire_splash_radius,
			m.grenade_splash_radius,
			m.mage_splash_radius,
			m.frost_ticks,
			m.curse_ticks,
			m.curse_shock,
			m.curse_shock_cap,
			m.fire_splash_damage,
			m.fire_splash_warded,
			m.grenade_splash_damage,
			m.mage_splash_damage,
			m.mage_splash_warded,
			m.surge_shots,
			_db.rules.orders.patriarch_volley,
			_db.rules.orders.patriarch_splash_percent,
			r.miss_percent,
			r.moving_miss_percent,
			r.miss_scatter,
			w.siege != null
		]
	)
	if w.siege != null:
		var wall := w.siege.fortress
		_row("MAP", [wall.x, wall.height, wall.gate_half_opening, w.army_balance])
		for section in wall.segments:
			_row(
				"SEGMENT",
				[section.band.x, section.band.y, section.hp > 0, section.gate, section.passable()]
			)
	for u in w.units:
		var d := u.def
		var s := w.get_squad(u.squad_id)
		var drill := s.drill if s.drill != null else SquadDrill.new()
		var tags := 0
		for i in TAGS.size():
			if d.has_tag(TAGS[i]):
				tags |= 1 << i
		for tag in TowerTargeting.VITAL_TAGS:
			if d.has_tag(tag):
				tags |= 1 << 19
		if d.has_tag(&"hero") or d.has_tag(&"boss") or d.has_tag(&"captain"):
			tags |= 1 << 20
		var gold := _db.rules.economy.kill_bounty
		var value := gold[clampi(d.tier - 1, 0, gold.size() - 1)]
		var crystals := _db.rules.doctrine.mage_crystals if d.has_tag(&"mage") else 0
		if d.flyer:
			crystals = maxi(crystals, _db.rules.doctrine.flyer_crystals)
		_row(
			"ACTOR",
			[
				u.id,
				u.squad_id,
				u.team,
				u.hp,
				u.max_hp,
				d.armor,
				u.pos.x,
				u.pos.y,
				u.z,
				u.run_ticks,
				u.still_ticks,
				u.engaged_ticks,
				u.target_id,
				u.velocity.x,
				u.velocity.y,
				d.radius,
				d.damage,
				d.melee_damage,
				d.projectile,
				d.crit_chance,
				value,
				crystals,
				d.armor_pierce,
				d.crit_mult,
				d.spread,
				d.projectile_speed,
				d.attack_range,
				d.charge_bonus,
				tags,
				s.facing.x,
				s.facing.y,
				s.settled,
				s.think_now,
				s.contact_until,
				s.shock,
				s.guard_until,
				s.projectile_damage_factor,
				drill.damage_percent,
				drill.flat_damage,
				drill.guard_percent,
				drill.armor,
				drill.aim_percent,
				drill.crit,
				drill.powder_save,
				drill.school_crit,
				drill.shot_percent,
				drill.kill_gold,
				drill.extra_reach,
				drill.undead_ward,
				s.surge_until,
				s.anchor.x,
				s.anchor.y,
				s.wall_section,
				d.attack_interval_ticks,
				d.id.hash()
			]
		)
		for tag: StringName in d.bonus_vs:
			var index := TAGS.find(tag)
			if index >= 0:
				_row("BONUS", [1 << index, d.bonus_vs[tag]])


func _check(paid: int = -1) -> void:
	var w := _world
	var s := w.supplies
	_row(
		"WORLD",
		[
			paid,
			w.tick,
			w.rng.state,
			s.powder,
			s.powder_spent,
			s.kills,
			s.bounty,
			s.shooter_gold,
			s.crystals,
			w._next_projectile_id,
			w.events.size(),
			w.corpses.size(),
			w.projectiles.active.size()
		]
	)
	for u in w.units:
		var squad := w.get_squad(u.squad_id)
		_row(
			"UNIT",
			[
				u.id,
				u.hp,
				u.is_alive(),
				u.engaged_ticks,
				u.run_ticks,
				squad.settled,
				squad.think_now,
				squad.contact_until,
				squad.shock,
				u.cursed_until,
				u.slow_until,
				u.slow_factor,
				u.cooldown_ticks,
				u.pos.x,
				u.pos.y,
				u.z,
				u.target_id,
				squad.wall_section,
				u.grid_cell.x,
				u.grid_cell.y,
				squad.anchor.x,
				squad.anchor.y
			]
		)
	for i in w.events.size():
		var e := w.events[i]
		_row(
			"EVENT",
			[
				w.tick,
				i,
				e.type,
				e.source_id,
				e.source_team,
				e.target_id,
				e.amount,
				e.from.x,
				e.from.y,
				e.to.x,
				e.to.y,
				e.source_z,
				e.target_z,
				e.ranged,
				e.critical,
				e.projectile_kind
			]
		)
	for corpse in w.corpses:
		_row("CORPSE", [corpse.pos.x, corpse.pos.y, corpse.team, corpse.tick, corpse.def.id.hash()])
	for p in w.projectiles.active:
		_row(
			"SHOT",
			[
				p.id,
				p.source_id,
				p.team,
				p.kind,
				p.launch_tick,
				p.arrive_tick,
				p.origin.x,
				p.origin.y,
				p.target.x,
				p.target.y,
				p.origin_height,
				p.target_height,
				p.arc_height,
				p.crit_aim,
				p.drill_percent,
				p.drill_flat,
				p.school_shot_percent,
				p.school_kill_gold
			]
		)
	if _section != null:
		_check_siege()
	_row("END")


func _record_siege() -> void:
	_record()
	var siege := _world.siege
	var wall := siege.fortress
	var c := wall.center(_section)
	var db := siege.catalog
	_row(
		"SECTION",
		[
			_section.index,
			_section.hp,
			_section.max_hp,
			_section.captured,
			c.x,
			c.y,
			_section.band.x,
			_section.band.y,
			wall.half_width,
			siege.wall_guard,
			roundi(db.number("engine_hit_repair_lock") * SimWorld.TICK_RATE),
			roundi(db.number("fire_damage")),
			roundi(db.number("fire_seconds") * SimWorld.TICK_RATE),
			db.number("sapper_trap_damage"),
			db.number("mine_crowd"),
			_db.rules.economy.powder_per_mine
		]
	)
	if _machine != null:
		_row(
			"MACHINE",
			[
				_machine.id,
				_machine.hp,
				_machine.pos.x,
				_machine.pos.y,
				_machine.profile.cover,
				_machine.profile.wood
			]
		)
	if _tower != null:
		var p := _tower.point(wall)
		var inset := not _section.tower_profile.is_empty()
		_row(
			"TOWER",
			[
				_tower.site,
				_tower.hp,
				_tower.section,
				p.x,
				p.y,
				inset,
				_tower.profile.hp if inset else 0
			]
		)
	if _trap != null:
		var d := _trap.profile
		var mode := [&"stakes", &"tar", &"moat", &"mine", &"ward", &"caltrops"].find(d.mode)
		_row(
			"TRAP",
			[
				_trap.section,
				_trap.hp,
				mode,
				_trap.position.x,
				_trap.position.y,
				d.reach,
				d.speed,
				d.period,
				d.damage,
				d.wood
			]
		)
	if _extended:
		_record_extra()


func _check_siege() -> void:
	var siege := _world.siege
	_row(
		"WALL",
		[
			_section.index,
			_section.hp,
			_section.max_hp,
			_section.captured,
			_section.siege_stamp.revision,
			siege.notice_count,
			siege.notices.size()
		]
	)
	for notice in siege.notices:
		var kind := (
			[
				"Breach at section %d",
				"Section %d %s",
				"Section %d %s",
				"A tower fell at section %d",
				"A trap was destroyed",
				"Sappers filled in a moat",
				"Mine detonated at section %d",
				"Tar burning at section %d",
				"%s set alight",
				"Powder store is burning",
				"A stray spark: the powder store is burning",
				"Powder store exploded",
				"A crack opens in section %d",
				"A gun jammed at section %d",
				"%s deployed at section %d",
				"%s struck section %d",
				"Mining dust at section %d",
				"Sappers collapsed the enemy mine"
			]
			. find(notice[0])
		)
		var args: Array = notice[1]
		if kind == 1 and args[1] == "retaken":
			kind = 2
		var detail := (
			DataConvert.to_int(args[-1] if kind in [14, 15] else args[0]) - 1
			if not args.is_empty()
			else -1
		)
		if kind == 8:
			detail = _machine.profile.id.hash()
		_row("NOTICE", [kind, detail])
	if _machine != null:
		_row("ENGINE", [_machine.id, _machine.hp, _machine.state, _machine.slow_until])
	if _tower != null:
		_row("EMPLACEMENT", [_tower.site, _tower.hp, _tower.struck_until])
	if _trap != null:
		_row("HAZARD", [_trap.section, _trap.hp, _trap.ready_at, _trap.heat_until, _trap.spent])
	if _extended:
		_check_extra()


func _record_extra() -> void:
	var siege := _world.siege
	var db := siege.catalog
	var r := _db.rules.misfortune
	_row(
		"STORE",
		[
			siege.powder_position.x,
			siege.powder_position.y,
			siege.powder_hp,
			siege.powder_heat,
			roundi(db.number("powder_damage")),
			db.number("powder_reach"),
			db.number("fire_reach"),
			r.spark_reach,
			r.spark_chance,
			r.arcane_ward,
			r.crack_chance,
			r.crack_share,
			db.number("frost_slow"),
			roundi(db.number("frost_seconds") * SimWorld.TICK_RATE),
			db.number("frost_shatter")
		]
	)
	if _machine != null:
		var d := _machine.profile
		var action := (
			[&"access", &"ram", &"dig", &"blast", &"gate_blast", &"lob", &"bolt", &"ball", &"camp"]
			. find(d.mode)
		)
		_row("MOTOR", [d.id.hash(), action, d.damage, d.tower_damage, d.flight])
	if _tower != null:
		_row("BATTLEMENT", [_tower.profile.wood, _tower.profile.mode == &"magic"])
	for p in siege.shots:
		_salvo("INCOMING", p)


func _salvo(label: String, p: SiegeShot) -> void:
	_row(
		label,
		[
			p.kind,
			p.team,
			p.origin.x,
			p.origin.y,
			p.point.x,
			p.point.y,
			p.start_tick,
			p.hit_tick,
			p.section,
			p.target_id,
			p.damage,
			p.radius,
			p.bounces,
			p.lob,
			p.arrow,
			[&"", &"tar", &"frost", &"fire"].find(p.effect),
			p.elevation,
			p.skewer,
			p.skewer_from.x,
			p.skewer_from.y,
			p.pierce,
			p.shock,
			p.look.hash() if not p.look.is_empty() else 0,
			p.weapon_side,
			p.bonus_vs.size()
		]
	)
	for tag: StringName in p.bonus_vs:
		_row("FACTOR", [1 << TAGS.find(tag), p.bonus_vs[tag]])


func _check_extra() -> void:
	var siege := _world.siege
	_row(
		"POWDER",
		[
			siege.powder_hp,
			siege.powder_heat,
			_world.supplies.warehouse_lost,
			_section.heat_until,
			siege.shots.size()
		]
	)
	if _machine != null:
		_row("DRIVE", [_machine.heat_until, _machine.shots, _machine.marked_until])
		if _marching:
			var m := _machine
			_row(
				"MOTION",
				[
					m.pos.x,
					m.pos.y,
					m.target_section,
					m.moved_at,
					m.ready_at,
					m.aim_site,
					m.aim_moves,
					m.march_speed,
					m.player_ordered
				]
			)
			for lane in siege.fortress.segments:
				_row("LANE_HP", [lane.index, lane.hp])
	if _tower != null:
		_row("HEAT", [_tower.heat_until, _tower.ready_at, _tower.aim])
	for u in _world.units:
		_row("WITHDRAW", [u.id, u.withdrawing])
	for p in siege.shots:
		_salvo("FLIGHT", p)
