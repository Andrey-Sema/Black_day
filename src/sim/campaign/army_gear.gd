class_name ArmyGear
extends RefCounted
## What the gear of the player's officers lends to a whole arm of the army (0.41.0): "+5% attack
## of the cavalry", "+1 armor of the foot". Every officer who takes the field brings it, whichever
## squad he leads; the pieces of all officers add up to the ceilings of
## PlayerCaptainEquipmentRules (army_*). The bonus is part of the troop type its side fields
## (SideStats.def_for), so the C++ owner reads it like any other stat.

const PREFIX := "army_"
const ATTACK := "attack_percent"
const ARMOR := "armor"
const MOVE := "move_percent"
const HEALTH := "health_percent"


## The arm [param def] serves in: "foot", "ranged" or "mounted"; empty for those who wear gear
## of their own (heroes, officers) or bear no arms.
static func arm(def: UnitDef) -> StringName:
	if def.civilian or def.has_tag(&"hero") or def.id == PlayerCaptainDeployment.UNIT:
		return &""
	if def.has_tag(&"cavalry"):
		return &"mounted"
	return &"ranged" if def.is_ranged() else &"foot"


## The bonuses of [param loadouts] (rows of PlayerCaptainEquipment.loadout), within the ceilings.
static func totals(loadouts: Array[Array], db: GameDB) -> Dictionary[StringName, int]:
	var result: Dictionary[StringName, int] = {}
	if db.captain_equipment == null:
		return result
	for rows in loadouts:
		for row: Array in rows:
			var entry := db.captain_equipment.by_id[StringName(str(row[1]))]
			for key: StringName in entry.bonuses:
				if String(key).begins_with(PREFIX):
					var sum: int = result.get(key, 0) + entry.bonuses[key]
					result[key] = mini(sum, db.rules.captain_equipment.ceiling(key))
	return result


## What the officers fit for the next battle bring (the camp's cards show it).
static func of_state(state: CampaignState, db: GameDB) -> Dictionary[StringName, int]:
	var loadouts: Array[Array] = []
	for id: int in state.captains.owned:
		if PlayerCaptainDeployment.takes_field(state, state.captains.owned[id]):
			loadouts.append(state.captains.equipment.loadout(id))
	return totals(loadouts, db)


## Called before the first squad of the battle is placed.
static func install(world: SimWorld, configuration: Dictionary) -> void:
	var raw: Variant = configuration.get(PlayerCaptainDeployment.KEY)
	if not raw is Array:
		return
	var loadouts: Array[Array] = []
	for row: Variant in raw as Array:
		var record: Dictionary = row if row is Dictionary else {}
		var loadout: Variant = record.get(PlayerCaptainDeployment.GEAR, [])
		if not PlayerCaptainEquipment.valid_loadout(loadout, world.db, {}):
			return  # PlayerCaptainDeployment.install reports it
		loadouts.append(loadout as Array)
	world.army_gear = totals(loadouts, world.db)
	world.side_defs.clear()


## Adds [param gear] to [param def], a side's own copy of its type.
static func apply(def: UnitDef, gear: Dictionary[StringName, int]) -> void:
	var branch := arm(def)
	if branch == &"" or gear.is_empty():
		return
	var attack := _of(gear, branch, ATTACK)
	if def.damage > 0:
		def.damage = roundi(def.damage * (100 + attack) / 100.0)
	if def.melee_damage > 0:
		def.melee_damage = roundi(def.melee_damage * (100 + attack) / 100.0)
	def.armor += _of(gear, branch, ARMOR)
	def.speed *= (100 + _of(gear, branch, MOVE)) / 100.0
	def.max_hp = roundi(def.max_hp * (100 + _of(gear, branch, HEALTH)) / 100.0)


static func _of(gear: Dictionary[StringName, int], branch: StringName, stat: String) -> int:
	return gear.get(StringName("%s%s_%s" % [PREFIX, branch, stat]), 0)
