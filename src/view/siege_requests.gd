class_name SiegeRequests
extends RefCounted
## Siege orders from the panels and the field, held until the frame may touch the world:
## between campaign battles they become paid fortification work (CampaignFlow.fortify),
## during a battle replayable commands. Also holds the field building mode (BuildPlacement).

const ACTION := SiegeCommand.Action

var pending: Array[SiegeCommand] = []
var placing := BuildPlacement.new()
var history: FrameHistory


## Queues an order from the siege panel or the wall popup; true when it builds something.
func request(
	operation: SiegeCommand.Action,
	target: int,
	profile: StringName,
	site: int,
	squads: PackedInt32Array
) -> bool:
	if operation not in [ACTION.REPAIR, ACTION.REPAIR_TOWER, ACTION.REPAIR_FIELD_WALL]:
		placing.cancel()
	var command := SiegeCommand.create(0, operation, target, squads, profile)
	command.spot = site
	pending.append(command)
	return (
		operation in SiegeCommand.PREPARATION_ACTIONS
		or operation in [ACTION.REPAIR, ACTION.DEMOLISH]
	)


## Queues the armed field work at [param canvas_point]; false when nothing is armed.
func place(world: SimWorld, canvas_point: Vector2) -> bool:
	if not placing.active or world.siege == null:
		return false
	pending.append(placing.command(world, canvas_point))
	return true


## Sends the queued orders. True when fortification work changed the keep between battles
## (the preparation world must then be rebuilt).
func flush(world: SimWorld, campaign: CampaignFlow, story: bool, submit: Callable) -> bool:
	var preparing := story and campaign.state.can_manage()
	var changed := false
	for command in pending:
		command.tick = world.tick + 1
		if preparing:
			var applied := campaign.fortify(world, command)
			if applied:
				changed = true
			if history != null:
				if command.operation == ACTION.MOUNT:
					history.event(FrameHistory.Event.MOUNT_REQUEST)
				else:
					history.event(
						FrameHistory.Event.ACCEPTED if applied else FrameHistory.Event.REJECTED
					)
		else:
			submit.call(command)
	pending.clear()
	return changed
