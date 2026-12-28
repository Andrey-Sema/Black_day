extends RefCounted
## Fixed, non-canonical scenes exercising the actual budgeted operation bridge.
## Both use the normal ABI97 owner and issue real accepted orders.

const Assault = preload("res://tools/qa/story_operation_assault/fixture.gd")
const Bot = preload("res://tools/act1_assault_bot.gd")
const DEFENSE := "story_demo_hold"
const FIRST_RESERVE := 8000
const SECOND_RESERVE := 500
const DEFENSE_POWDER := 37


static func defense_db() -> GameDB:
	var db := Assault.load_db()
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string("res://tools/qa/story_expansion/scenario.json")
	)
	var block: Dictionary = raw["operation_catalog"]
	var missions: Array = block["entries"]
	var authored: Dictionary = missions[0]
	authored["party"] = ["swordsman", "arquebusier", "arquebusier"]
	var calendar: Array = authored["calendar"]
	var order: Dictionary = calendar[0]
	order["clock"] = 120
	order["marches"] = [
		{"at": 1, "from": "east", "kind": "militia", "men": 8},
		{"at": 6, "from": "east", "kind": "halberdier", "men": 6},
	]
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH), db, JSON.stringify(block)
	)
	return db


## The existing paid player supplies candidates, but only the public bridge accepts
## and journals an order. A private runner is never used by this fixture.
static func paid_tick(battle: StoryOperationBattle, bot: Bot) -> bool:
	var world := battle.world()
	var cmd := bot._engine(world)
	if cmd == null and world.tick > 0:
		cmd = bot._hire(world)
	if cmd == null and world.tick >= bot._next_attack:
		cmd = bot._attack(world)
		bot._next_attack = world.tick + Bot.REORDER_TICKS
	var accepted := cmd != null and battle.queue(cmd)
	battle.step(1 if accepted else 6)
	return accepted


## One real hire and a deliberately small local attack. The rested army stays
## in camp. The battle eventually loses without refunding spent recruits.
static func lose_orders(battle: StoryOperationBattle, one_squad: int) -> bool:
	battle.step(1)
	if not battle.queue(AssaultPlayerCommand.hire(2, &"militia")):
		return false
	battle.step(2)
	var world := battle.world()
	var original: int = world.supplies.deployment.get(one_squad, 0)
	var allies := world.allied_squads(1)
	if original == 0 or allies.is_empty():
		return false
	var last: SimSquad = allies.back()
	if last.def.id != &"militia" or last.id == original:
		return false
	return battle.queue(
		AttackMoveCommand.create(
			world.tick + 1,
			PackedInt32Array([original, last.id]),
			world.siege.keep.point,
			FormationPlan.Arrangement.LINE
		)
	)


static func finish(battle: StoryOperationBattle, limit: int) -> StoryOperationResult:
	var world := battle.world()
	while world.tick < limit and world.get_winner() == SimWorld.NO_WINNER:
		var before := world.tick
		battle.step(mini(100, limit - world.tick))
		if world.tick <= before or world.cpp_failed:
			return null
	return battle.take_result() if world.cpp_ticks == world.tick else null
