# gdlint: disable=max-returns
extends Node
## Run one legitimate fresh campaign start, never a sweep. Uses the real game
## admission and submission methods instead of a standalone C++ shadow.
const PIN := "702c81ef85d9ce8907b3c5f1d34cb8fc724081c4"
const Trials = preload("res://tools/siege_baseline/defense_trials.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const OrderCodec = preload("res://src/core/siege_live_orders.gd")
const FIELDS := [
	"type",
	"source_id",
	"source_team",
	"target_id",
	"from",
	"to",
	"amount",
	"ranged",
	"critical",
	"source_z",
	"target_z",
	"projectile_kind",
	"line",
	"plain",
	"priority",
	"wink"
]
var _scenes: Array[BattleSession] = []


func _ready() -> void:
	var row := _probe(OS.get_cmdline_user_args())
	row.code_commit = PIN
	var slot := "debug" if OS.has_feature("debug") else "release"
	var lib := "res://bin/libblackday.linux.template_%s.x86_64.so" % slot
	row.native_slot = slot
	row.native_binary_sha256 = FileAccess.get_sha256(lib) if FileAccess.file_exists(lib) else ""
	print("ACTS_QA ", JSON.stringify(row))
	for b in _scenes:
		_free_scene(b)
	get_tree().quit(1 if row.get("status") not in ["matched_t2", "matched_full"] else 0)


func _probe(args: PackedStringArray) -> Dictionary:
	var id := ""
	var check := "baseline"
	var prep := ""
	var full := false
	for arg: String in args:
		if arg.begins_with("--node=") and id.is_empty():
			id = arg.trim_prefix("--node=")
		elif arg.begins_with("--check="):
			check = arg.trim_prefix("--check=")
		elif arg.begins_with("--prepare="):
			prep = arg.trim_prefix("--prepare=")
		elif arg == "--full":
			full = true
		else:
			return {"status": "invalid_arguments"}
	var db := GameDB.load_default(20)
	if not db.story.nodes.has(id) or DataConvert.to_int(db.story.nodes[id]["act"]) > 3:
		return {"status": "invalid_arguments", "error": "Specify a single current Act I–III --node"}
	if (
		check
		not in [
			"baseline", "gate", "group", "fractional", "queued", "hero", "engine", "fractional-camp"
		]
	):
		return {"status": "invalid_arguments", "error": "Unknown --check"}
	if full and (id != "raven_keep" or check != "gate" or not prep.is_empty()):
		return {
			"status": "invalid_arguments",
			"error": "Only Raven Keep with --check=gate is the one full witness"
		}
	var row := {
		"id": id,
		"check": check,
		"preparation": prep,
		"requested_ticks": 2,
		"mode": "assault" if db.story.is_assault(id) else "defense"
	}
	var profile := Trials.start_profile(db, id)
	if profile == null or profile.prepare(db, id) == null:
		return _end(row, "invalid_fixture", "StoryProfile.prepare")
	var message := _prepare(profile, db, prep)
	if not message.is_empty():
		row.preparation_refusal = message
		return _end(row, "unverified", "Reference preparation was not available; no C++ evidence")
	var save := StoryCodec.encode(profile)
	var a := _scene(db, save, false)
	var b := _scene(db, save, true)
	if a == null or b == null:
		return _end(row, "invalid_fixture", "StoryCodec or CampaignBattle.begin")
	row["story_seed"] = profile.battle.seed_value
	row["battle_seed"] = a.world.rng_seed
	row["authored_oaths"] = profile.battle.oaths
	row["replay_oaths"] = CampaignBattle.scenario(a._campaign.state, db).setup.get("oaths")
	row["save_sha256"] = save.sha256_text()
	row["water"] = a.world.water != null
	row["front"] = "" if a.world.front == null else a.world.front.faction_id
	row["squads"] = a.world.squads.size()
	row["hired_buildings"] = b._campaign.state.buildings
	if a.runner.live != null:
		return _end(row, "invalid_fixture", "A unexpectedly acquired native owner")
	if b.runner.live == null:
		return _end(row, "runtime_refused", _diagnose(b))
	if b.world.cpp_failed or b.runner.live.display == null:
		return _end(row, "runtime_refused", "BattleSession._make_runner: presentation enable")
	var horizon := a.world.siege.assault_end if full else 2
	row.requested_ticks = horizon
	var event_count := 0
	var recorded := Checked.new()
	for t in range(horizon + 1):
		if a.world.cpp_ticks != 0 or b.world.cpp_ticks != t or b.world.cpp_failed:
			return _end(row, "diverged", "wrong simulation owner or failed native step", t)
		var left := recorded.capture(a.world, b._generation)
		var right := b.runner.live.owner.snapshot()
		if left != right:
			row.diff = Trials.diff(left, right)
			return _end(row, "diverged", "checked owner snapshot", t)
		if a.world.get_winner() != SimWorld.NO_WINNER or t == horizon:
			break
		if t == 0 and check != "baseline":
			var command := _choose(a.world, check)
			if command == null or not command.validate(a.world).is_empty():
				return _end(
					row, "invalid_fixture", "No legal reference command for this state", t + 1
				)
			var mirrored := SimCommand.from_dict(command.to_dict())
			var legal_b := mirrored.validate(b.world).is_empty()
			var packet := OrderCodec.encode(b.world, b.runner.live.owner, mirrored)
			row.command = command.to_dict()
			row.command_error_b = mirrored.validate(b.world)
			if not a._submit_order(command):
				return _end(row, "invalid_fixture", "Reference refused the ordinary order", t + 1)
			if not b._submit_order(mirrored):
				row.notice_b = b._campaign.notice
				row.checkpoint_unchanged = right == b.runner.live.owner.snapshot()
				var gate := "native accepts(packet) or world queue"
				if not legal_b:
					gate = "command.validate on native projection"
				elif packet.is_empty():
					gate = (
						"SiegeLiveOrders._defense: no codec"
						if row.mode == "defense"
						else "SiegeLiveOrders.encode: no codec"
					)
				return _end(row, "command_refused", gate, t + 1)
		a.runner.start(1)
		b.runner.start(1)
		var events_a := a._collect_battle_messages()
		var events_b := b._collect_battle_messages()
		if events_a.size() != events_b.size():
			row.counts = [events_a.size(), events_b.size()]
			return _end(row, "diverged", "event count", t + 1)
		for i in events_a.size():
			for field: String in FIELDS:
				if events_a[i].get(field) != events_b[i].get(field):
					row.diff = {
						"event": i,
						"field": field,
						"a": str(events_a[i].get(field)),
						"b": str(events_b[i].get(field))
					}
					return _end(row, "diverged", "event field", t + 1)
		event_count += events_a.size()
	row.events = event_count
	row.owner_ticks_a = a.world.cpp_ticks
	row.owner_ticks_b = b.world.cpp_ticks
	row.tick = a.world.tick
	if not full:
		row.status = "matched_t2"
		return row
	# One representative/full path, no save shortcuts or multiple missions.
	var sa := StoryCodec.decode(save, db)
	var sb := StoryCodec.decode(save, db)
	sa.battle = a._campaign.state
	sb.battle = b._campaign.state
	if (
		not CampaignBattle.settle(sa.battle, a.world)
		or not b.runner.live.settle(sb.battle, b.world)
		or StoryCodec.encode(sa) != StoryCodec.encode(sb)
		or b.runner.live.settle(sb.battle, b.world)
	):
		return _end(row, "diverged", "campaign settlement/duplicate refusal", a.world.tick)
	row.settlement_sha256 = StoryCodec.encode(sa).sha256_text()
	row.winner = a.world.get_winner()
	row.status = "matched_full"
	return row


func _scene(db: GameDB, save: String, native: bool) -> BattleSession:
	var profile := StoryCodec.decode(save, db)
	if profile == null or not CampaignBattle.begin(profile.battle, false):
		return null
	var b := BattleSession.new()
	_scenes.append(b)
	b.db = db
	b._campaign.state = profile.battle
	b.world = BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	b.experimental_assault = native
	b.experimental_defense = native
	if not native:
		b.world.native = null
		b.world.soldier_batch = null
		b.world.grid.target_mirror = null
	b.runner = b._make_runner()
	return b


func _prepare(profile: StoryProfile, db: GameDB, prep: String) -> String:
	if prep.is_empty():
		return ""
	var parts := prep.split(":")
	if parts.size() != 2:
		return "Expected --prepare=building|unit|doctrine:ID"
	match parts[0]:
		"building":
			return profile.battle.build(db, parts[1])
		"unit":
			return profile.battle.hire(db, StringName(parts[1]))
		"doctrine":
			return Doctrine.buy(profile.battle, db, parts[1])
	return "Unknown preparation"


func _choose(w: SimWorld, check: String) -> SimCommand:
	var assault := w.assault_player != null
	var allies := w.allied_squads(1 if assault else 0)
	if allies.is_empty():
		return null
	match check:
		"gate":
			for g in w.siege.fortress.gates:
				return SiegeCommand.create(
					1,
					(
						SiegeCommand.Action.CLOSE_GATE
						if g.leaves_open
						else SiegeCommand.Action.OPEN_GATE
					),
					g.index
				)
		"group":
			if allies.size() < 2:
				return null
			var ids := PackedInt32Array([allies[0].id, allies[1].id])
			var point := w.clamp_to_field((allies[0].anchor + Vector2(-35, 20)).round())
			return BattleOrders.new().click(w, ids, point, -1, false)
		"fractional", "queued":
			var ids := PackedInt32Array([allies[0].id])
			var point := (allies[0].anchor + Vector2(-35, 20)).round()
			if check == "fractional":
				point += Vector2(0.25, 0.5)
			return BattleOrders.new().click(w, ids, w.clamp_to_field(point), -1, check == "queued")
		"hero":
			for s in allies:
				if s.def.has_tag(&"hero"):
					return HeroCommand.create(1, s.id)
		"engine":
			for machine in w.siege.machines:
				var section := w.siege.fortress.gate_index
				if machine.profile.mode == &"access":
					section -= w.siege.fortress.lane_stride
				var c := AssaultPlayerCommand.order_engine(1, machine.id, section)
				if c.validate(w).is_empty():
					return c
		"fractional-camp":
			if not assault:
				return null
			var land := StoryFieldCamp.zone(w)
			for dy in range(65, int(land.size.y) - 65, 33):
				for dx in range(65, int(land.size.x) - 65, 33):
					var c := AssaultPlayerCommand.build_camp(
						1,
						&"workshop",
						(land.position + Vector2(dx, dy)).round() + Vector2(0.25, 0.5)
					)
					if c.validate(w).is_empty():
						return c
	return null


func _diagnose(b: BattleSession) -> String:
	var w := b.world
	var state := b._campaign.state
	if not state.story_assault and state.story_id in ["orchard_camp", "hollow_bank"]:
		return "SiegeLive._defense_day: state.story_id not in live-defense allowlist"
	if not ClassDB.class_exists(&"NativeSiegeSession"):
		return "extension missing: NativeSiegeSession"
	var kernel: Object = ClassDB.instantiate(&"NativeSiegeSession")
	if (
		kernel == null
		or not kernel.has_method("owner_version")
		or kernel.call("owner_version") != SiegeSession.VERSION
	):
		return "extension owner_version mismatch"
	if state.story_assault:
		if w.water != null:
			return "SiegeSession.Campaign.configuration: w.water is not null"
		if SiegeSession.Campaign.configuration(w).is_empty():
			return "SiegeSession.Campaign.configuration: fresh expedition guard; subcondition unclassified"
		return "SiegeSessionDay.begin/assault bootstrap refused; subcondition unclassified"
	var attempt := Day.new()
	if not attempt.begin(state, w.db, b._generation):
		return (
			"SiegeLive._defense_day: campaign owner's transaction.begin refused;"
			+ " subcondition unclassified"
		)
	var info := attempt.session.frame()
	if (
		not info.has("first_wave")
		or info.get("defense_revision") != 1
		or info.get("defense_display") != 1
	):
		return "SiegeLive._defense_day: first_wave/revision/display attestation refused"
	if info.snapshot != Checked.new().capture(w, b._generation):
		return "SiegeLive._defense_day: reconstructed opening snapshot refused"
	return "SiegeLive.open: projection/feed guard; subcondition unclassified"


func _end(row: Dictionary, status: String, reason: String, at := -1) -> Dictionary:
	row.status = status
	row.first_refusal = reason
	row.refusal_tick = at if at >= 0 else null
	return row


func _free_scene(b: BattleSession) -> void:
	# A detached BattleSession's preallocated HUD isn't in the scene tree.
	# Attach unparented HUD objects before freeing rather than counting them as game leaks.
	var h := b._hud
	for entry: Dictionary in h.get_property_list():
		if (DataConvert.to_int(entry.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var value: Variant = h.get(StringName(str(entry.name)))
		if value is Node:
			var child := value as Node
			if child.get_parent() == null:
				h.add_child(child)
	b.add_child(h)
	b.free()
