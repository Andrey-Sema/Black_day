extends RefCounted
## Session-wide parameters: immutable, supplied once by BattleSetup.


static func encode(world: SimWorld) -> PackedFloat64Array:
	var r := world.db.rules.combat
	var siege := world.siege
	var keep := siege.keep
	return PackedFloat64Array(
		[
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
			r.crit_far_share,
			r.crit_armor_guard,
			r.crit_armor_ignore,
			r.shield_projectile_factor,
			r.miss_percent,
			r.moving_miss_percent,
			r.miss_scatter,
			world.max_radius,
			world.siege.catalog.number("wall_strike_damage"),
			r.guard_damage_factor,
			r.arrow_ward_factor,
			keep.point.x,
			keep.point.y,
			keep.radius,
			keep.line_x,
			SiegeKeep.ZONE,
			keep.hp,
			keep.hold_ticks,
			roundi(siege.catalog.number("repair")),
			siege.powder_position.x,
			siege.powder_position.y,
			SiegeBuilding.SIZE.x * 0.5,
			SimWorld.TICK_RATE,
			siege.powder_hp,
			roundi(siege.catalog.number("powder_damage")),
			siege.catalog.number("powder_reach"),
			siege.catalog.number("fire_reach"),
			world.db.rules.misfortune.spark_reach,
			world.db.rules.misfortune.spark_chance,
			roundi(siege.catalog.number("fire_damage")),
			roundi(siege.catalog.number("fire_seconds") * SimWorld.TICK_RATE),
			SimWorld.GRID_CELL,
			keep.max_hp
		]
	)
