class_name HolyOrders
extends RefCounted
## The holy orders (0.26.0): Sword of Faith, Bolts of Badh-Rodakh and the Patriarch (units
## tagged "order"; numbers in the "orders" section of rules.json).
## - Few on the field: at most orders.field_caps squads of each and orders.field_total of all.
## - Steadfast (tag "steadfast"): they never break, and the undead do not frighten them.
## - Blessing: allied squads near an order squad gain a share of their steady resolve.
## - The Patriarch has two actions a second: with a wounded ally in reach the first heals
##   orders.patriarch_heal_targets soldiers and the second casts; otherwise both cast. Each
##   cast is a volley of orders.patriarch_volley fireballs.


## Why one more squad of [param kind] may not join [param fielded] (unit id -> squads of the
## player already on the field or in the roster); empty when it may.
static func cap_refusal(
	rules: OrderRules, kind: StringName, fielded: Dictionary[StringName, int]
) -> String:
	if not rules.field_caps.has(String(kind)):
		return ""
	var cap: int = rules.field_caps[String(kind)]
	if fielded.get(kind, 0) >= cap:
		return "This order already has all its squads on the field."
	var total := 0
	for id: StringName in fielded:
		if rules.field_caps.has(String(id)):
			total += fielded[id]
	if total >= rules.field_total:
		return "The holy orders already have all their squads on the field."
	return ""


## Why the keep cannot hire [param def] this morning (CampaignEvents.hire_lock, then the
## orders' caps on the roster: every squad of the roster marches out); empty when it can.
static func hire_lock(db: GameDB, state: CampaignState, def: UnitDef) -> String:
	var lock := CampaignEvents.hire_lock(state, def)
	if lock.is_empty() and def.has_tag(&"order"):
		lock = cap_refusal(db.rules.orders, def.id, roster_counts(state))
	return lock


## Why [param kind] cannot be hired during a night raid (CampaignBattle.raid_refusal, then the
## orders' caps on the defenders in the field).
static func raid_refusal(state: CampaignState, world: SimWorld, kind: StringName) -> String:
	var refusal := CampaignBattle.raid_refusal(state, world.db.get_unit(kind))
	if refusal.is_empty():
		refusal = field_refusal(world, 0, kind)
	return refusal


## Whether hiring [param def] costs the mages' guild fee without a guild (not for the orders).
static func guild_mage(def: UnitDef) -> bool:
	return def.has_tag(&"mage") and not def.has_tag(&"order")


## The campaign roster by unit id (every squad of the roster marches out to battle).
static func roster_counts(state: CampaignState) -> Dictionary[StringName, int]:
	var counts: Dictionary[StringName, int] = {}
	for row: Dictionary in state.roster:
		var kind := StringName(str(row.get("kind", "")))
		counts[kind] = counts.get(kind, 0) + 1
	return counts


## Squads of [param team] alive on the field by unit id (fled squads no longer count).
static func field_counts(world: SimWorld, team: int) -> Dictionary[StringName, int]:
	var counts: Dictionary[StringName, int] = {}
	for squad in world.squads:
		if squad.team == team and squad.is_alive():
			counts[squad.def.id] = counts.get(squad.def.id, 0) + 1
	return counts


## Why [param team] may not hire one more [param kind] in this battle ("" when it may).
static func field_refusal(world: SimWorld, team: int, kind: StringName) -> String:
	return cap_refusal(world.db.rules.orders, kind, field_counts(world, team))


static func steadfast(squad: SimSquad) -> bool:
	return squad.def.has_tag(&"steadfast")


## Whether the undead frighten [param squad] (not the steadfast).
static func fears_undead(squad: SimSquad) -> bool:
	return not squad.def.has_tag(&"steadfast")


## The blessing on [param squad]: percent of its steady resolve that order squads of its side
## around it add (each squad within its own reach; several add up). 0 without orders.
static func aura_percent(world: SimWorld, squad: SimSquad) -> int:
	return aura_from(world, squad, world.squads)


## [param sources] must include all order squads, even ones initially out of range.
static func aura_from(world: SimWorld, squad: SimSquad, sources: Array[SimSquad]) -> int:
	var rules := world.db.rules.orders
	var percent := 0
	for other in sources:
		if (
			other == squad
			or other.team != squad.team
			or not other.def.has_tag(&"order")
			or other.routed
			or not other.is_alive()
		):
			continue
		var key := String(other.def.id)
		var reach: float = rules.aura_range.get(key, 0)
		if reach <= 0.0 or other.anchor.distance_squared_to(squad.anchor) > reach * reach:
			continue
		var share: int = rules.aura_percent.get(key, 0)
		percent += share
	return percent


## The Patriarch's healing action: when his action is free (no cast cooling down) and the
## last healing is orders.patriarch_heal_interval old, he heals the most wounded allies in
## magic.heal_range and spends the action, so his next cast waits one attack interval.
static func patriarch_heal(world: SimWorld, squad: SimSquad) -> void:
	if (
		not squad.def.has_tag(&"patriarch")
		or squad.routed
		or squad.members.is_empty()
		or squad.support_ready > world.tick
	):
		return
	var priest := squad.members[0]
	if not priest.is_alive() or priest.cooldown_ticks > 1:  # 1: UnitAI frees it this tick
		return
	var rules := world.db.rules
	var tended: Array[SimUnit] = []
	for patient in rules.orders.patriarch_heal_targets:
		var target := Arcana.most_wounded(world, squad, tended)
		if target == null:
			break
		tended.append(target)
		target.hp = mini(target.max_hp, target.hp + rules.magic.heal_amount)
		target.cursed_until = 0
		if target.hp * 2 >= target.max_hp:
			target.withdrawing = false
	if tended.is_empty():
		return
	squad.support_ready = world.tick + rules.orders.patriarch_heal_interval_ticks
	priest.cooldown_ticks = squad.def.attack_interval_ticks + 1  # UnitAI counts one off now
	world.report("Orders: the Patriarch heals %d" % tended.size())
