class_name CampaignTrace
extends RefCounted
## The course of a campaign in the log, one line per event, so that a report tells what led to
## a bug without asking the player: every action of the preparations with its price or its
## refusal, what went into a battle and who runs it, and why a save did not open
## (docs/QUALITY.md, "Журнал"). Notes only: nothing reads them to decide.

const MAX_ARGUMENT: int = 60


## Before an action: what [method action] compares with. Empty without a campaign.
static func stocks(state: CampaignState) -> PackedInt64Array:
	if state == null:
		return PackedInt64Array()
	return PackedInt64Array([state.gold, state.powder, state.mana])


static func action(
	state: CampaignState,
	name: String,
	argument: String,
	done: bool,
	notice: String,
	before: PackedInt64Array
) -> void:
	Log.info("campaign", action_line(state, name, argument, done, notice, before))


## "day 2 MORNING build 4 tower: ok, gold 900 (-400)" or "...: refused, Not enough gold".
static func action_line(
	state: CampaignState,
	name: String,
	argument: String,
	done: bool,
	notice: String,
	before: PackedInt64Array
) -> String:
	var line := "%s %s %s: %s" % [_when(state), name, _short(argument), "ok" if done else "refused"]
	if not notice.is_empty():
		line += ", " + notice
	var now := stocks(state)
	if now.size() == before.size():
		for i in now.size():
			if now[i] != before[i]:
				var kind: String = ["gold", "powder", "mana"][i]
				line += ", %s %d (%+d)" % [kind, now[i], now[i] - before[i]]
	return line


## Once a battle of the campaign is handed to the C++ owner, or was refused.
static func battle(world: SimWorld, state: CampaignState, reason: String, usec: int) -> void:
	Log.info("campaign", battle_line(world, state, reason, usec))


static func battle_line(world: SimWorld, state: CampaignState, reason: String, usec: int) -> String:
	var men: Array[int] = [0, 0]
	for unit in world.units:
		if unit.is_alive():
			men[clampi(unit.team, 0, 1)] += 1
	var line := (
		"%s battle, seed %d: %d men in %d squads against %d"
		% [_when(state), world.rng_seed, men[0], world.squads.size(), men[1]]
	)
	if world.siege != null and world.siege.works != null:
		var works := world.siege.works
		line += (
			", %d buildings, %d wall towers, %d field towers, %d field traps"
			% [
				works.buildings.size(),
				world.siege.towers.size(),
				works.towers.size(),
				works.traps.size()
			]
		)
	if reason.is_empty():
		return line + "; C++ took it in %d ms" % (usec / 1000)
	# Admission's reason already includes the attempt's trace on the normal route. A raw
	# native trail could instead refer to a previous launch, command, or tick.
	line += "; C++ REFUSED: " + reason
	var detail := SiegeRefusal.text()
	return line + " [%s]" % detail if SiegeRefusal.noted() and detail not in reason else line


## A save that did not open, with the first field that was wrong.
static func unread(what: String) -> void:
	var why := CampaignCodec.trouble
	Log.warn("save", "%s did not open: %s" % [what, why if not why.is_empty() else "wrong routing"])


static func _when(state: CampaignState) -> String:
	if state == null:
		return "no campaign"
	var scene := state.story_id if not state.story_id.is_empty() else "campaign"
	return "%s day %d %s" % [scene, state.day, CampaignState.Phase.keys()[state.phase]]


## Orders of the workshop carry whole lists: the start is enough to recognize one.
static func _short(argument: String) -> String:
	var line := argument.replace("\n", " ")
	return line if line.length() <= MAX_ARGUMENT else line.left(MAX_ARGUMENT) + "…"
