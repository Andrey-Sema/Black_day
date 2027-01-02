extends SceneTree
const Play = preload("res://tools/act1_play.gd")
const SCENES := [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry"
]


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	print("PREFLIGHT_NATIVE ", SimRoute._session_version(), " expected ", SiegeSession.VERSION)
	for file: String in DirAccess.get_files_at("res://tests/sim/fixtures"):
		if not file.ends_with(".json"):
			continue
		var matched := false
		for scene: String in SCENES:
			if file.begins_with(scene + "_"):
				matched = true
		if not matched:
			continue
		var plain := FileAccess.get_file_as_string("res://tests/sim/fixtures/" + file)
		var state := CampaignCodec.decode(plain, db, false, true)
		if state == null:
			print(
				"SOURCE ",
				JSON.stringify(
					{"file": file, "status": "decode_red", "detail": CampaignCodec.trouble}
				)
			)
			continue
		var row := _check(state)
		row["file"] = file
		row["sha256"] = plain.sha256_text()
		print("SOURCE ", JSON.stringify(row))
	for scene: String in SCENES:
		var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
		if state == null:
			print("SOURCE_FRESH ", JSON.stringify({"scene": scene, "status": "prepare_red"}))
			continue
		var row := _check(state)
		row["sha256"] = CampaignCodec.encode(state).sha256_text()
		print("SOURCE_FRESH ", JSON.stringify(row))
	quit(0)


static func _check(state: CampaignState) -> Dictionary:
	var grants: Array[String] = []
	for row: Dictionary in state.ledger.entries:
		var reason := str(row["reason"])
		if reason.begins_with("test_") or reason.begins_with("trial_"):
			grants.append(reason)
	return {
		"scene": state.story_id,
		"day": state.day,
		"phase": state.phase,
		"challenge": state.challenge,
		"gold": state.gold,
		"seed": state.seed_value,
		"roster": state.roster.size(),
		"verified": state.verified,
		"audit": Array(state.audit()),
		"grants": grants,
		"status":
		(
			"usable"
			if state.verified and state.audit().is_empty() and grants.is_empty()
			else "excluded"
		)
	}
