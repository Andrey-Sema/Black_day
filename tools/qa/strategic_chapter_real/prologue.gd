# gdlint: disable=max-returns
extends Node
## Off-tree actual authored prologue diagnostic. No data, test funds, seeded roster,
## scripted receipts, reduced calendar or forced fortress damage.
const Defense = preload("res://tools/act1_defense_bot.gd")
const Preparation = preload("res://tools/qa/strategic_chapter_real/prologue_preparation.gd")
const HeroScreen = preload("res://tools/act1_hero_screen.gd")
const MISSION := "union_siege"
const PHASE := CampaignState.Phase
const SLOT := "road"
const LIGHT := -1
var db: GameDB
var story: StoryFlow
var campaign: CampaignFlow
var _run := ""
var _gen := 1001
var _accepted := 0
var _refused := 0
var _profile := "battery"
var _last_intercept := -1000
var _last_engine := -1000
var _retreat_sent: Dictionary[int, int] = {}


func _ready() -> void:
	call_deferred("_run_prologue")


func _run_prologue() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--prep="):
			_profile = arg.trim_prefix("--prep=")
	if _profile not in ["balanced", "battery"]:
		_fail("unsupported preparation policy")
		return
	_run = "real_chapter_%d" % OS.get_process_id()
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid() or not NativeBridge.enabled or not NativeBridge.available():
		_fail("catalog/native unavailable")
		return
	_log(
		"INPUT",
		{
			"run": _run,
			"level": LIGHT,
			"profile": _profile,
			"data_prologue": FileAccess.get_sha256("res://data/prologue.json"),
			"data_strategy": FileAccess.get_sha256("res://data/strategy_expanded.json"),
			"data_road": FileAccess.get_sha256("res://data/strategy_live_road.json"),
			"seed": db.story.nodes[MISSION]["seed"],
			"calendar": db.story.nodes[MISSION]["calendar"]
		}
	)
	story = StoryFlow.new()
	story.options = GameOptions.new()
	story.options.challenge = LIGHT
	story.bind(db)
	campaign = CampaignFlow.new()
	campaign.db = db
	if not story.enable_strategic_prologue(_run):
		_fail("cannot open isolated prologue")
		return
	# The authored optional exercise and errands may be declined. They are not fabricated wins.
	for optional: String in ["bruno_drill", "gang_hunt", "caravan"]:
		story.request("decline", optional)
		story.process(campaign)
		_log("OPTIONAL", {"declined": optional, "next": story.profile.prologue_scene(db.story)})
	if story.profile.prologue_scene(db.story) != MISSION:
		_fail("real prologue selection refused")
		return
	story.request("deploy", MISSION)
	if not story.process(campaign) or campaign.state == null:
		_fail("story deploy refused " + story.notice)
		return
	var prep := Preparation.new(db, _profile, _log)
	var state := campaign.state
	if state.day != 1 or state.duration < 1 or not state.strategic_prologue:
		_fail("wrong authored opening")
		return
	_log("OPEN", _state(state))
	for i in state.duration:
		state = campaign.state
		if state.day != i + 1 or state.phase != PHASE.MORNING:
			_fail("wrong day/morning")
			return
		prep.prepare(state)
		if _profile == "battery" and state.day == 1 and not prep.battery_ready:
			_fail("battery morning policy aborted before complete preparation")
			return
		if not state.audit().is_empty():
			_fail("invalid paid preparation: " + str(state.audit()))
			return
		story.sync(state, true)
		_log("PREPARED", _state(state))
		if SceneCalendar.quiet(state):
			# Actual production action: quiet day, full advance, dawn economy.
			if not campaign._advance(null):
				_fail("quiet day advance refused")
				return
			story.sync(campaign.state, true)
			_log("QUIET", _state(campaign.state))
			continue
		if state.day == state.duration:
			var amount := state.gold / 2
			var powder := mini(30, state.powder / 4)
			if not story.load_evacuation_cargo(campaign, amount, powder):
				_fail("cargo refused " + story.notice)
				return
			state = campaign.state
			_log("CARGO", {"gold": amount, "powder": powder, "committed": state.evacuation_cargo})
		if not _fight(state):
			return
		state = campaign.state
		if state.phase == PHASE.DEFEAT:
			_log(
				"ENDING", {"ending": "lost", "day": state.day, "verified": story.strategic_ending()}
			)
			get_tree().quit(1)
			return
		if state.day < state.duration:
			if state.phase != PHASE.NIGHT or not campaign._advance(null):
				_fail("after actual defense, no lawful next morning")
				return
			story.sync(campaign.state, true)
			_log("DAWN", _state(campaign.state))
	# The result must survive ordinary profile serialization before map opening.
	var reopened := StoryFlow.new()
	reopened.bind(db)
	if not reopened.enable_strategic_prologue(_run):
		_fail("profile reload refused")
		return
	var ending := reopened.strategic_ending()
	_log("ENDING", {"ending": ending, "day": campaign.state.day, "phase": campaign.state.phase})
	if ending == "held":
		_log("SECRET", {"verified": true, "no_road": true})
		get_tree().quit(0)
		return
	var evac := reopened.strategic_evacuation()
	if ending != "evacuated" or evac == null:
		_fail("no verified evacuation")
		return
	var chapter := StrategicChapter.load_default(db, true)
	var road := StrategicCampaign.begin_evacuated(chapter, _run, SLOT, evac)
	if road == null:
		_fail("verified road handoff refused")
		return
	road.challenge = LIGHT
	_log(
		"EVACUATED",
		{
			"gold": evac.gold,
			"powder": evac.powder,
			"civilians": evac.civilians,
			"people": evac.people,
			"source_day": evac.source_day,
			"cargo": evac.cargo,
			"road_gold": road.gold(),
			"road_powder": road.carried_powder(),
			"run": _run,
			"slot": SLOT,
			"retinue": road.retinue_offer()
		}
	)
	get_tree().quit(0)


func _state(s: CampaignState) -> Dictionary:
	return {
		"day": s.day,
		"phase": s.phase,
		"gold": s.gold,
		"powder": s.powder,
		"metal": s.metal,
		"fit": s.fit_count(),
		"squads": s.roster.size(),
		"keep": s.fort.get("keep_hp"),
		"seed": s.seed_value,
		"calendar_terms": SceneCalendar.terms(s, s.day),
		"ledger_entries": s.ledger.entries.size(),
		"audit": Array(s.audit())
	}


## One short-range response to an actual intruder. Keeps melee at the keep until
## the visible enemy approaches, never chases a prediction outside the walls.
func _keep_guard(runner: SimRunner, replay: Replay) -> bool:
	var w := runner.world
	if w.tick - _last_intercept < 100:
		return false
	var court := w.siege.fortress.courtyard_bounds()
	var keep := w.siege.keep.point
	var target: SimSquad
	var nearest := INF
	for enemy: SimSquad in w.allied_squads(1):
		if (
			enemy.is_alive()
			and not enemy.routed
			and enemy.wall_section < 0
			and court.has_point(enemy.anchor)
		):
			var dist := enemy.anchor.distance_squared_to(keep)
			if dist < nearest and dist < 580.0 * 580.0:
				nearest = dist
				target = enemy
	if target == null:
		return false
	var ids := PackedInt32Array()
	var defenders: Array[SimSquad] = []
	for own: SimSquad in w.allied_squads(0):
		if (
			own.is_alive()
			and not own.routed
			and not own.def.is_ranged()
			and not own.def.has_tag(&"hero")
			and not own.def.civilian
			and not own.autonomous_guard
			and own.wall_section < 0
			and court.has_point(own.anchor)
		):
			defenders.append(own)
	defenders.sort_custom(
		func(a: SimSquad, b: SimSquad) -> bool:
			return (
				a.anchor.distance_squared_to(target.anchor)
				< b.anchor.distance_squared_to(target.anchor)
			)
	)
	for own: SimSquad in defenders:
		if own.anchor.distance_squared_to(target.anchor) < 450.0 * 450.0:
			ids.append(own.id)
		if ids.size() >= 4:
			break
	if ids.is_empty():
		return false
	if _record(runner, replay, AttackMoveCommand.create(w.tick + 1, ids, target.anchor)):
		_last_intercept = w.tick
		return true
	return false


## Focus observed hostile engines using wall archers already in their firing range.
func _engine_focus(runner: SimRunner, replay: Replay) -> bool:
	var w := runner.world
	if w.tick - _last_engine < 100:
		return false
	for machine: SiegeMachine in w.siege.machines:
		if not machine.active() or machine.carried() or machine.hp <= 0:
			continue
		var ids := PackedInt32Array()
		for own: SimSquad in w.allied_squads(0):
			if (
				own.is_alive()
				and not own.routed
				and own.def.is_ranged()
				and own.wall_section >= 0
				and own.anchor.distance_to(machine.pos) < own.def.attack_range
			):
				ids.append(own.id)
		if not ids.is_empty():
			if _record(
				runner,
				replay,
				SiegeCommand.create(w.tick + 1, SiegeCommand.Action.ATTACK_ENGINE, machine.id, ids)
			):
				_last_engine = w.tick
				return true
	return false


func _fight(state: CampaignState) -> bool:
	if not campaign._advance(null) or state.phase != PHASE.ASSAULT:
		_fail("actual battle start refused")
		return false
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	_gen += 1
	SiegeRefusal.clear()
	if not runner.begin_defense(state, _gen):
		_fail("native day admission refused " + SimRoute.refusal(world, true))
		return false
	if world.cpp_generation != _gen or runner.live == null:
		_fail("not native")
		return false
	_accepted = 0
	_refused = 0
	_retreat_sent.clear()
	var bot := Defense.new(replay)
	var day := Defense.CampaignDay.new(replay)
	bot.hero_screen = HeroScreen.new()
	var started := Time.get_ticks_msec()
	var next_log := 0
	var cap := world.siege.assault_end + SimWorld.TICK_RATE * 100
	while runner.live.winner == SimWorld.NO_WINNER and world.tick < cap:
		var script := world.siege.scripted
		if script != null and script.open:
			_evacuate(runner, replay)
		else:
			if _profile == "battery":
				var guarding := _keep_guard(runner, replay)
				_engine_focus(runner, replay)
				bot.act(runner)
				if not guarding:
					bot.campaign_pulse(runner, day)
				bot.focus(runner)
			else:
				bot.act(runner)
				bot.campaign_pulse(runner, day)
				bot.focus(runner)
			_heroes(runner, replay)
		if world.tick >= next_log:
			_tick(runner, state.day)
			next_log = world.tick + 1200
		runner.start(20)
		runner.collect()
		if not runner.live.stopped.is_empty():
			_fail("owner stopped day=%d tick=%d %s" % [state.day, world.tick, runner.live.stopped])
			return false
	_tick(runner, state.day)
	var native_winner := runner.live.winner
	if native_winner not in [0, 1]:
		_fail("actual battle failed to reach terminal")
		return false
	var final_tick := world.tick
	var script_result := world.siege.scripted.ending()
	if not campaign.process(world, null, runner.live):
		_fail("native signed settlement rejected")
		return false
	story.sync(campaign.state, true)
	_log(
		"BATTLE",
		{
			"day": state.day,
			"winner": native_winner,
			"tick": final_tick,
			"script_end": script_result,
			"scene_end": state.scene_end,
			"phase": state.phase,
			"gold": state.gold,
			"fit": state.fit_count(),
			"keep": state.fort.get("keep_hp"),
			"accepted_orders": replay.commands.size(),
			"custom_accepted": _accepted,
			"custom_refused": _refused,
			"elapsed_ms": Time.get_ticks_msec() - started,
			"native": true,
			"audit": Array(state.audit())
		}
	)
	return true


func _record(runner: SimRunner, replay: Replay, cmd: SimCommand) -> bool:
	if cmd == null or not cmd.validate(runner.world).is_empty():
		return false
	if not runner.queue_command(cmd):
		_refused += 1
		if _refused < 8:
			_log(
				"REFUSAL",
				{"tick": runner.world.tick, "reason": runner.refusal, "command": cmd.to_dict()}
			)
		return false
	_accepted += 1
	replay.record(cmd)
	return true


func _heroes(runner: SimRunner, replay: Replay) -> void:
	var w := runner.world
	var reach := w.db.rules.heroes.reach
	for s: SimSquad in w.allied_squads(0):
		if (
			s.routed
			or not s.def.has_tag(&"hero")
			or s.support_ready > w.tick
			or s.members.is_empty()
		):
			continue
		var crowd := 0
		for u: SimUnit in w.units:
			if u.team != 0 and u.is_alive() and u.pos.distance_squared_to(s.anchor) < reach * reach:
				crowd += 1
		if crowd >= 4:
			_record(runner, replay, HeroCommand.create(w.tick + 1, s.id))


func _evacuate(runner: SimRunner, replay: Replay) -> void:
	var w := runner.world
	var fort := w.siege.fortress
	var script := w.siege.scripted
	for gate: SiegeSegment in fort.all_gates:
		if fort.outward(gate).dot(Vector2.LEFT) < 0.8 or gate.hp <= 0 or gate.captured:
			continue
		if not gate.leaves_open:
			_record(
				runner,
				replay,
				SiegeCommand.create(w.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
			)
		if not gate.grate_raised:
			_record(
				runner,
				replay,
				SiegeCommand.create(w.tick + 1, SiegeCommand.Action.RAISE_GRATE, gate.index)
			)
	# Individual company movement avoids an enormous formation and uses only ready, living actors.
	for s: SimSquad in w.allied_squads(0):
		if (
			not s.is_alive()
			or s.routed
			or w.tick - DataConvert.to_int(_retreat_sent.get(s.id, -1000)) < 200
		):
			continue
		if _record(
			runner,
			replay,
			MoveCommand.create(w.tick + 1, PackedInt32Array([s.id]), script.exit_point)
		):
			_retreat_sent[s.id] = w.tick


func _tick(runner: SimRunner, day: int) -> void:
	var w := runner.world
	var friendlies := 0
	var enemies := 0
	var courtyard := 0
	var fort := w.siege.fortress
	for u: SimUnit in w.units:
		if not u.is_alive():
			continue
		if u.team == 0:
			friendlies += 1
		else:
			enemies += 1
			if fort.courtyard_bounds().has_point(u.pos):
				courtyard += 1
	var gates: Array = []
	for gate: SiegeSegment in fort.all_gates:
		gates.append([gate.index, gate.hp, gate.max_hp, gate.captured])
	var script := w.siege.scripted
	_log(
		"TICK",
		{
			"day": day,
			"tick": w.tick,
			"end": w.siege.assault_end,
			"keep": w.siege.keep.hp,
			"own": friendlies,
			"enemy": enemies,
			"enemy_court": courtyard,
			"powder": w.supplies.powder,
			"gates": gates,
			"away": script.away,
			"needed": script.needed(),
			"people": script.people,
			"exit_open": script.open,
			"winner": runner.live.winner
		}
	)


func _log(event: String, fields: Dictionary) -> void:
	print("REAL_%s %s" % [event, JSON.stringify(fields)])


func _fail(problem: String) -> void:
	_log("ERROR", {"problem": problem})
	get_tree().quit(2)
