extends RefCounted
## Admission is explicit: reject unsupported overlays instead of silently
## simulating a clear field, or dropping turrets that were already requested.


static func fresh(db: GameDB, seed_value: int, balanced: bool, works: Dictionary) -> SimWorld:
	var enclosed: Variant = works.get("ring", false)
	var shape: Variant = works.get("act", 0)
	if not enclosed is bool or not shape is int:
		return null
	var act: int = shape
	if act < 0 or (act != 0 and (not enclosed or db.siege.castle(act) == null)):
		return null
	for key: Variant in works:
		if (
			key
			not in [
				"ring",
				"act",
				"towers",
				"machines",
				"traps",
				"garrison",
				"water",
				"front",
				"morale",
				"wounds",
				"powder",
				"expedition"
			]
		):
			return null
	var offensive := works.has("expedition")
	if offensive and act != 0:
		return null
	if enclosed and not offensive:
		for key: String in ["towers", "machines", "traps"]:
			var rows: Variant = works.get(key, [])
			if not rows is Array or not (rows as Array).is_empty():
				return null
	var bounds := (
		db.siege.march_field(not offensive, not offensive) if enclosed else BattleSetup.FIELD
	)
	var world := SimWorld.new(db, seed_value, bounds)
	world.attacker_controlled = true
	world.army_balance = balanced
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	if act > 0:
		world.siege.fortress.reshape(db.siege, act)
	return world
