extends SceneTree
## Diagnostic only. Test the real day gate separately from an isolated owner:
## never let a shadow success count as permission to enable a mission.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 23101
const UNIT := [
	"id",
	"team",
	"hp",
	"max_hp",
	"squad_id",
	"x",
	"y",
	"z",
	"vx",
	"vy",
	"target_id",
	"run",
	"still",
	"cooldown",
	"engaged",
	"state",
	"squad",
	"anchor_x",
	"anchor_y",
	"facing_x",
	"facing_y",
	"target_squad",
	"thought",
	"pass",
	"think",
	"settled",
	"contact",
	"shock",
	"fire",
	"mode",
	"order",
	"prev_x",
	"prev_y",
	"slow_until",
	"slow_factor"
]
const HEADER := [
	"version",
	"generation",
	"tick",
	"rng",
	"winner",
	"phase",
	"night_end",
	"leaves",
	"grate",
	"keep_hp",
	"held",
	"repair",
	"powder_hp",
	"powder_heat",
	"segments"
]


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Defense trials need the native extension")
		quit(2)
		return
	var db := GameDB.load_default(20)
	var args := OS.get_cmdline_user_args()
	var selected := PackedStringArray()
	var partition := Vector2i(0, 1)
	for arg in args:
		if arg.begins_with("--map="):
			var id := arg.trim_prefix("--map=")
			if not id in db.story.order or db.story.is_assault(id) or id in selected:
				printerr("Expected a different defense mission ID for each --map")
				quit(2)
				return
			selected.append(id)
		elif arg.begins_with("--shard="):
			var shard := _parse_shard(arg.trim_prefix("--shard="))
			if shard.y < 2 or partition.y != 1:
				printerr("Use one --shard=INDEX/COUNT (zero-based)")
				quit(2)
				return
			partition = shard
		elif arg != "--require-linden":
			printerr("Use --require-linden, --shard=INDEX/COUNT or repeat --map=<defense_id>")
			quit(2)
			return
	if not selected.is_empty() and partition.y != 1:
		printerr("Cannot combine --map and --shard")
		quit(2)
		return
	_matrix(db, selected, partition, args.has("--require-linden"))


static func _parse_shard(argument: String) -> Vector2i:
	var parts := argument.split("/")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i(0, 0)
	var index := parts[0].to_int()
	var count := parts[1].to_int()
	if index < 0 or index >= count or count > 52:
		return Vector2i(0, 0)
	return Vector2i(index, count)


func _matrix(
	db: GameDB, selected: PackedStringArray, partition: Vector2i, require_linden: bool
) -> void:
	var counts := {}
	var total := 0
	var ordinal := -1
	var covered := PackedStringArray()
	var verified := PackedStringArray()
	var failed := false
	for id: String in db.story.order:
		if db.story.is_assault(id):
			continue
		ordinal += 1
		if not selected.is_empty() and id not in selected:
			continue
		if ordinal % partition.y != partition.x:
			continue
		covered.append(id)
		var row := _case(db, id)
		var status := str(row.get("status", "error"))
		failed = failed or status == "error" or (row.get("admitted", false) and status != "matched")
		if DataConvert.to_bool(row.get("settled")):
			verified.append(id)
		counts[status] = DataConvert.to_int(counts.get(status, 0)) + 1
		total += 1
		print("DEFENSE ", JSON.stringify(row))
	print("MATRIX ", JSON.stringify({"counts": counts, "verified": verified}))
	if not selected.is_empty():
		# A targeted regression check must never pass if its requested map
		# merely refused the native owner.
		quit(int(failed or total != selected.size() or verified.size() != selected.size()))
		return
	var required := ["raven_keep", "cinder_yard"]
	if require_linden:
		required.append("linden_gate")
	for id: String in required:
		if id in covered and id not in verified:
			failed = true
	var expected := ceili(float(52 - partition.x) / partition.y)
	quit(int(failed or total != expected or ordinal + 1 != 52))


static func start_profile(db: GameDB, id: String) -> StoryProfile:
	var a := StoryProfile.new()
	# A lone predecessor unlocks the editor fixture but is not a legal save.
	var cursor := id
	while cursor != db.story.start:
		var parent := ""
		for prior: String in db.story.order:
			if cursor in db.story.next_after(prior):
				parent = prior
				break
		if parent.is_empty() or a.completed.has(parent):
			return null
		a.completed.insert(0, parent)
		cursor = parent
	return a


func _case(db: GameDB, id: String) -> Dictionary:
	var a := start_profile(db, id)
	if a == null:
		return {"id": id, "error": "missing route"}
	var row := {"id": id, "route": a.completed}
	if a.prepare(db, id) == null:
		return row
	var txt := StoryCodec.encode(a)
	row.save_sha256 = txt.sha256_text()
	var b := StoryCodec.decode(txt, db)
	if (
		b == null
		or not CampaignBattle.begin(a.battle, false)
		or not CampaignBattle.begin(b.battle, false)
	):
		return row
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(a.battle, db))
	var original := StoryCodec.encode(b)
	var trial := Day.new()
	row.seed = w.rng_seed
	row.difficulty = w.commander.difficulty
	row.oaths = w.commander.oaths
	row.admitted = trial.begin(b.battle, db, GEN)
	var owner := trial.session
	if not row.admitted:
		var probe := BattleSetup.from_replay(db, CampaignBattle.scenario(b.battle, db))
		owner = SiegeSession._begin_defense(probe, GEN, true)
	if original != StoryCodec.encode(b):
		return row
	if owner == null:
		row.status = "refused"
		row.reason = _reason(w)
		if row.reason == "barn_gold":
			row.barn_gold = w.siege.incidents.barn_gold
			row.extra_roles = _roles(w)
		return row
	_check(w, owner, row)
	if row.status == "matched" and row.admitted:
		row.settled = (
			CampaignBattle.settle(a.battle, w)
			and trial.settle(b.battle, GEN)
			and StoryCodec.encode(a) == StoryCodec.encode(b)
			and not trial.settle(b.battle, GEN)
		)
		if not row.settled:
			row.status = "settlement"
	return row


func _reason(w: SimWorld) -> String:
	if w.front != null:
		return "front:" + str(w.front.faction_id) + ":" + str(w.front.layout)
	if w.water != null:
		return "water"
	if w.opening == null and (w.commander.difficulty != 0 or w.commander.oaths != 0):
		return "ordinary_modifiers"
	if SiegeSession.Defense.configuration(w, true).is_empty():
		return "configuration"
	if w.siege.incidents.barn_gold:
		return "barn_gold"
	return "owner"


## Only for a declined candidate. Observe actual wave 1 on the isolated reference;
## do not remove the barn guard or synthesize substitute troops to force admission.
func _roles(w: SimWorld) -> PackedStringArray:
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	w.step()
	var missing := PackedStringArray()
	for squad in w.allied_squads(1):
		var kind := squad.def.id
		if kind not in SiegeSession.ADMITTED and str(kind) not in missing:
			missing.append(str(kind))
	return missing


func _check(w: SimWorld, owner: SiegeSession, row: Dictionary) -> void:
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var rec := Recorder.new()
	var trace := HashingContext.new()
	trace.start(HashingContext.HASH_SHA256)
	var events := 0
	var shots := 0
	var breaches := {}
	var east := 0
	var west := 0
	var f := w.siege.fortress
	for t in range(w.siege.assault_end + 1):
		if t > 0:
			w.step()
			if not owner.step():
				row.status = "stopped"
				row.tick = t
				return
		var expected := rec.capture(w, GEN)
		var actual := owner.snapshot()
		if expected != actual:
			row.status = "diverged"
			row.tick = t
			row.diff = diff(expected, actual)
			return
		trace.update(actual.to_byte_array())
		events += w.events.size()
		for m in w.siege.machines:
			shots = maxi(shots, m.shots)
		for segment in f.segments:
			if segment.hp <= 0 and not breaches.has(segment.index):
				breaches[segment.index] = t
		if t > 400 and t <= 1600 and f.ring != null:
			for u in w.units:
				if u.team == 1:
					east += int(absf(u.pos.x - f.x) < 120)
					west += int(absf(u.pos.x - f.ring.rear_x) < 120)
		if w.get_winner() != SimWorld.NO_WINNER:
			row.status = "matched"
			row.tick = t
			row.events = events
			row.max_machine_shots = shots
			row.breaches = breaches
			row.east_unit_ticks = east
			row.west_unit_ticks = west
			row.sha256 = trace.finish().hex_encode()
			return
	row.status = "unfinished"


static func diff(a: PackedInt64Array, b: PackedInt64Array) -> Dictionary:
	var at := 0
	while at < mini(a.size(), b.size()) and a[at] == b[at]:
		at += 1
	var d := {"offset": at, "a_size": a.size(), "b_size": b.size()}
	if at >= mini(a.size(), b.size()):
		d.field = "length"
		return d
	d.a = str(a[at])
	d.b = str(b[at])
	var start := HEADER.size() + a[14] * 2
	if at < HEADER.size():
		d.field = HEADER[at]
	elif at < start:
		d.field = (
			"section[%d].%s"
			% [(at - HEADER.size()) / 2, "hp" if (at - HEADER.size()) % 2 == 0 else "heat"]
		)
	elif at == start:
		d.field = "units.size"
	elif at <= start + UNIT.size() * a[start]:
		var col := (at - start - 1) % UNIT.size()
		d.unit = a[at - col]
		d.field = UNIT[col]
		if col in [5, 6, 7, 8, 9, 17, 18, 19, 20, 31, 32, 34]:
			d.a_float = a.slice(at, at + 1).to_byte_array().decode_double(0)
			d.b_float = b.slice(at, at + 1).to_byte_array().decode_double(0)
	else:
		d.field = "snapshot_tail"
	return d
