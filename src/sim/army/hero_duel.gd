class_name HeroDuel
extends RefCounted
## One hero alone against one full enemy squad on an open field (tools/hero_duel.gd and the
## hero test, 0.18.0): the hero's level-1 strength without doctrine or drill.

const GAP: float = 360.0
const MAX_SECONDS: int = 180


class Result:
	extends RefCounted
	var won: bool = false
	var health_percent: int = 0
	var seconds: int = 0


## Full tier-5 squads the player can field (no specialists, heroes, orders or enemy-only units).
static func foes(db: GameDB) -> Array[StringName]:
	var result: Array[StringName] = []
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if def.tier != 5 or def.has_tag(&"hero") or def.has_tag(&"enemy_only"):
			continue
		if def.has_tag(&"specialist") or def.has_tag(&"civilian") or def.has_tag(&"order"):
			continue
		result.append(id)
	result.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return result


static func fight(db: GameDB, hero: StringName, foe: StringName, rng_seed: int) -> Result:
	# The General rides only under the army's rules (every battle of the game); on foot he
	# would be shot down before he got there.
	var mounted := hero == &"captain"
	var world := BattleSetup.open_field(
		db, rng_seed, {hero: 1}, {foe: 1}, GAP, BattleSetup.FIELD, mounted
	)
	var champion: SimUnit = null
	for unit in world.units:
		if unit.team == 0:
			champion = unit
	var result := Result.new()
	for tick in MAX_SECONDS * SimWorld.TICK_RATE:
		world.step()
		if world.get_winner() != SimWorld.NO_WINNER:
			break
	result.seconds = world.tick / SimWorld.TICK_RATE
	result.won = world.get_winner() == 0
	result.health_percent = (
		champion.hp * 100 / champion.max_hp if champion != null and champion.is_alive() else 0
	)
	return result
