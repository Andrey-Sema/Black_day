class_name BattleSupplies
extends RefCounted
## Powder and mana carried into a campaign battle. Costs come from economy in rules.json.

## Most flat armour a campaign battle accepts: the smithy's 2 plus the garrison works'
## keep.armor (at most 10 by RulesLimits). It used to be 2, which silently swallowed the
## garrison's third rank whenever the smithy stood.
const MAX_ARMOR: int = 12
## Buildings with an effect in battle (rules.json "buildings"; the guild's and warehouse's
## shave misfortunes, see Misfortune).
const BATTLE_BUILDINGS: Array[String] = ["barracks", "infirmary", "warehouse", "guild"]

var costs: RulesCatalog.Economy
var powder: int
var mana: int
var armor: int
var warehouse_lost: bool = false
## Keep buildings standing for this battle (their small battle effects, rules "buildings").
var buildings: PackedStringArray = []
var kills: int = 0
var deployment: Dictionary[int, int] = {}


func _init(stocks: Dictionary, p_costs: RulesCatalog.Economy) -> void:
	costs = p_costs
	powder = maxi(0, DataConvert.to_int(stocks.get("powder")))
	mana = maxi(0, DataConvert.to_int(stocks.get("mana")))
	armor = clampi(DataConvert.to_int(stocks.get("armor")), 0, MAX_ARMOR)
	var built: Variant = stocks.get("buildings", [])
	if built is Array:
		for name: Variant in built as Array:
			if str(name) in BATTLE_BUILDINGS and str(name) not in buildings:
				buildings.append(str(name))


func spend_powder(amount: int) -> bool:
	if powder < amount:
		return false
	powder -= amount
	return true


func spend_mana(amount: int) -> bool:
	if mana < amount:
		return false
	mana -= amount
	return true


func pay_shot(unit: SimUnit) -> bool:
	if unit.team != 0:
		return true
	if unit.def.has_tag(&"gunpowder"):
		return spend_powder(costs.powder_per_shot)
	if unit.def.has_tag(&"mage"):
		return spend_mana(costs.mana_per_cast)
	return true


func lose_warehouse() -> void:
	powder = 0
	warehouse_lost = true


func checksum() -> int:
	return hash([powder, mana, armor, warehouse_lost, kills, deployment, buildings])
