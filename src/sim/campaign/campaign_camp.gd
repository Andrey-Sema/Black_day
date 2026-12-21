class_name CampaignCamp
extends RefCounted
## Campaign side of the 0.16.0 additions around a battle: the keep's quarry workers and school
## go into the battle, the attackers' camp comes from the campaign and goes back to it, with
## the gold its destroyed tents pay.


static func install(world: SimWorld, configuration: Dictionary) -> void:
	var siege := world.siege
	siege.quarry_workers = clampi(
		DataConvert.to_int(configuration.get("quarry_workers")), 0, Settlement.MAX_CREW
	)
	if DataConvert.to_bool(configuration.get("school")):
		siege.tower_rate += world.db.rules.settlement.school_tower_rate_percent
	if world.commander == null:
		return
	world.commander.enemy_tactics = clampi(
		DataConvert.to_int(configuration.get("enemy_tactics")), 0, 2
	)
	world.camp = EnemyCamp.read(configuration.get("enemy_camp", {}))
	if world.commander.raid:
		# The camp does not strike its tents for the night (playtest 0.26.0).
		world.camp.pitch_asleep(world)
		return
	if configuration.has("mission"):
		var challenge := clampi(DataConvert.to_int(configuration.get("challenge")), -1, 1)
		world.commander.vigor_level = challenge + 1
		world.commander.escalation = clampi(
			DataConvert.to_int(configuration.get("escalation")), 0, 100
		)
	world.commander.camp_day = clampi(
		DataConvert.to_int(configuration.get("day"), 1), 1, CampaignState.MAX_DAYS
	)
	var keep: Variant = configuration.get("buildings", [])
	world.commander.camp_keep = keep if keep is Array else []


## After a won battle (an assault or a night raid): the camp's standing structures for
## tomorrow and the gold of its destroyed tents (returned, already earned).
static func settle(state: CampaignState, world: SimWorld) -> int:
	if world.camp == null or not world.camp.pitched():
		return 0
	state.enemy_camp = world.camp.write(world)
	var spoils := world.camp.spoils(world)
	if spoils <= 0:
		return 0
	return state.earn("spoils", spoils)
