extends RefCounted
## Read-only presentation of the facade's existing readiness and recruitment
## quotes. A context action either opens the real paid panel or requests calendar
## time; it never changes troops, money or battle state.

var button := Button.new()
var kind := ""
var wait_minute := -1
var fight_ready := true
var message := ""


func bind(campaign: StrategicCampaign, preview: Dictionary, compact: bool) -> void:
	kind = ""
	wait_minute = -1
	fight_ready = true
	message = ""
	var pending := campaign.snapshot.pending_request()
	var status: Dictionary
	var admitted := false
	var problem := ""
	if pending != null:
		if campaign.snapshot.active_request != null or campaign.has_pending_defeat():
			return
		var offer := campaign.retinue_offer()
		fight_ready = (
			not DataConvert.to_bool(offer.get("enabled"))
			or DataConvert.to_bool(offer.get("can_prepare"))
		)
		if fight_ready:
			return
		status = campaign.readiness()
		problem = "no_fit"
	else:
		if preview.is_empty():
			return
		status = preview.get("readiness", {})
		admitted = DataConvert.to_bool(preview.get("admitted"))
		problem = str(preview.get("problem", ""))
		if not DataConvert.to_bool(status.get("enabled")):
			return
	if (
		admitted
		and (DataConvert.to_int(status.get("fit")) > 0 or str(preview["mission"]).is_empty())
	):
		return
	var lines := PackedStringArray()
	var current: Dictionary = status.get("current_recruit", {})
	var stop_quote: Dictionary = status.get("stop_recruit", {})
	var training := DataConvert.to_int(status.get("training_day", -1))
	var recovery := DataConvert.to_int(status.get("recovery_day", -1))
	var gold := DataConvert.to_int(status.get("gold"))
	var income := DataConvert.to_int(status.get("next_dawn_gold"))
	if problem == "training":
		lines.append(tr("Training completes on day %d.") % training)
	elif DataConvert.to_int(status.get("fit", -1)) == 0:
		lines.append(tr("No fit squads."))
		var here := str(status.get("node", ""))
		var stop := str(status.get("stop", ""))
		if not admitted and not here.is_empty():
			lines.append(_recruit_line(campaign, here, current, gold))
		if pending == null and stop != here and not stop.is_empty():
			lines.append(_recruit_line(campaign, stop, stop_quote, gold))
		if recovery > 0:
			lines.append(tr("Recovery on day %d.") % recovery)
		if not admitted and pending == null and income > 0 and _needs_gold(current, stop_quote):
			lines.append(tr("Next dawn: +%d gold.") % income)
	elif not admitted:
		lines.append(tr("the army cannot march now"))
	message = (" · " if compact else "\n").join(lines)
	# Even a legal onward march can arrive without fit troops. In that case the
	# destination quote is advice, not a forced purchase or a substitute battle.
	if admitted:
		return
	if DataConvert.to_int(status.get("fit", -1)) == 0 and DataConvert.to_bool(current.get("ok")):
		kind = "muster"
		button.text = tr("Retinue reinforcements") + " · " + tr("%d gold") % current["gold"]
		button.tooltip_text = tr("Retinue reinforcements")
	elif pending == null and problem in ["no_fit", "training"]:
		var day := campaign.snapshot.turn.day()
		var candidate := _next_benefit(day, training, recovery, income, current, stop_quote)
		var end_of_week := (
			campaign.snapshot.turn.week() * StrategicTurn.WEEK_MINUTES / StrategicTurn.DAY_MINUTES
			+ 1
		)
		# Beyond this week the player retains the ordinary explicit calendar.
		# Do not label a full week jump as an exact recovery if it stops sooner.
		if candidate > day and candidate <= end_of_week:
			kind = "wait"
			wait_minute = (candidate - 1) * StrategicTurn.DAY_MINUTES
			button.text = tr("Wait until day %d") % candidate
			button.tooltip_text = tr("Wait stops at required events.")


func _recruit_line(
	campaign: StrategicCampaign, node: String, quote: Dictionary, gold: int
) -> String:
	var name := tr(campaign.chapter.place(node))
	var cost := DataConvert.to_int(quote.get("gold"))
	var problem := str(quote.get("problem", ""))
	if DataConvert.to_bool(quote.get("ok")):
		return tr("Replenishment at %s: %d gold.") % [name, cost]
	if problem == "base_gold":
		return tr("Replenishment at %s: %d gold (short %d).") % [name, cost, maxi(0, cost - gold)]
	if problem == "base_full":
		return name + ": " + tr("No vacant retinue slot.")
	return tr("Replenishment unavailable at %s.") % name


static func _needs_gold(current: Dictionary, stop: Dictionary) -> bool:
	return current.get("problem") == "base_gold" or stop.get("problem") == "base_gold"


static func _next_benefit(
	day: int, training: int, recovery: int, income: int, current: Dictionary, stop: Dictionary
) -> int:
	var dates: Array[int] = []
	for date: int in [training, recovery]:
		if date > day:
			dates.append(date)
	if income > 0 and _needs_gold(current, stop):
		dates.append(day + 1)
	return DataConvert.to_int(dates.min()) if not dates.is_empty() else -1
