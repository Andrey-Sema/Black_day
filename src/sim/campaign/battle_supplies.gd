class_name BattleSupplies
extends RefCounted

const POWDER_SHOT: int = 1
const CANNON_SHOT: int = 3
const MINE_CHARGE: int = 5
const MAGE_CAST: int = 2

var powder: int
var mana: int
var armor: int
var warehouse_lost: bool = false
var kills: int = 0
var deployment: Dictionary[int, int] = {}


func _init(stocks: Dictionary) -> void:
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
		return spend_powder(POWDER_SHOT)
	if unit.def.has_tag(&"mage"):
		return spend_mana(MAGE_CAST)
	return true


func lose_warehouse() -> void:
	powder = 0
	warehouse_lost = true


func checksum() -> int:
	return hash([powder, mana, armor, warehouse_lost, kills, deployment])
