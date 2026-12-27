extends SceneTree
## Independent script-owner damage ordering oracle. The sources are genuine verified
## signed mornings. Equipping armor is a real paid action, followed by encode/reopen.
## The "compound" rows are explicitly isolated, transient unit tests of ordering,
## NOT historical campaign states. Nothing is saved, settled, or sent to C++.
const FIXTURES := "res://tests/sim/fixtures/"
const DAMAGES: Array[int] = [7, 17, 20, 25, 42, 44, 46, 48, 60, 62, 96, 112, 130, 190]


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var count := 0
	for file: String in ["raven_keep_d3_morning", "salt_road_d2_night"]:
		for vest: bool in [false, true]:
			var world := _load(db, file, vest)
			if world == null:
				printerr("Cannot construct verified source " + file)
				quit(1)
				return
			var hero := world.get_squad(DataConvert.to_int(world.supplies.deployment[10]))
			if hero == null or hero.members.size() != 1 or not hero.members[0].def.champion:
				printerr("No expected campaign hero " + file)
				quit(1)
				return
			count += _hits(world, hero, file, "base", vest)
			# Deliberate in-memory unit exercise, no campaign data altered.
			world.supplies.armor = 2
			hero.drill.guard_percent = 40
			hero.drill.armor = 2
			hero.guard_until = world.tick + 1
			count += _hits(world, hero, file, "compound", vest)
	print("Hero damage reference: %d measured hits" % count)
	quit(0)


static func _load(db: GameDB, file: String, vest: bool) -> SimWorld:
	var state := CampaignCodec.decode(
		FileAccess.get_file_as_string(FIXTURES + file + ".json"), db, false, true
	)
	if state == null or not state.verified or not state.audit().is_empty():
		return null
	if vest and not HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db).is_empty():
		return null
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		return null
	if not CampaignBattle.begin(state, state.phase == CampaignState.Phase.NIGHT):
		return null
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


static func _hits(world: SimWorld, hero: SimSquad, file: String, scope: String, vest: bool) -> int:
	var actor := hero.members[0]
	var hp := actor.hp
	for raw: int in DAMAGES:
		# Restore the same living victim before each independent nonfatal hit.
		actor.hp = hp
		Combat.apply_damage(world, actor, raw, actor.pos)
		print(
			(
				"DAMAGE %s %s %d %d %d %d %d %d %s %d %d"
				% [
					file,
					scope,
					int(vest),
					raw,
					world.supplies.armor,
					hero.drill.guard_percent,
					hero.drill.armor,
					int(hero.guard_until > world.tick),
					str(world.db.rules.combat.guard_damage_factor),
					world.db.rules.heroes.champion_ward_percent,
					hp - actor.hp
				]
			)
		)
	return DAMAGES.size()
