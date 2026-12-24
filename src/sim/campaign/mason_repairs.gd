class_name MasonRepairs
extends RefCounted
## Free dawn repairs in whole jobs at the campaign's normal repair prices.

var remaining: int
var amount: int
var price: int


func _init(budget: int, repair_amount: int, repair_price: int) -> void:
	remaining = budget
	amount = repair_amount
	price = repair_price


static func at_dawn(state: CampaignState) -> int:
	var budget := state.event_rules.mason_budget
	var repair_size := state.economy.repair_amount
	if state.keep_rules != null:
		repair_size = (
			repair_size * (100 + KeepWorks.repair_bonus(state.keep_rules, state.keep)) / 100
		)
	var repairs := MasonRepairs.new(budget, repair_size, state.economy.repair_cost)
	repairs._mend(state, CampaignSmithy.gate_refusal(state).is_empty())
	return budget - repairs.remaining


## Mends everything damaged at once, free ("Reset all limits!", LimitsReset).
static func everything(state: CampaignState) -> void:
	var unlimited := 1 << 40
	MasonRepairs.new(unlimited, 1 << 30, 1)._mend(state)


func _mend(state: CampaignState, gates: bool = true) -> void:
	var catalog := state.siege_catalog
	var walls: Array = state.fort["walls"]
	var bounds := (
		CampaignFort.march_field_for(catalog, state.fort)
		if catalog.is_march(walls.size())
		else BattleSetup.FIELD
	)
	var siege := SiegeBattle.new(catalog, bounds)
	CampaignFort.restore(siege, state.fort)
	_walls(siege, state.economy.gate_repair_multiplier, gates)
	_towers(siege, state.economy.tower_repair_percent)
	_buildings(siege, state)
	var keep_hp: Variant = state.fort.get("keep_hp")
	state.fort = CampaignFort.snapshot(siege)
	if keep_hp != null:
		state.fort["keep_hp"] = keep_hp


func _walls(siege: SiegeBattle, gate_multiplier: int, gates: bool) -> void:
	for section in siege.fortress.segments:
		if section.dismantled or (section.gate and not gates):
			continue
		var cost := price * (gate_multiplier if section.gate else 1)
		section.repair(_buy(section.max_hp - section.hp, amount, cost))
	if siege.fortress.ring != null:
		for section in siege.fortress.ring.pieces:
			if section.dismantled or (section.gate and not gates):
				continue
			var cost := price * (gate_multiplier if section.gate else 1)
			section.repair(_buy(section.max_hp - section.hp, amount, cost))
	for wall in siege.works.walls:
		wall.hp += _buy(wall.max_hp - wall.hp, amount, price)


func _towers(siege: SiegeBattle, percent: int) -> void:
	for tower: SiegeTower in siege.towers.values():
		_tower(siege, tower, percent)
	for tower in siege.works.towers:
		_tower(siege, tower, percent)


func _tower(siege: SiegeBattle, tower: SiegeTower, percent: int) -> void:
	if tower.hp == 0:
		return  # ruins require a deliberate paid restoration
	var maximum := tower.max_hp(siege.catalog)
	tower.hp += _buy(maximum - tower.hp, maxi(1, maximum * percent / 100), price)


func _buildings(siege: SiegeBattle, state: CampaignState) -> void:
	for building in siege.works.buildings:
		building.hp += _buy(building.max_hp - building.hp, amount, price)
	if siege.powder_hp > 0:
		var maximum := roundi(siege.catalog.number("powder_hp"))
		siege.powder_hp += _buy(maximum - siege.powder_hp, amount, price)
	if state.fort.has("keep_hp"):
		var full := siege.keep.capacity(siege.catalog, state.building_count("castle"))
		var hp := DataConvert.to_int(state.fort["keep_hp"])
		state.fort["keep_hp"] = hp + _buy(full - hp, amount, price)


func _buy(missing: int, per_job: int, cost: int) -> int:
	if missing <= 0 or per_job <= 0 or cost <= 0:
		return 0
	var jobs := mini((missing + per_job - 1) / per_job, remaining / cost)
	remaining -= jobs * cost
	return mini(missing, jobs * per_job)
