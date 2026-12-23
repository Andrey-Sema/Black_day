class_name TestCommand
extends SimCommand
## The author's test mode (docs/TEST_MODE.md): gold for either side, columns against any wall,
## repairs and outcomes at any moment of a battle. The C++ owner carries it out
## (native/src/battle_trial.cpp). Refused outside a battle recorded as a trial, and a trial
## campaign is never verified. An ordinary order of the journal: a saved battle replays it.

## The owner's TrialKind, in the same order.
enum Kind { ENEMY_GOLD, STRIKE, PURSE, POWDER, REPAIR, HEAL, GUARD, SLAY, WIN, LOSE }
## The wall a STRIKE marches on: the owner's curtain::Run.
enum Front { EAST, NORTH, WEST, SOUTH }

const MOST_GOLD: int = 1000000
const DEFENSE_ONLY: Array[Kind] = [Kind.ENEMY_GOLD, Kind.STRIKE, Kind.REPAIR]

var order: Kind = Kind.ENEMY_GOLD
var amount: int = 0
var side: Front = Front.EAST


static func create(
	p_tick: int, kind: Kind, p_amount: int = 0, p_side: Front = Front.EAST
) -> TestCommand:
	var command := TestCommand.new()
	command.tick = p_tick
	command.order = kind
	command.amount = p_amount
	command.side = p_side
	return command


func get_kind() -> String:
	return "trial"


func validate(world: SimWorld) -> String:
	if not world.trial:
		return "only in the test mode"
	if world.cpp_generation == 0:
		return "needs a C++ battle"
	if order < 0 or order >= Kind.size() or side < 0 or side >= Front.size():
		return "unknown test order"
	if amount < 0 or amount > MOST_GOLD:
		return "amount outside 0..%d" % MOST_GOLD
	if world.assault_player != null and order in DEFENSE_ONLY:
		return "there are no enemy waves in an assault"
	if order == Kind.PURSE and amount > purse_room(world):
		return "the treasury is full"
	return ""


## What the player may still be given: a campaign treasury has a ceiling (economy.gold_limit).
static func purse_room(world: SimWorld) -> int:
	var limit := world.db.rules.economy.gold_limit
	if world.assault_player != null:
		return maxi(0, limit - world.assault_player.starting_gold)
	return maxi(0, limit - world.supplies.starting_gold) if world.supplies != null else 0


func apply(_world: SimWorld) -> void:
	pass  # the C++ owner's work; validate() keeps it out of a scripted battle


func to_dict() -> Dictionary:
	return {"type": get_kind(), "tick": tick, "kind": order, "amount": amount, "side": side}


static func from_dict(data: Dictionary) -> TestCommand:
	var kind := SquadCommand.read_int(data.get("kind"), -1)
	var wall := SquadCommand.read_int(data.get("side"), -1)
	if kind < 0 or kind >= Kind.size() or wall < 0 or wall >= Front.size():
		return null
	return create(
		SquadCommand.read_int(data.get("tick"), 0),
		kind as Kind,
		SquadCommand.read_int(data.get("amount"), -1),
		wall as Front
	)
