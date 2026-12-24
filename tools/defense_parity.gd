extends SceneTree
## Per-tick C++ owner against the frozen GDScript reference on the first day of a defense
## (docs/ACT1_CPP.md): prepares the scene as the campaign does, runs the scripted garrison's
## morning (StoryBot.prepare) and steps both battles, printing the first tick whose checked
## state differs and the field that differs (unit, event, tower, machine, trap or siege shot).
## Usage: godot --headless --path . -s res://tools/defense_parity.gd -- raven_keep [salt_road ...]
##   [--no-prep] (authored morning) [--build=market,smithy,post,basic,rest,crew] (instead of the
##   whole bot morning: buildings, StoryBot.post_unassigned_shooters, _basic, spend_rest, a crew)
##   a path to a signed morning (tests/sim/fixtures/*.json) instead of a scene plays that one
##   [--watch=SQUAD --at=TICK] (print that squad's soldiers on the ticks before TICK)
##   [--doctrines] (every doctrine learnt to its last rank)
##   [--completed=white_mill,...] (won scenes before it, instead of the whole route: as a test)
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 62431
const UNIT: Array[String] = [
	"id",
	"team",
	"hp",
	"max_hp",
	"squad",
	"x",
	"y",
	"z",
	"vx",
	"vy",
	"target",
	"run",
	"still",
	"cooldown",
	"engaged",
	"state",
	"sid",
	"ax",
	"ay",
	"fx",
	"fy",
	"tsquad",
	"thought",
	"pass",
	"think_now",
	"settled",
	"contact",
	"shock",
	"fire_mode",
	"mode",
	"order",
	"pax",
	"pay",
	"slow_until",
	"slow"
]
const REAL: Array[String] = ["x", "y", "z", "vx", "vy", "ax", "ay", "fx", "fy", "pax", "pay"]
const UNIT_WIDTH := 35
const SECTIONS: Array[String] = ["projectile", "corpse", "event", "tower", "machine", "trap"]
const WIDTHS: Array[int] = [14, 4, 14, 8, 19, 5]

## Won scenes before the one played (--completed=), instead of its whole route.
var _completed := PackedStringArray()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var db := GameDB.load_default(20)
	var args := OS.get_cmdline_user_args()
	var watch := -1
	var at_tick := 0
	var builds := PackedStringArray()
	for arg in args:
		if arg.begins_with("--completed="):
			_completed = arg.trim_prefix("--completed=").split(",", false)
		elif arg.begins_with("--watch="):
			watch = arg.trim_prefix("--watch=").to_int()
		elif arg.begins_with("--at="):
			at_tick = arg.trim_prefix("--at=").to_int()
		elif arg.begins_with("--build="):
			builds = arg.trim_prefix("--build=").split(",", false)
	for id: String in args:
		if id.ends_with(".json"):
			var text := FileAccess.get_file_as_string(id)
			var state := CampaignCodec.decode(text, db, false, true)
			_compare(
				db,
				id.get_file(),
				state,
				CampaignCodec.decode(text, db, false, true),
				watch,
				at_tick
			)
		elif not id.begins_with("--"):
			_scene(db, id, "--no-prep" in args, builds, watch, at_tick)
	quit()


func _scene(
	db: GameDB, id: String, bare: bool, builds: PackedStringArray, watch: int, at_tick: int
) -> void:
	var story := StoryProfile.new()
	story.completed = _completed if _completed.size() > 0 else _completed_before(db, id)
	story.prepare(db, id)
	if not bare:
		_morning(db, story.battle, builds)
	var other: StoryProfile
	if _completed.is_empty():
		story = StoryCodec.decode(StoryCodec.encode(story), db)
		other = StoryCodec.decode(StoryCodec.encode(story), db)
	else:
		# A hand-picked route may not pass the codec's route check: prepare twice, as tests do.
		other = StoryProfile.new()
		other.completed = _completed
		other.prepare(db, id)
		if not bare:
			_morning(db, other.battle, builds)
	_compare(db, id, story.battle, other.battle, watch, at_tick)


func _compare(
	db: GameDB, id: String, state: CampaignState, other: CampaignState, watch: int, at_tick: int
) -> void:
	if "--doctrines" in OS.get_cmdline_user_args():
		for branch: String in db.doctrine.ranks:
			state.doctrine[branch] = db.doctrine.ranks[branch].size()
			other.doctrine[branch] = db.doctrine.ranks[branch].size()
	CampaignBattle.begin(state, false)
	CampaignBattle.begin(other, false)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(other, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var trial := Day.new()
	if not trial.begin(state, db, GEN):
		print(id, ": refused at tick 0")
		return
	var rec := Recorder.new()
	if rec.capture(w, GEN) != trial.session.snapshot():
		print(id, ": tick 0 differs: ", _where(w, rec.capture(w, GEN), trial.session.snapshot()))
		return
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not trial.session.step():
			print(id, ": C++ step refused at tick ", tick, " gd winner=", w.get_winner())
			return
		var mine := rec.capture(w, GEN)
		var theirs := trial.session.snapshot()
		if watch > 0 and tick >= at_tick - 3 and tick <= at_tick:
			_trace(w, mine, theirs, watch)
		if mine != theirs:
			print(id, ": mismatch at tick ", tick, " ", _where(w, mine, theirs))
			return
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	print(id, ": match through tick ", w.tick, " winner=", w.get_winner())


func _morning(db: GameDB, state: CampaignState, builds: PackedStringArray) -> void:
	if builds.is_empty():
		StoryBot.prepare(db, state)
		return
	for kind in builds:
		match kind:
			"post":
				StoryBot.post_unassigned_shooters(db, state)
			"basic":
				StoryBot._basic(db, state)
			"rest":
				StoryBot.spend_rest(db, state)
			"crew":
				print("crew: ", CampaignSmithy.crew(state, 1))
			_:
				print("build ", kind, ": ", state.build(db, kind))


static func _completed_before(db: GameDB, id: String) -> PackedStringArray:
	var out := PackedStringArray()
	var cursor := id
	while cursor != db.story.start:
		var parent := ""
		for prior: String in db.story.order:
			if cursor in db.story.next_after(prior):
				parent = prior
				break
		if parent.is_empty():
			break
		out.insert(0, parent)
		cursor = parent
	return out


# gdlint: disable=max-returns
func _where(w: SimWorld, a: PackedInt64Array, b: PackedInt64Array) -> String:
	var i := 0
	while i < mini(a.size(), b.size()) and a[i] == b[i]:
		i += 1
	if i == mini(a.size(), b.size()):
		return "sizes gd=%d cpp=%d" % [a.size(), b.size()]
	var at := 15 + 2 * a[14] + 4 * w.siege.works.walls.size()
	if i < at:
		return "header[%d] gd=%d cpp=%d" % [i, a[i], b[i]]
	var n := a[at]
	if i == at:
		return "unit count gd=%d cpp=%d" % [a[i], b[i]]
	if i < at + 1 + n * UNIT_WIDTH:
		var u := w.units[(i - at - 1) / UNIT_WIDTH]
		var lines := "unit %d (%s team %d squad %d)" % [u.id, u.def.id, u.team, u.squad_id]
		var first := at + 1 + (i - at - 1) / UNIT_WIDTH * UNIT_WIDTH
		for f in UNIT_WIDTH:
			if a[first + f] != b[first + f]:
				lines += (
					"\n  %s gd=%s cpp=%s"
					% [UNIT[f], _value(UNIT[f], a[first + f]), _value(UNIT[f], b[first + f])]
				)
		return lines
	at += 1 + n * UNIT_WIDTH
	for k in SECTIONS.size():
		n = a[at]
		if i == at:
			return "%s count gd=%d cpp=%d" % [SECTIONS[k], a[i], b[i]]
		if i < at + 1 + n * WIDTHS[k]:
			var row := (i - at - 1) / WIDTHS[k]
			var first := at + 1 + row * WIDTHS[k]
			return (
				"%s %d field %d\n  gd  %s\n  cpp %s"
				% [
					SECTIONS[k],
					row,
					(i - at - 1) % WIDTHS[k],
					a.slice(first, first + WIDTHS[k]),
					b.slice(first, first + WIDTHS[k])
				]
			)
		at += 1 + n * WIDTHS[k]
	var shots := ""
	for p in w.siege.shots:
		shots += (
			"\n  gd shot kind=%d team=%d origin=%s point=%s start=%d hit=%d target=%d"
			% [p.kind, p.team, p.origin, p.point, p.start_tick, p.hit_tick, p.target_id]
		)
	return "siege shots (index %d after the traps)%s" % [i - at, shots]


func _trace(w: SimWorld, a: PackedInt64Array, b: PackedInt64Array, squad_id: int) -> void:
	var at := 15 + 2 * a[14] + 4 * w.siege.works.walls.size()
	if a.size() != b.size():
		return
	for k in a[at]:
		var i := at + 1 + k * UNIT_WIDTH
		if a[i + 4] != squad_id:
			continue
		print(
			(
				"t%d u%d gd(%.4f,%.4f anchor %.4f,%.4f) cpp(%.4f,%.4f anchor %.4f,%.4f) mode %d/%d state %d/%d"
				% [
					w.tick,
					a[i],
					_real(a[i + 5]),
					_real(a[i + 6]),
					_real(a[i + 17]),
					_real(a[i + 18]),
					_real(b[i + 5]),
					_real(b[i + 6]),
					_real(b[i + 17]),
					_real(b[i + 18]),
					a[i + 29],
					b[i + 29],
					a[i + 15],
					b[i + 15]
				]
			)
		)


static func _value(field: String, bits: int) -> String:
	return str(_real(bits)) if field in REAL else str(bits)


static func _real(bits: int) -> float:
	var buffer := PackedByteArray()
	buffer.resize(8)
	buffer.encode_s64(0, bits)
	return buffer.decode_double(0)
