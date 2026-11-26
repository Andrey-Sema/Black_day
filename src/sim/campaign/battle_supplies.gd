class_name BattleSupplies
extends RefCounted
## Powder and mana carried into a campaign battle. Costs come from economy in rules.json.

var costs: RulesCatalog.Economy
var powder: int
var mana: int
var armor: int
var warehouse_lost: bool = false
var kills: int = 0
var deployment: Dictionary[int, int] = {}


func _init(stocks: Dictionary, p_costs: RulesCatalog.Economy) -> void:
	costs = p_costs
	powder = maxi(0, DataConvert.to_int(stocks.get("powder")))
	mana = maxi(0, DataConvert.to_int(stocks.get("mana")))
	armor = clampi(DataConvert.to_int(stocks.get("armor")), 0, 2)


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
	return hash([powder, mana, armor, warehouse_lost, kills, deployment])
