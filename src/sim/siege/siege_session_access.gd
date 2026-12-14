extends RefCounted
## Blueprints only, never a solved destination, occupied entrance or chosen slot.


static func encode(world: SimWorld) -> PackedFloat64Array:
	var troops := world.db.rules.troops
	return PackedFloat64Array(
		[
			SiegeBattle.MOUNT_DISTANCE,
			roundi(world.siege.catalog.number("climb_seconds") * SimWorld.TICK_RATE),
			SiegeBattle.EXIT_DELAY,
			world.siege.catalog.number("access_spacing"),
			WaitingLine.WAIT_GAP,
			WaitingLine.WAIT_LINE,
			SiegeOrders.WAIT_SLOT_REACH,
			troops.response_ticks,
			troops.push_delay_ticks,
			troops.push_cooldown_ticks,
			troops.auto_ignite
		]
	)
