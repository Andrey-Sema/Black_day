# gdlint: disable=max-returns
extends RefCounted


## Diagnostics only on failure; every candidate below is detached and no second
## native owner is opened. Never admit the battle with a wider rule.
static func probe(campaign: StrategicCampaign, level: int) -> Dictionary:
	var result := {"trail": SiegeRefusal.text(), "native_note": SiegeRefusal.native()}
	var db := campaign.chapter.db
	var before := campaign.snapshot
	var proposed := StoryStrategicTransactions.commission(before)
	result["commission"] = proposed != null
	if proposed == null:
		return result
	var request := proposed.pending_request()
	var ready := campaign.chapter.prepare(request.mission_id, level)
	result["prepare"] = ready != null
	if ready == null:
		return result
	result["ready_audit"] = Array(ready.audit())
	var cloned := CampaignCodec.decode(CampaignCodec.encode(ready), db)
	result["codec"] = cloned != null
	if cloned == null:
		return result
	var supported := StoryOperationBattle._supported(cloned, request, db, true)
	result["supported"] = supported
	result["gold_limit"] = cloned.gold_limit()
	result["powder_cap"] = cloned.powder_cap()
	result["expedition_front"] = cloned.expedition_front
	if not supported:
		return result
	var funding := proposed.estate.funded_input(request)
	result["fund_gold"] = funding.get("gold")
	result["fund_powder"] = funding.get("powder")
	var manifest := StoryOperationBattle._fund_preparations(cloned, request, db, funding)
	result["funded"] = not manifest.is_empty()
	result["funded_audit"] = Array(cloned.audit())
	if manifest.is_empty():
		return result
	result["begin"] = CampaignBattle.begin(cloned, false)
	if not DataConvert.to_bool(result["begin"]):
		return result
	var replay := CampaignBattle.scenario(cloned, db)
	var field := BattleSetup.from_replay(db, replay)
	result["field"] = field.siege != null
	if field.siege != null:
		result["assault_player"] = field.assault_player != null
		result["funded_field"] = StoryOperationBattle._funded_field(cloned, field, manifest)
		result["squads0"] = field.allied_squads(0).size()
		result["squads1"] = field.allied_squads(1).size()
		result["map_west"] = field.siege.fortress.west_field
		result["map_back"] = (
			field.siege.fortress.ring.rear_sections().size()
			if field.siege.fortress.ring != null
			else 0
		)
		result["defense_active"] = field.commander != null
		if field.assault_player != null:
			result["enemy_budget"] = field.assault_player.enemy_budget
			result["field_gold"] = field.assault_player.starting_gold
			result["enemy_spent"] = field.assault_player.director.spent
			result["enemy_purse"] = field.assault_player.director.purse
			_packet_probe(field, result)
	return result


static func _packet_probe(field: SimWorld, result: Dictionary) -> void:
	var configuration := preload("res://src/sim/siege/siege_session_campaign.gd").configuration(
		field
	)
	var templates := preload("res://src/sim/siege/siege_session_ring.gd").fresh(
		field.db, field.rng_seed, field.army_balance, configuration
	)
	if templates == null:
		return
	templates.siege_tuning = field.siege_tuning
	templates.castle_balance = field.castle_balance
	var captured := preload("res://src/sim/siege/siege_session_roster.gd").capture(field, templates)
	if captured.is_empty():
		result["capture_problem"] = SiegeRefusal.text()
		return
	var guards := preload("res://src/sim/siege/siege_session_garrison.gd").encode(
		templates, captured.spawns as Array, configuration.get("garrison", [])
	)
	result["guards_len"] = guards.size()
	result["initial_len"] = (captured.initial as PackedFloat64Array).size()
	result["initial_header"] = Array((captured.initial as PackedFloat64Array).slice(0, 3))
	result["layout_west"] = SiegeLayout.capture(field.siege)[11]
	var directives := preload("res://src/sim/siege/siege_session_defense.gd").encode(field)
	result["defense_packet"] = Array(directives)
