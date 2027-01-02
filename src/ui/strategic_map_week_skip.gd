extends RefCounted
## Explicit fast-forward has one synchronous, authoritative dawn transaction per
## actual process frame. No worker, speculative snapshot, or coalesced save.
signal changed(active: bool)

var active := false
var _ticket := 0


func begin(
	host: Control,
	campaign: StrategicCampaign,
	allowed: Callable,
	pause: Callable,
	commit: Callable,
	scouting: Callable,
	timing: Vector2i
) -> void:
	if active or not DataConvert.to_bool(allowed.call(campaign)):
		return
	var tree := host.get_tree()
	if tree == null:
		return
	# The ordinary pause flush remains a separate synchronous transaction. If
	# it exposed a stop or refused a save, do not start or retry the week skip.
	var wanted := campaign.snapshot.turn.minute() + timing.x  # drawn whole minutes
	var previous_week := campaign.snapshot.turn.week()
	var was_scouting := DataConvert.to_bool(scouting.call())
	var already_goal := campaign.at_goal()
	pause.call()
	if (
		campaign.snapshot.turn.minute() < wanted
		or campaign.snapshot.turn.week() != previous_week
		or (was_scouting and not DataConvert.to_bool(scouting.call()))
		or (not already_goal and campaign.at_goal())
		or not DataConvert.to_bool(allowed.call(campaign))
	):
		return
	var finish := (
		campaign.snapshot.turn.minute()
		+ StrategicTurn.WEEK_MINUTES
		- campaign.snapshot.turn.minute() % StrategicTurn.WEEK_MINUTES
	)
	if timing.y >= 0:  # explicit absolute minute, or -1 for the week
		finish = mini(finish, timing.y)
	if finish <= campaign.snapshot.turn.minute():
		return
	active = true
	_ticket += 1
	var ticket := _ticket
	changed.emit(true)
	while _ticket == ticket and active and campaign.snapshot.turn.minute() < finish:
		await tree.process_frame
		if _ticket != ticket or not active:
			return
		if not is_instance_valid(host) or not DataConvert.to_bool(allowed.call(campaign)):
			break
		var before := campaign.snapshot.turn.minute()
		var to_dawn := StrategicTurn.DAY_MINUTES - before % StrategicTurn.DAY_MINUTES
		var requested := mini(finish - before, to_dawn)
		var scouting_before := DataConvert.to_bool(scouting.call())
		var was_at_goal := campaign.at_goal()
		commit.call(requested)
		if (
			_ticket != ticket
			or not active
			or campaign.snapshot.turn.minute() < before + requested
			or (scouting_before and not DataConvert.to_bool(scouting.call()))
			or (not was_at_goal and campaign.at_goal())
			or not DataConvert.to_bool(allowed.call(campaign))
		):
			break
	if _ticket == ticket and active:
		cancel()


## The completed dawn stays durable; all pending future steps are invalidated.
func cancel() -> void:
	if not active:
		return
	active = false
	_ticket += 1
	changed.emit(false)
