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


## Territory is already public on the chart; this persistent selection readout
## gives touch users the same facts without a hover, not the enemy's stock/orders.
static func ownership(player: String, actor: String) -> String:
	if actor == player:
		return str(TranslationServer.translate("Our holdings"))
	if actor == "union":
		return str(TranslationServer.translate("Union"))
	if actor.is_empty():
		return str(TranslationServer.translate("No recorded owner"))
	var translated := str(TranslationServer.translate(actor))
	return (
		translated
		if translated != actor
		else str(TranslationServer.translate("Other recorded owner"))
	)


static func place_summary(campaign: StrategicCampaign, destination: String) -> String:
	var title := str(TranslationServer.translate(campaign.chapter.place(destination)))
	if title.is_empty():
		return ""
	var holdings := campaign.snapshot.estate.holdings
	var site := holdings.site_at(destination)
	if site.is_empty():
		return title + " · " + str(TranslationServer.translate("No recorded owner"))
	var controller := holdings.controller_of(site)
	var owner := holdings.title_of(site)
	var lines := PackedStringArray(
		[
			(
				title
				+ " · "
				+ (
					str(TranslationServer.translate("Current control: %s"))
					% ownership(campaign.chapter.player, controller)
				)
			)
		]
	)
	if owner != controller:
		lines.append(
			(
				str(TranslationServer.translate("Legal owner: %s"))
				% ownership(campaign.chapter.player, owner)
			)
		)
	return "\n".join(lines)


func route(
	campaign: StrategicCampaign, destination: String, preview: Dictionary, compact: bool
) -> String:
	var pending := campaign.snapshot.pending_request()
	var message := ""
	if pending != null:
		message = tr("Battle waiting: %s") % mission_name(campaign, pending.mission_id)
	elif StrategicMapPreview.moving(campaign):
		message = tr("The column is on the road. Let the calendar run.")
	elif campaign.at_goal():
		message = tr("Chapter destination reached.")
	elif destination.is_empty():
		return tr("Choose a place on the map to plan a march.")
	else:
		return march(campaign, destination, preview, compact)
	var selected := place_summary(campaign, destination)
	return message if selected.is_empty() else selected + "\n" + message


func march(
	campaign: StrategicCampaign, destination: String, preview: Dictionary, compact: bool
) -> String:
	var target := place_summary(campaign, destination)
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
