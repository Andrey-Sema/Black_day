extends RefCounted
## Copy for the strategic chart. Only the facade owns orders and durable state.


func clock(campaign: StrategicCampaign, elapsed: float) -> String:
	var now := campaign.snapshot.turn.minute() + floori(elapsed)
	var time_of_day := now % StrategicTurn.DAY_MINUTES
	var result := (
		tr("Week %d · Day %d · %02d:%02d")
		% [
			now / StrategicTurn.WEEK_MINUTES + 1,
			now / StrategicTurn.DAY_MINUTES + 1,
			time_of_day / 60,
			time_of_day % 60
		]
	)
	if campaign.snapshot.evacuation != null:
		result += (
			" · "
			+ (
				tr("Campaign day %d")
				% (campaign.snapshot.evacuation.source_day + now / StrategicTurn.DAY_MINUTES + 1)
			)
		)
	return result


func roster(campaign: StrategicCampaign, rows: Array[Dictionary]) -> PackedStringArray:
	var fit := 0
	var wounded := 0
	var lines := PackedStringArray()
	for row: Dictionary in rows:
		fit += DataConvert.to_int(row["fit"])
		wounded += (row["wounded"] as Array).size()
		lines.append(StrategicRetinueText.squad(row, campaign.chapter.db))
	var summary := (
		tr("%s · %d fit / %d wounded")
		% [tr(campaign.chapter.army_name(campaign.chapter.army)), fit, wounded]
	)
	return PackedStringArray(
		[summary, "\n".join(lines) if not lines.is_empty() else tr("No soldiers in the column.")]
	)


func march(
	campaign: StrategicCampaign, destination: String, preview: Dictionary, compact: bool
) -> String:
	var target := tr(campaign.chapter.place(destination))
	if preview.is_empty():
		return "%s\n%s" % [target, tr("The column cannot march there now.")]
	var lines := PackedStringArray([target])
	if not compact:
		var names := PackedStringArray()
		for node: String in preview["route"] as PackedStringArray:
			names.append(tr(campaign.chapter.place(node)))
		lines.append(" → ".join(names))
	var cost := DataConvert.to_int(preview["minutes"])
	lines.append(
		(
			tr("March: %d d %02d h %02d m · arrival day %d")
			% [cost / StrategicTurn.DAY_MINUTES, (cost / 60) % 24, cost % 60, preview["day"]]
		)
	)
	var mission := str(preview["mission"])
	if not mission.is_empty():
		lines.append(tr("Stops for battle: %s") % mission_name(campaign, mission))
	return "\n".join(lines)


func mission_name(campaign: StrategicCampaign, id: String) -> String:
	var mission: Dictionary = campaign.chapter.db.story.nodes.get(id, {})
	return tr(str(mission.get("name", "")))


func refusal(problem: String, retinue: StrategicMapRetinue) -> String:
	# A save error may append platform-specific diagnostics. Don't show internal IDs.
	var message := problem.get_slice(" (", 0)
	var advice := retinue.march_advice() if message == "the army cannot march now" else ""
	if not advice.is_empty():
		return advice
	if (
		message
		in [
			"no way there",
			"the army cannot march now",
			"the calendar stands still",
			"the battle was not admitted",
			"no battle is waiting"
		]
	):
		return tr(message)
	return tr("The action was refused. Your strategic save was not changed.")
