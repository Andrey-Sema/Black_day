extends SceneTree
## Read-only compatibility probe for the existing, non-canonical eight-node draft catalog.
## First report its real schema compatibility. Then, ONLY when the shipped story is
## restricted to one act, project the draft into that act in memory. Keep all battle fields,
## seeds, routes, IDs and geometry (make each old implicit castle explicit).
## This tests battle mechanics under current Act I rules. It is NOT a later-act playthrough.
## No data file, campaign save, rewards or shipped scene graph is written.
## godot --headless --path . -s res://tools/qa/future_contract_probe.gd -- [--case=ID] [--strict]

const DRAFT := "res://tools/qa/native_campaign/fixtures/story-native-draft.json"
const RECIPES := "res://tools/qa/native_campaign/anchor_recipes.json"
const HISTORY := "res://tools/qa/acts_i_iii/matrix.json"
const Play = preload("res://tools/act1_play.gd")


func _initialize() -> void:
	var options := _options(OS.get_cmdline_user_args())
	if options.has("error"):
		printerr(options["error"])
		quit(2)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var raw := _read(DRAFT)
	var recipes := _read(RECIPES)
	var history := _read(HISTORY)
	if not db.is_valid() or raw.is_empty() or recipes.is_empty() or history.is_empty():
		printerr("missing or invalid shipped data or QA fixture")
		quit(1)
		return
	_inventory(db.story, history, recipes)
	var actual := StoryCatalog.parse(JSON.stringify(raw), db)
	print(
		(
			"FUTURE_CATALOG "
			+ (
				JSON
				. stringify(
					{
						"source": DRAFT,
						"status": "valid" if actual.errors.is_empty() else "invalid_catalog",
						"errors": actual.errors,
						"native_attempted": false,
					}
				)
			)
		)
	)
	# This is compatibility research, not an automatic migration of unsupported acts.
	var projected := project(raw, db.story)
	if projected.is_empty():
		printerr("the one-act compatibility projection is not applicable to this catalog")
		quit(1)
		return
	var catalog := StoryCatalog.parse(JSON.stringify(projected), db)
	if not catalog.errors.is_empty():
		print(
			(
				"FUTURE_PROJECTION "
				+ JSON.stringify({"status": "invalid_catalog", "errors": catalog.errors})
			)
		)
		quit(1)
		return
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
	):
		printerr("native owner library unavailable or incorrect version")
		quit(1)
		return
	var live := db.story
	db.story = catalog
	var requested := str(options["case"])
	if not requested.is_empty() and requested not in catalog.order:
		printerr("unknown draft case: " + requested)
		quit(2)
		return
	var totals := _probe_catalog(db, raw, requested)
	db.story = live
	print("FUTURE_TOTAL " + JSON.stringify(totals))
	var faults := (
		DataConvert.to_int(totals.get("setup_failed"))
		+ DataConvert.to_int(totals.get("owner_failed"))
	)
	if options["strict"]:
		faults += (
			DataConvert.to_int(totals.get("native_refused"))
			+ DataConvert.to_int(totals.get("construction_gap"))
		)
	quit(1 if faults else 0)


static func _options(args: PackedStringArray) -> Dictionary:
	var row := {"case": "", "strict": false}
	for arg: String in args:
		if arg == "--strict":
			row["strict"] = true
		elif arg.begins_with("--case=") and not arg.trim_prefix("--case=").is_empty():
			if not str(row["case"]).is_empty():
				return {"error": "select one case only"}
			row["case"] = arg.trim_prefix("--case=")
		else:
			return {"error": "invalid argument: " + arg}
	return row


static func _read(path: String) -> Dictionary:
	var value: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	return value as Dictionary if value is Dictionary else {}


static func _inventory(live: StoryCatalog, history: Dictionary, recipes: Dictionary) -> void:
	var retired := PackedStringArray()
	for entry: Dictionary in history.get("nodes", []) as Array:
		if str(entry["id"]) not in live.order:
			retired.append(str(entry["id"]))
	var template_absent := PackedStringArray()
	for row: Dictionary in recipes.get("maps", []) as Array:
		if str(row["template"]) not in live.order:
			template_absent.append(str(row["template"]))
	print(
		(
			"FUTURE_INVENTORY "
			+ (
				JSON
				. stringify(
					{
						"playable_story_nodes": live.order.size(),
						"prologue_nodes": live.prologue.size(),
						"supported_act_count": StoryCatalog.ACT_COUNT,
						"historical_nodes_absent": retired,
						"draft_templates_absent": template_absent,
						"draft_status": "authoring_fixture_not_canon",
					}
				)
			)
		)
	)


## Only envelope fields may change. The old catalog used its act as a castle ID
## when castle was omitted; remember that before replacing act. Do not infer
## missing objectives or faction roles from obsolete node names.
static func project(raw: Dictionary, live: StoryCatalog) -> Dictionary:
	if StoryCatalog.ACT_COUNT != 1 or live.act_opponents.size() != 1:
		return {}
	if not raw.get("entries") is Array:
		return {}
	var projected := raw.duplicate(true)
	projected["act_opponents"] = Array(live.act_opponents)
	for row: Dictionary in projected["entries"] as Array:
		if not row.has("castle"):
			row["castle"] = DataConvert.to_int(row.get("act"))
		row["act"] = 1
	return projected


func _probe_catalog(db: GameDB, raw: Dictionary, requested: String) -> Dictionary:
	var tally := {
		"checked": 0, "admitted": 0, "native_refused": 0, "setup_failed": 0, "owner_failed": 0
	}
	var generation := 99000
	for entry: Dictionary in raw["entries"] as Array:
		var id := str(entry["id"])
		if not requested.is_empty() and requested != id:
			continue
		generation += 1
		var row := _probe(db, entry, generation)
		var status := str(row["status"])
		tally[status] = DataConvert.to_int(tally.get(status)) + 1
		tally["checked"] = DataConvert.to_int(tally["checked"]) + 1
		if row["admission"] == "admitted":
			tally["native_started"] = DataConvert.to_int(tally.get("native_started")) + 1
		print("FUTURE_CONTRACT " + JSON.stringify(row))
	return tally


func _probe(db: GameDB, entry: Dictionary, generation: int) -> Dictionary:
	var id := str(entry["id"])
	var assault := db.story.is_assault(id)
	var row := {
		"id": id,
		"declared_act": entry["act"],
		"projected_act": 1,
		"castle": db.story.castle(id),
		"castle_origin": "explicit" if entry.has("castle") else "legacy_implicit_act",
		"mode": "assault" if assault else "defense",
		"scope": "act1_compatibility_only",
		"campaign_seed": entry["seed"],
		"status": "setup_failed",
		"detail": "",
		"tick": 0,
		"native_ticks": 0,
		"admission": "not_run",
	}
	var state := Play.new(db)._story_from_predecessor(id).prepare(db, id)
	if state == null:
		row["detail"] = "StoryProfile.prepare"
		return row
	if not assault:
		StoryBot.prepare(db, state)
	var save := CampaignCodec.encode(state)
	row["campaign_hash"] = save.sha256_text()
	state = CampaignCodec.decode(save, db, false, true)
	if state == null or not CampaignBattle.begin(state, false):
		row["detail"] = "CampaignCodec or CampaignBattle.begin: " + CampaignCodec.trouble
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world == null or world.siege == null:
		row["detail"] = "no siege world"
		return row
	_describe(row, state, world)
	var declared := {}
	for key: String in ["faction", "terrain", "layout", "weather", "objective", "boss"]:
		if entry.has(key):
			declared[key] = entry[key]
	row["declared_front"] = declared
	row["construction_gaps"] = feature_gaps(row)
	if world.commander != null and SiegeSession.Defense.Baron.leader(world.front):
		# A separate counterfactual world tests the guard, never admitted as a real battle.
		var diagnostic := BattleSetup.from_replay(db, replay)
		row["baron_guard_probe"] = _baron_guard(diagnostic)
	var runner := SimRunner.new(world, false)
	SiegeRefusal.clear()
	var admitted := (
		runner.begin_assault(state, generation)
		if assault
		else runner.begin_defense(state, generation)
	)
	if not admitted:
		row["status"] = "native_refused"
		row["admission"] = "refused"
		row["detail"] = SimRoute.refusal(world, true)
		return row
	row["admission"] = "admitted"
	runner.start(2)
	runner.collect()
	row["tick"] = world.tick
	row["native_ticks"] = world.cpp_ticks
	var faults := world.validate()
	if (
		world.cpp_failed
		or world.tick != 2
		or world.cpp_ticks != world.tick
		or not runner.live.stopped.is_empty()
		or not faults.is_empty()
	):
		row["status"] = "owner_failed"
		row["detail"] = runner.live.stopped if not runner.live.stopped.is_empty() else str(faults)
		return row
	row["status"] = (
		"admitted"
		if (row["construction_gaps"] as PackedStringArray).is_empty()
		else "construction_gap"
	)
	return row


static func _describe(row: Dictionary, state: CampaignState, world: SimWorld) -> void:
	row["battle_seed"] = world.rng_seed
	row["units"] = world.units.size()
	row["route_progress"] = state.days_before
	row["water"] = world.water != null
	row["actual_castle"] = (
		world.siege.fortress.ring.shape_id if world.siege.fortress.ring != null else 0
	)
	if world.commander != null:
		row["difficulty"] = world.commander.difficulty
		row["oaths"] = world.commander.oaths
		row["escalation"] = world.commander.escalation
		row["wave_count"] = world.commander.wave_count
		row["hard"] = world.commander.hard
		row["camp_day"] = world.commander.camp_day
		row["intel"] = world.commander.intel != null
		row["barn_gold"] = world.siege.incidents.barn_gold
		row["barn_bandits"] = world.siege.incidents.barn_bandits
		row["opening"] = "" if world.opening == null else world.opening.kind
		row["gate_passable"] = (
			world.siege.fortress.segments[world.siege.fortress.gate_index].passable()
		)
	if world.front != null:
		row["front"] = {
			"faction": world.front.faction_id,
			"terrain": world.front.terrain,
			"layout": world.front.layout,
			"weather": world.front.weather,
			"objective": world.front.objective,
			"boss": world.front.boss,
		}


## A native admission is not coverage of features which never reached the world.
## Keep the first refusal stage separate from this comparison.
static func feature_gaps(row: Dictionary) -> PackedStringArray:
	var gaps := PackedStringArray()
	if row["actual_castle"] != row["castle"]:
		gaps.append(
			"castle geometry: declared %s, actual %s" % [row["castle"], row["actual_castle"]]
		)
	var wanted := row["declared_front"] as Dictionary
	if not wanted.is_empty():
		if not row.has("front"):
			gaps.append("declared front is not installed")
		else:
			var actual := row["front"] as Dictionary
			for key: String in wanted:
				if wanted[key] != actual.get(key):
					gaps.append(
						(
							"front term %s: declared %s, actual %s"
							% [key, wanted[key], actual.get(key)]
						)
					)
		if wanted.get("terrain") in ["ford", "port"] and not row["water"]:
			gaps.append("declared ford/port has no water areas")
	return gaps


## The original Baron profile contains a route-escalation equality. Changing only
## that value on an isolated diagnostic world says whether it is the sole failed
## predicate for this case. It does not demonstrate valid C++ admission or battle equivalence.
static func _baron_guard(world: SimWorld) -> Dictionary:
	var original := world.commander.escalation
	var actual := SiegeSession.Defense.Baron.fits(world)
	world.commander.escalation = 16
	var historical := SiegeSession.Defense.Baron.fits(world)
	return {
		"scope": "counterfactual_predicate_only",
		"actual_escalation": original,
		"actual_fits": actual,
		"old_escalation": 16,
		"old_escalation_fits": historical,
	}
