class_name Doctrine
extends RefCounted
## Doctrines (0.18.0): five branches of ten ranks bought one after another with mana crystals
## (CampaignState.mana) in the morning or at night; the ranks stay for the whole campaign and
## travel through the story's scenes. What each rank does: data/doctrine.json
## (DoctrineCatalog); the crystal economy: rules.json "doctrine" (DoctrineRules). Ranks marked
## hard only work in hard battles (Hard challenge or Oathbound, CampaignEvents.hard).
## Campaign effects are read here; battle effects travel in the battle's replay
## ([method battle_effects]) to BattleSupplies and DoctrineDrill.

const RANKS: int = DoctrineCatalog.RANKS


static func rank(ranks: Dictionary, branch: String) -> int:
	return clampi(DataConvert.to_int(ranks.get(branch)), 0, RANKS)


## Crystals the next rank of [param branch] costs (0 when the branch is complete).
static func next_cost(rules: DoctrineRules, ranks: Dictionary, branch: String) -> int:
	var next := rank(ranks, branch)
	return rules.rank_cost[next] if next < RANKS else 0


## Crystals spent on [param ranks].
static func spent(rules: DoctrineRules, ranks: Dictionary) -> int:
	var total := 0
	for branch in DoctrineCatalog.BRANCHES:
		for i in rank(ranks, branch):
			total += rules.rank_cost[i]
	return total


## Ranks read from a save: known branches, ranks 0..10. Null when anything else is there.
static func read(raw: Variant) -> Variant:
	if raw == null:
		return {}
	if not raw is Dictionary:
		return null
	var ranks := {}
	for key: Variant in raw:
		var got := DataConvert.to_int((raw as Dictionary)[key], -1)
		if str(key) not in DoctrineCatalog.BRANCHES or got < 0 or got > RANKS:
			return null
		if got > 0:
			ranks[str(key)] = got
	return ranks


## Buys the next rank of [param branch]; "" when bought, else why not.
static func buy(state: CampaignState, db: GameDB, branch: String) -> String:
	if not state.can_manage():
		return "Study doctrines in the morning or at night."
	if branch not in DoctrineCatalog.BRANCHES:
		return "Unknown doctrine."
	var cost := next_cost(db.rules.doctrine, state.doctrine, branch)
	if cost <= 0:
		return "This doctrine is complete."
	if state.mana < cost:
		return "This rank costs %d crystals." % cost
	state.mana -= cost
	state.doctrine[branch] = rank(state.doctrine, branch) + 1
	grant(state, db)
	return ""


## Number effects of the ranks bought, summed; ranks marked hard count only when
## [param hard] (a hard battle).
static func totals(
	catalog: DoctrineCatalog, ranks: Dictionary, hard: bool
) -> Dictionary[String, int]:
	var sums: Dictionary[String, int] = {}
	if catalog == null:
		return sums
	for branch in DoctrineCatalog.BRANCHES:
		for i in rank(ranks, branch):
			var step := catalog.rank_of(branch, i)
			if step == null or (step.hard and not hard):
				continue
			for key: String in step.effects:
				sums[key] = (sums[key] if sums.has(key) else 0) + step.effects[key]
	return sums


## Text effects of the ranks bought ("free_squad", "free_building" -> names, in rank order).
static func texts(catalog: DoctrineCatalog, ranks: Dictionary, key: String) -> PackedStringArray:
	var found := PackedStringArray()
	if catalog == null:
		return found
	for branch in DoctrineCatalog.BRANCHES:
		for i in rank(ranks, branch):
			var step := catalog.rank_of(branch, i)
			if step != null and step.texts.has(key) and step.texts[key] not in found:
				found.append(step.texts[key])
	return found


## The summed number effect [param key] for the campaign [param state] now.
static func value(state: CampaignState, key: String) -> int:
	if state.doctrines == null or state.doctrine.is_empty():
		return 0
	return amount(totals(state.doctrines, state.doctrine, CampaignEvents.hard(state)), key)


## Effect [param key] of [param effects] (0 when absent).
static func amount(effects: Dictionary[String, int], key: String) -> int:
	return effects[key] if effects.has(key) else 0


## [param price] less [param key] percent (a doctrine's discount), at least 1 when it was.
static func discount(state: CampaignState, key: String, price: int) -> int:
	var off := value(state, key)
	if off <= 0 or price <= 0:
		return price
	return maxi(1, price - price * off / 100)


## The battle part of the doctrine for the replay of a battle of [param state].
static func battle_effects(state: CampaignState) -> Dictionary:
	var sums := totals(state.doctrines, state.doctrine, CampaignEvents.hard(state))
	var effects := {}
	for key in DoctrineCatalog.BATTLE_EFFECTS:
		if sums.has(key) and sums[key] > 0:
			effects[key] = sums[key]
	return effects


## Reads the battle part of a doctrine from a replay: known keys, bounded by ten ranks of the
## largest step.
static func read_battle(raw: Variant) -> Dictionary[String, int]:
	var effects: Dictionary[String, int] = {}
	if not raw is Dictionary:
		return effects
	for key: Variant in raw:
		var name := str(key)
		if name in DoctrineCatalog.BATTLE_EFFECTS:
			var limit := DoctrineCatalog.EFFECTS[name] * RANKS
			effects[name] = clampi(DataConvert.to_int((raw as Dictionary)[key]), 0, limit)
	return effects


## What the doctrine hands out by itself: its free buildings (once each) and its free squads
## (one of each kind, while the keep has room). Runs on a purchase, every morning and when a
## scene opens.
static func grant(state: CampaignState, db: GameDB) -> void:
	for kind in texts(state.doctrines, state.doctrine, "free_building"):
		if not state.buildings.has(kind) and state.can_build(kind):
			state.buildings[kind] = 1 if kind in CampaignState.COUNTED else true
			Settlement.on_built(state, kind)
			TownLife.on_built(state, kind)
	for kind in texts(state.doctrines, state.doctrine, "free_squad"):
		if (
			not db.has_unit(StringName(kind))
			or db.get_unit(StringName(kind)).has_tag(&"hero")
			or state.roster.size() >= state.squad_cap(false)
		):
			continue
		var present := false
		for row in state.roster:
			present = present or str(row["kind"]) == kind
		if not present:
			state.reinforce(db.get_unit(StringName(kind)))


## Crystals the market asks for one pack today (0: no market or no packs left today).
static func market_price(state: CampaignState, ignore_daily: bool = false) -> int:
	var rules := state.doctrine_rules
	var level := state.building_count("market")
	if rules == null or level <= 0 or not state.working("market"):
		return 0
	if not ignore_daily and state.crystal_buys >= rules.market_daily[clampi(level - 1, 0, 1)]:
		return 0
	var price := rules.market_price
	if level >= 2:
		price -= price * rules.market_rank_percent / 100
	return discount(state, "crystal_percent", price)


## Buys one pack of crystals at the market; "" when bought, else why not.
static func buy_crystals(state: CampaignState, quote: int = 0) -> String:
	if not state.can_manage():
		return "Buy supplies in the morning or at night."
	if state.doctrine_rules == null or not state.working("market"):
		return "Only the market sells mana crystals."
	var price := market_price(state)
	if price <= 0:
		return "The market has no more crystals today."
	if quote > 0:
		price = quote
	if state.gold < price:
		return "This shipment costs %d gold." % price
	if state.mana >= state.doctrine_rules.crystal_cap:
		return "Storage is full."
	state.pay("stock", price)
	state.mana = mini(
		state.doctrine_rules.crystal_cap, state.mana + state.doctrine_rules.market_pack
	)
	state.crystal_buys += 1
	return ""


## Crystals for a battle won with rating [param grade] (CampaignBattle.Rating), a boss scene
## [param boss], and the crystals its kills brought.
static func victory(state: CampaignState, grade: int, boss: bool, kills: int) -> int:
	var rules := state.doctrine_rules
	if rules == null:
		return 0
	var gained := rules.victory_crystals[clampi(grade, 0, rules.victory_crystals.size() - 1)]
	gained += (rules.boss_crystals if boss else 0) + kills + value(state, "battle_crystals")
	var before := state.mana
	state.mana = mini(rules.crystal_cap, state.mana + gained)
	return state.mana - before
