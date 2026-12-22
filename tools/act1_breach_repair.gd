extends RefCounted
## The tool defender's morning repairs (tools/act1_defense_bot.gd, CampaignDay): the most damaged
## of yesterday's sections first, one ordinary paid repair at a time, while the gold stays above
## act1_bot.reserve_gold. Salt Road mends act1_bot.repair_limit sections, as many attempts each.
## The later Act I defenses lost with half the wall down at dawn (tools/act1_loss_probe.gd) and
## mend LATER_FACTOR times as many (docs/ACT1_CPP.md: win share over 20 starts).

const LATER: Array[String] = [
	"white_mill", "linden_gate", "cinder_yard", "pale_bridge", "bellfoundry"
]
const LATER_FACTOR: int = 4


static func limit(db: GameDB, state: CampaignState) -> int:
	return db.rules.act1_bot.repair_limit * (LATER_FACTOR if state.story_id in LATER else 1)


static func run(db: GameDB, state: CampaignState, damage: Array[SiegeSegment]) -> void:
	var most := limit(db, state)
	for i in mini(most, damage.size()):
		for attempt in most:
			var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
			CampaignFort.restore(siege, state.fort)
			var section := siege.fortress.segment(damage[i].index)
			if section == null or not siege.needs_repair(section):
				break
			var price := CampaignTowerRepair.section_price(state, siege, section)
			if state.gold < db.rules.act1_bot.reserve_gold + price:
				break
			if not (
				CampaignFort
				. change(state, db, SiegeCommand.Action.REPAIR, section.index, &"")
				. is_empty()
			):
				break
