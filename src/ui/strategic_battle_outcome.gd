class_name StrategicBattleOutcome
extends PanelContainer
## Presents a committed result or a durable pending-defeat quote. It cannot settle anything.
signal chosen(action: StringName, token: String)

const Layout = preload("res://src/ui/strategic_retinue_layout.gd")
const READOUT = preload("res://src/ui/strategic_map_readout.gd")

var _layout := Layout.new()
var _title: Label
var _outcome_icon := Layout.picture_box(30.0)
var _summary := Label.new()
var _notice := Label.new()
var _detail := RichTextLabel.new()
var _confirm := Button.new()
var _retry := Button.new()
var _retreat := Button.new()
var _recover := Button.new()
var _token: String


func _init() -> void:
	hide()
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(_layout)
	_layout.frame_limit = Vector2(760.0, 490.0)
	_layout.use_window_safe_area = true
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_layout.frame.add_child(body)
	_title = Layout.heading(body, "", 28, "", _outcome_icon)
	_set_emblem("risk")
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.add_theme_font_size_override("font_size", 20)
	_summary.add_theme_color_override("font_color", UiTheme.GOLD)
	body.add_child(_summary)
	_summary.hide()
	_detail.fit_content = false
	_detail.custom_minimum_size.y = 48.0
	_detail.size_flags_vertical = SIZE_EXPAND_FILL
	_detail.scroll_active = true
	_detail.selection_enabled = true
	_detail.add_theme_font_size_override("normal_font_size", 17)
	body.add_child(_detail)
	StrategicRetinuePanel._wrap(_notice)
	_notice.add_theme_color_override("font_color", Color("eb9b82"))
	body.add_child(_notice)
	_notice.hide()
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	body.add_child(row)
	_button(row, _confirm, "Return to strategic map", &"return")
	_button(row, _retry, "Retry strategic battle", &"retry")
	_button(row, _retreat, "Confirm retreat", &"retreat")
	_button(row, _recover, "Restore last verified checkpoint", &"recover")
	for primary: Button in [_confirm, _retry, _recover]:
		UiTheme.primary(primary)


func _ready() -> void:
	# BattleSession mounts the old small outcome panel at the center after adding it.
	# Fill that same modal backdrop; the shell owns the actual card and its safe area.
	if get_parent() is Control:
		_cover_backdrop.call_deferred()


func _cover_backdrop() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _button(row: Container, button: Button, caption: String, action: StringName) -> void:
	button.text = caption
	button.custom_minimum_size.y = Layout.TOUCH_HEIGHT
	button.add_theme_font_size_override("font_size", 16)
	button.pressed.connect(func() -> void: chosen.emit(action, _token))
	row.add_child(button)


func _set_emblem(key: String) -> void:
	var texture := Layout.art(key)
	if texture == null and key != "risk":
		texture = Layout.art("risk")
	_outcome_icon.texture = texture
	_outcome_icon.visible = texture != null


## A proposed loss quote or a previously retained receipt is not a verdict.
## Use only the actual authenticated terminal receipt and (for retreat) its
## durable settlement token and exact quote. Art never decides the result.
static func _result_emblem(campaign: StrategicCampaign, retreat_quote: Dictionary) -> String:
	var snapshot := campaign.snapshot
	var receipt := snapshot.receipt
	if (
		receipt == null
		or receipt.strategic == null
		or snapshot.active_request != null
		or snapshot.pending_defeat != null
		or snapshot.pending_request() != null
		or not receipt.matches(snapshot.run_id, snapshot.slot_id, snapshot.last_request())
	):
		return "risk"
	if not retreat_quote.is_empty():
		if (
			not receipt.succeeded()
			and not snapshot.retreat_token.is_empty()
			and str(retreat_quote.get("token", "")) == snapshot.retreat_token
			and StoryOperationRetreat.token(receipt) == snapshot.retreat_token
			and StoryOperationRetreat.quote(receipt) == retreat_quote
		):
			return "outcome_retreat"
		return "risk"
	return (
		"outcome_victory" if receipt.succeeded() and snapshot.retreat_token.is_empty() else "risk"
	)


## Historical view for the map's journal. It can show the previous settled
## operation while a new request is waiting, but never the active or proposed
## defeat. The live result modal retains its stronger current-request guard.
static func last_settled(campaign: StrategicCampaign) -> Dictionary:
	if campaign == null or campaign.snapshot == null:
		return {}
	var snapshot := campaign.snapshot
	var receipt := snapshot.receipt
	if (
		receipt == null
		or receipt.strategic == null
		or snapshot.turn == null
		or snapshot.turn.last_disposition() != "result"
		or not receipt.matches(snapshot.run_id, snapshot.slot_id, snapshot.last_request())
	):
		return {}
	var retreat := not snapshot.retreat_token.is_empty()
	var finance := receipt.strategic.funding_evidence()
	var originals := receipt.strategic.originals()
	if retreat:
		if receipt.succeeded():
			return {}
		finance = StoryOperationRetreat.quote(receipt)
		if finance.is_empty() or str(finance["token"]) != snapshot.retreat_token:
			return {}
		originals = StoryOperationRetreat.adjusted_originals(receipt)
	elif not receipt.succeeded():
		return {}
	return {
		"mission": receipt.request.mission_id,
		"retreated": retreat,
		"finance": finance,
		"people": _deployed_totals(originals),
	}


func show_result(campaign: StrategicCampaign, retreat_quote: Dictionary = {}) -> void:
	var receipt := campaign.snapshot.receipt
	var emblem := _result_emblem(campaign, retreat_quote)
	_set_emblem(emblem)
	_title.text = (
		tr("Strategic result unavailable")
		if emblem == "risk"
		else (tr("Retreat completed") if emblem == "outcome_retreat" else tr("Victory"))
	)
	var lines := PackedStringArray()
	var summary := ""
	if emblem != "risk":
		var evidence := receipt.strategic.funding_evidence()
		var finance := retreat_quote if not retreat_quote.is_empty() else evidence
		summary = (
			tr("Gold returned: %d · powder returned: %d")
			% [finance.get("gold_return", 0), finance.get("powder_return", 0)]
		)
		lines.append(
			tr("Gold committed: %d · spent: %d") % [evidence["gold_open"], evidence["gold_spent"]]
		)
		lines.append(
			(
				tr("Powder committed: %d · used: %d · lost: %d")
				% [evidence["powder_open"], evidence["powder_spent"], evidence["powder_lost"]]
			)
		)
		if not retreat_quote.is_empty():
			lines.append(
				(
					tr("Retreat losses: %d gold, %d powder, %d people")
					% [
						retreat_quote["gold_lost"],
						retreat_quote["powder_lost"],
						retreat_quote["people_lost"]
					]
				)
			)
			lines.append(
				(
					tr("Extra retreat losses: %d people, %d gold, %d powder")
					% [
						retreat_quote["people_extra_lost"],
						retreat_quote["gold_extra_lost"],
						retreat_quote["powder_extra_lost"]
					]
				)
			)
		# Show the settled original people, not the pre-penalty native survivors.
		# Escaped originals return recovering, just as the roster transaction does.
		var originals := (
			StoryOperationRetreat.adjusted_originals(receipt)
			if emblem == "outcome_retreat"
			else receipt.strategic.originals()
		)
		var people := _deployed_totals(originals)
		summary += (
			"\n"
			+ (
				tr("Deployed people returned: %d · recovering: %d · lost: %d")
				% [people["returned"], people["recovering"], people["lost"]]
			)
		)
		lines.append(tr("Deployed squads after settlement:"))
		var ids := originals.keys()
		ids.sort()
		for id: Variant in ids:
			var fact: Array = originals[id]
			lines.append(
				(
					tr("%s #%d: %d fit, %d wounded, %d escaped, %d lost")
					% [
						UiText.unit(StringName(str(fact[1]))),
						id,
						fact[3],
						fact[4],
						fact[5],
						fact[6]
					]
				)
			)
		var estate := campaign.snapshot.estate
		var site := estate.holdings.site_at(receipt.request.node_id)
		if not site.is_empty():
			lines.append(READOUT.place_summary(campaign, receipt.request.node_id))
		var roster: StrategicArmyRoster = estate.rosters.get(receipt.request.army_id)
		var retinue := DataConvert.to_bool(campaign.retinue_offer().get("enabled", false))
		if retinue:
			lines.append(
				(
					tr("Local squads hired: %d. They do not join the permanent retinue.")
					% receipt.strategic.paid_recruits().size()
				)
			)
			lines.append(tr("Permanent retinue after the operation:"))
		if roster != null:
			for row: Dictionary in roster.squads():
				if retinue and row["id"] in ids:
					lines.append(StrategicRetinueText.squad(row, campaign.chapter.db))
					continue
				var wounds: Array = row["wounded"]
				if not wounds.is_empty():
					var dates := PackedStringArray()
					for day: Variant in wounds:
						dates.append(str(DataConvert.to_int(day)))
					lines.append(
						(
							tr("%s #%d · recovery days: %s")
							% [
								UiText.unit(StringName(str(row["kind"]))),
								row["id"],
								", ".join(dates)
							]
						)
					)
		lines.append(
			(
				tr("Battle earnings: %d gold (not paid into the treasury).")
				% evidence["gold_local_credits"]
			)
		)
	else:
		lines.append(tr("No verified result is available here. Return to the strategic map."))
	_detail.text = "\n".join(lines)
	_token = ""
	_confirm.text = "Return to strategic map"
	_confirm.show()
	_retry.hide()
	_retreat.hide()
	_recover.hide()
	_present(summary, _confirm)


static func _deployed_totals(originals: Dictionary) -> Dictionary:
	var returned := 0
	var recovering := 0
	var lost := 0
	for value: Variant in originals.values():
		var fact: Array = value
		var needs_care := DataConvert.to_int(fact[4]) + DataConvert.to_int(fact[5])
		returned += DataConvert.to_int(fact[3]) + needs_care
		recovering += needs_care
		lost += DataConvert.to_int(fact[6])
	return {"returned": returned, "recovering": recovering, "lost": lost}


func show_defeat(quote: Dictionary) -> void:
	_set_emblem("risk")
	_title.text = tr("Defeat: choose your next step")
	_token = str(quote.get("token", ""))
	var lines := PackedStringArray(
		[tr("Retry from the same committed preparations, or retreat with the shown losses.")]
	)
	var summary := ""
	if quote.has("gold_lost") and quote.has("powder_lost") and quote.has("people_lost"):
		lines.append(
			tr("Retry starts day %d again; earlier days are not repeated.") % quote["local_day"]
		)
		if quote.has("gold_open") and quote.has("powder_open") and quote.has("people_open"):
			lines.append(
				(
					tr("At risk: %d gold, %d powder, %d people")
					% [quote["gold_open"], quote["powder_open"], quote["people_open"]]
				)
			)
		lines.append(
			(
				tr(
					(
						"Gold spent: %d · extra retreat loss: %d. "
						+ "Powder used or lost: %d · extra retreat loss: %d."
					)
				)
				% [
					quote["gold_native_lost"],
					quote["gold_extra_lost"],
					quote["powder_native_lost"],
					quote["powder_extra_lost"]
				]
			)
		)
		lines.append(tr("People returning if you retreat: %d") % quote["people_return"])
		summary = (
			tr("Retreat losses: %d gold, %d powder, %d people")
			% [quote["gold_lost"], quote["powder_lost"], quote["people_lost"]]
		)
		lines.append(
			(
				tr("Battle deaths: %d · wounded: %d · escaped: %d · extra retreat losses: %d")
				% [
					quote["people_native_lost"],
					quote["people_native_wounded"],
					quote["people_native_escaped"],
					quote["people_extra_lost"]
				]
			)
		)
		lines.append(
			(
				tr("If you retreat: %d gold and %d powder returned")
				% [quote["gold_return"], quote["powder_return"]]
			)
		)
		for row: Dictionary in quote.get("squads", []) as Array:
			lines.append(
				(
					tr("%s #%d · extra retreat loss %d · fit return %d · wounded return %d")
					% [
						UiText.unit(StringName(str(row["kind"]))),
						row["id"],
						(
							DataConvert.to_int(row["extra_fit"])
							+ DataConvert.to_int(row["extra_wounded"])
							+ DataConvert.to_int(row["extra_escaped"])
						),
						row["fit_return"],
						row["wounded_return"]
					]
				)
			)
	else:
		_token = ""
		lines.append(tr("The exact retreat quote is not available. No losses were applied."))
	_detail.text = "\n".join(lines)
	_confirm.hide()
	_retry.show()
	_retreat.show()
	_retreat.disabled = _token.is_empty()
	_recover.hide()
	_present(summary, _retry)


func secret_ending() -> void:
	_set_emblem("risk")
	_title.text = tr("Secret ending")
	_detail.text = tr(
		"You held the castle against the entire army. The author's ending text is pending."
	)
	_token = ""
	_confirm.text = "Back to main menu"
	_confirm.show()
	_retry.hide()
	_retreat.hide()
	_recover.hide()
	_present("", _confirm)


func show_refusal() -> void:
	_set_emblem("risk")
	_title.text = tr("Native battle stopped")
	_detail.text = tr(
		(
			"The battle cannot produce a verified strategic result. "
			+ "Your last checkpoint and reserve are kept."
		)
	)
	_token = ""
	_confirm.hide()
	_retry.hide()
	_retreat.hide()
	_recover.show()
	_present("", _recover)


func _present(summary: String, safe_focus: Button) -> void:
	_summary.text = summary
	_summary.visible = not summary.is_empty()
	_notice.text = ""
	_notice.hide()
	_detail.scroll_to_line(0)
	_layout.use_art()
	show()
	safe_focus.grab_focus()


func say_problem(text_value: String) -> void:
	_notice.text = tr(text_value)
	_notice.visible = not text_value.is_empty()
