extends RefCounted
## The tool defender's powder and hires. The scripted morning hired arquebusiers alone, bought
## one shipment of powder and never rebuilt a lost store: from the second day on the magazine
## was dry a quarter of the way into the assault, with most of the garrison idle in the
## courtyard (docs/ACT1_CPP.md). A player sees that forecast (PowderForecast), fills the store
## at the market, hires archers, who need no powder, and keeps infantry behind the walls.

const DAY = preload("res://tools/act1_defense_bot.gd").CampaignDay
const GUNNERS: Array[StringName] = [&"arquebusier", &"archer"]
const ARCHERS: Array[StringName] = [&"archer", &"arquebusier"]


## Rebuilds a store that blew up, at the ordinary price: without one the keep holds a third of
## the powder.
static func rebuild(db: GameDB, state: CampaignState, reserve: int) -> bool:
	return (
		state.building_count("warehouse") == 0
		and state.gold >= state.building_price("warehouse") + reserve
		and state.build(db, "warehouse").is_empty()
	)


## Ordinary market shipments until the magazine is full or the gold would fall below
## [param reserve]. [param pay] may top the treasury up before each one (the reinforcement).
## Returns the powder gained.
static func fill(state: CampaignState, reserve: int, pay: Callable = Callable()) -> int:
	var before := state.powder
	while state.powder < state.powder_cap():
		var price := state.stock_price("powder")
		if pay.is_valid():
			pay.call(price)
		if state.gold < price + reserve or not state.stock("powder").is_empty():
			break
	return state.powder - before


## The shooters to hire next: gunners while a full magazine still gives each of them
## act1_bot.gunner_powder of powder, archers from then on.
static func shooters(db: GameDB, state: CampaignState) -> Array[StringName]:
	var gunners := 0
	for row: Dictionary in state.roster:
		if db.get_unit(StringName(str(row["kind"]))).has_tag(&"gunpowder"):
			gunners += DataConvert.to_int(row["fit"])
	return GUNNERS if gunners * db.rules.act1_bot.gunner_powder < state.powder_cap() else ARCHERS


## Hires while the gold above the reserve and the room last, raising barracks when the keep is
## full: shooters for the walls, and act1_bot.melee_share_percent of the squads as infantry for
## the courtyard.
static func muster(db: GameDB, state: CampaignState) -> void:
	var rules := db.rules.act1_bot
	while state.roster.size() < state.squad_cap() or _room(db, state, rules.reserve_gold):
		var infantry := DAY._reserves(db, state) * 100
		var short := infantry < state.roster.size() * rules.melee_share_percent
		if not DAY._hire(db, state, DAY.MELEE if short else shooters(db, state)):
			return


## One barracks more for the squads, or one raised to its second level.
static func _room(db: GameDB, state: CampaignState, reserve: int) -> bool:
	if BarracksUpgrade.can_raise(state) and state.gold >= BarracksUpgrade.price(state) + reserve:
		return BarracksUpgrade.raise(state).is_empty()
	return (
		state.can_build("barracks")
		and state.gold >= state.building_price("barracks") + reserve
		and state.build(db, "barracks").is_empty()
	)
