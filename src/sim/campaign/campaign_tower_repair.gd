class_name CampaignTowerRepair
extends RefCounted
## Paid repair of a single tower at its field location or exact wall site.


static func price(state: CampaignState) -> int:
	return Doctrine.discount(state, "repair_percent", state.economy.repair_cost)


static func pay_for(
	state: CampaignState, siege: SiegeBattle, section: int, site: int, at: Vector2
) -> String:
	var tower: SiegeTower = (
		siege.works.tower_at(at, 0.0) if at.is_finite() else siege.towers.get(site)
	)
	if tower == null or tower.hp <= 0 or (not tower.on_field() and tower.section != section):
		return "There is no tower here."
	var full := tower.max_hp(siege.catalog)
	if tower.hp >= full:
		return "This section is already repaired."
	var cost := price(state)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	var mend := maxi(1, full * state.economy.tower_repair_percent / 100)
	tower.hp = mini(full, tower.hp + mend)
	state.pay("fort", cost)
	return ""
