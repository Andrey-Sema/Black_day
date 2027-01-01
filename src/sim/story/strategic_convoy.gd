class_name StrategicConvoy
extends RefCounted
## Logistics uses existing location rights and ledger pockets. The marching
## actor account already owns evacuated powder; loading never duplicates it.


static func cargo(ledger: StrategicTreasury, account: String, capacity: Dictionary) -> Dictionary:
	var present := {}
	for resource: String in capacity:
		present[resource] = ledger.balance(account, resource)
	return present


static func can_load(
	ledger: StrategicTreasury, from: String, to: String, resource: String, amount: int, cap: int
) -> bool:
	return (
		not from.is_empty()
		and not to.is_empty()
		and amount > 0
		and amount <= ledger.balance(from, resource)
		and amount <= cap - ledger.balance(to, resource)
	)


static func seizure(ledger: StrategicTreasury, actor: String, capacity: Dictionary) -> Dictionary:
	var present := cargo(ledger, actor, capacity)
	for resource: String in present.keys():
		if present[resource] <= 0:
			present.erase(resource)
	return present
