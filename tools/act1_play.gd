extends RefCounted
## Plays one Act 1 scene on the C++ owner for tools/act1_cpp.gd (docs/ACT1_CPP.md) and gives
## the verdict. Defenses get the scripted garrison's morning (StoryBot.prepare). Salt Road
## after day one also receives optional defense-tool orders; assaults use the assault bot.
## A scene is "C++" when every battle of it ran on the native owner to an outcome, with no
## fallback, a world that passes validate and an owner that replays its own result (the
## save/resume path), the campaign settled every battle, recorded the scene's victory and
## began the next scenes of the story. The first refusal, stop or missing outcome ends the
## scene, with its reason. A lost battle also ends the scene: the days after it are not checked.

const GENERATION: int = 41000
## Ticks past the scheduled end of an assault before the battle counts as having no outcome.
const SLACK_TICKS: int = 120 * SimWorld.TICK_RATE
const BATCH_TICKS: int = 200
const LOST: String = "lost (C++ ran up to here)"
const AssaultBot = preload("res://tools/act1_assault_bot.gd")
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const BatteryPurchase = preload("res://tools/act1_battery_purchase.gd")
const Assist = preload("res://tools/act1_bot_assist.gd")
const RetryBenchmark = preload("res://tools/act1_retry_benchmark.gd")
const RaidMasonry = preload("res://tools/act1_raid_masonry.gd")
const RaidRations = preload("res://tools/act1_raid_rations.gd")
const PowderReserve = preload("res://tools/act1_powder_reserve.gd")
const PalePlan = preload("res://tools/act1_pale_plan.gd")
const PaleLadders = preload("res://tools/act1_pale_ladders.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const Refusal = preload("res://tools/defense_refusal.gd")

var db: GameDB
var max_days: int = 0  ## play at most this many days of a scene (0: all)
var prep: bool = true  ## the scripted morning purchases of a defense day
var player_tactics: bool = false
## A lost defense day is replayed once from its morning with the bot's reinforcement
## (tools/act1_bot_assist.gd): balance comes later, the act must be playable.
var assist: bool = true
var test_daily_gold: bool = false
## Independent opt-in experiments; neither modifies player campaigns.
var test_retry_gold: bool = false
var report_bot_prep: bool = false
## One optional alternative after an ordinary reinforced daylight defeat.
var tactical_assist: bool = false
## Gold added to (or, below zero, taken from) the scene's opening balance after it is prepared:
## a small change of the start for tools/act1_spread.gd, as a player who carried a little more
## or less gold from the previous scenes (0: the route as the bot plays it). The authored seed
## stays: the owner admits only the authored seed of a story day.
var gold_offset: int = 0
## Optional tools/act1_loss_probe.gd: samples each defense battle and explains a lost day.
var probe: RefCounted = null
var _observed: Array[Vector2] = []
var _generation: int = GENERATION
var _pale_plan: PalePlan


func _init(p_db: GameDB) -> void:
	db = p_db


## One scene's verdict: battles it played on C++, the first failure (or "C++") and the next
## scenes with their native admission.
class Scene:
	var kind: String = ""
	var days: int = 0
	var battles: int = 0
	var result: String = ""
	var next: String = ""
	var reinforced: PackedStringArray = []
	var tactical: PackedStringArray = []
	var retries: PackedStringArray = []
	var signed_raid_night: String = ""


class DayReport:
	var prepared: bool = false
	var admitted: bool = false
	var tick: int = -1
	var native_ticks: int = 0
	var result: String = ""


## Apply the standard morning and run only its daylight battle. Neither a hold nor a refusal
## here completes a scene, and this does not play a possible night raid or advance the story.
func prepared_defense_day(id: String) -> DayReport:
	var report := DayReport.new()
	if (
		not db.story.nodes.has(id)
		or DataConvert.to_int(db.story.nodes[id].get("act", 1)) != 1
		or db.story.is_assault(id)
	):
		report.result = "not an Act 1 defense"
		return report
	var story := _story_from_predecessor(id)
	var state := story.prepare(db, id)
	if state == null:
		report.result = "the campaign could not prepare the scene"
		return report
	_observed.clear()
	StoryBot.prepare(db, state)
	fund_test_dawn(state)
	report.prepared = true
	var result := _battle(state, false, Scene.new(), report)
	report.result = "held on C++" if result.is_empty() else result
	return report


func play(id: String) -> Scene:
	_observed.clear()
	var scene := Scene.new()
	scene.kind = "assault" if db.story.is_assault(id) else "defense"
	_play(id, scene)
	return scene


func _play(id: String, scene: Scene) -> void:
	var story := _story_from_predecessor(id)
	var state := story.prepare(db, id)
	if state == null:
		scene.result = "the campaign could not prepare the scene"
		return
	if gold_offset != 0:
		state.open_balance("carry", maxi(0, state.gold + gold_offset))
	scene.days = state.duration
	var last := state.duration if max_days == 0 else mini(state.duration, max_days)
	var played := 0
	while state.phase != CampaignState.Phase.VICTORY:
		if played >= last:
			scene.result = "C++ through d%d (--max-days)" % played
			return
		var day := "d%d" % state.day
		fund_test_dawn(state)
		var morning := CampaignCodec.encode(state)
		if PalePlan.handles(state, _paid_raid_enabled()):
			var bridge := _paid_bridge_day(story, morning, scene)
			if not bridge.is_empty():
				scene.result = "%s%s" % [day, bridge]
				return
			state = story.battle
			scene.tactical.append("%s paid bridge defense held" % day)
			played += 1
			continue
		var battles := scene.battles
		var failed := _day(state, scene)
		if test_retry_gold:
			failed = RetryBenchmark.run(
				db, Callable(self, "_day"), story, scene, morning, failed, battles
			)
			state = story.battle
		if assist and failed.ends_with(LOST) and not state.story_assault:
			var retry := CampaignCodec.decode(morning, db)
			if retry != null:
				state = retry
				story.battle = state
				scene.battles = battles
				var ledger_first := retry.ledger.entries.size()
				failed = _day(state, scene, true)
				scene.reinforced.append(day)
				if tactical_assist and prep and retry.day > 1 and failed == ": " + LOST:
					var grants := _assist_spent(retry, ledger_first)
					var alternate := CampaignCodec.decode(morning, db)
					if alternate == null:
						scene.tactical.append("%s could not restore its signed dawn" % day)
					elif not _same_funded_dawn(retry, alternate):
						scene.tactical.append("%s could not recover the original dawn grant" % day)
					else:
						var trial := Scene.new()
						var result := _tactical_day(alternate, trial, grants)
						scene.tactical.append("%s %s" % [day, result if result else "held"])
						if trial.battles > 0 and result != ": " + LOST:
							state = alternate
							story.battle = state
							scene.battles = battles + trial.battles
							failed = result
							scene.signed_raid_night = trial.signed_raid_night
		if failed == " raid: " + LOST:
			var repaired := _retry_paid_raid(scene.signed_raid_night)
			if repaired != null:
				state = repaired
				story.battle = state
				scene.tactical.append("%s raid held after paid masonry" % day)
				failed = ""
		scene.signed_raid_night = ""
		if not failed.is_empty():
			scene.result = "%s%s" % [day, failed]
			return
		played += 1
	scene.result = _advance_story(story, scene)


## After the scene's victory: the story records it, and each next scene prepares and begins its
## first battle. An assault's must be admitted on C++; a defense's admission is only reported.
func _advance_story(story: StoryProfile, scene: Scene) -> String:
	var won := story.battle
	if not story.record_victory(db):
		return "the story did not record the victory"
	var notes := PackedStringArray()
	for id: String in db.story.next_after(won.story_id):
		story.battle = won
		var state := story.prepare(db, id)
		if state == null:
			return "the next scene %s could not be prepared" % id
		fund_test_dawn(state)
		if prep and not state.story_assault:
			StoryBot.prepare(db, state)
		if not CampaignBattle.begin(state, false):
			return "the next scene %s refused to begin its battle" % id
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var runner := SimRunner.new(world, false)
		_generation += 1
		var admitted := (
			runner.begin_assault(state, _generation)
			if state.story_assault
			else runner.begin_defense(state, _generation)
		)
		if admitted:
			runner.start(1)
			runner.collect()
			admitted = runner.live.stopped.is_empty() and world.cpp_ticks == 1
		if not admitted and state.story_assault:
			return (
				"the next scene %s is not admitted on C++: %s" % [id, SimRoute.refusal(world, true)]
			)
		notes.append("%s %s" % [id, "C++" if admitted else "not admitted (defense)"])
	scene.next = ", ".join(notes)
	return "C++"


## The extra attempt spends no more aid than the ordinary retry it replaces. The legitimate
## treasury already belongs to the signed morning; a configured dawn grant is never added here.
static func _assist_spent(state: CampaignState, first: int) -> int:
	var granted := 0
	for index in range(first, state.ledger.entries.size()):
		var row := state.ledger.entries[index]
		if row["day"] == state.day and row["reason"] == Assist.ASSIST:
			granted += maxi(0, DataConvert.to_int(row["amount"]))
	return granted


## A funded alternative must inherit the same recorded (possibly capped) payout, not earn
## another one. The ordinary retry and the untouched dawn agree on both the day and its credit.
func _same_funded_dawn(ordinary: CampaignState, alternate: CampaignState) -> bool:
	if not test_daily_gold:
		return true
	var payout := ordinary.ledger.test_daily_amount(ordinary.day)
	return (
		alternate.day == ordinary.day
		and payout >= 0
		and alternate.ledger.test_daily_amount(alternate.day) == payout
	)


func _tactical_day(state: CampaignState, scene: Scene, grant_limit: int) -> String:
	DefenseBot.CampaignDay.prepare(db, state)
	var report := Assist.reinforce_tactical(db, state, grant_limit)
	if report.is_empty():
		return ": no tactical morning admitted on C++"
	return _fight_day(state, scene)


## One day: the morning, the day battle, the raid if due and the dawn. Empty when the campaign
## is at the next morning (or its victory); otherwise the reason, after the day's label.
func _day(state: CampaignState, scene: Scene, reinforced: bool = false) -> String:
	var before_ranks := state.doctrine.duplicate()
	var before_mana := state.mana
	var before_gold := state.gold
	if prep and not state.story_assault:
		DefenseBot.CampaignDay.prepare(db, state)
		_rebuild_funded_magazine(state)
		if player_tactics:
			BatteryPurchase.prepare(db, state, _observed)
	if report_bot_prep:
		RetryBenchmark.report_prep(state, before_ranks, before_mana, before_gold)
	if reinforced:
		var first := state.ledger.entries.size()
		Assist.reinforce(db, state)
		var budget_owned := _assist_spent(state, first) == 0
		var spent := PowderReserve.prepare(db, state, _paid_raid_enabled() and budget_owned)
		if spent > 0:
			print(
				(
					"Act I bot powder reserve %s d%d: paid %d gold."
					% [state.story_id, state.day, spent]
				)
			)
	return _fight_day(state, scene)


## In the funded rehearsal only, restore a lost store before the second defense day.
## A ruined yard can fight without a store, but that does not make the store expendable.
## Spend only if the legal purchase on a signed copy proves the full native start.
func _rebuild_funded_magazine(state: CampaignState) -> bool:
	if (
		not test_daily_gold
		or state.phase != CampaignState.Phase.MORNING
		or state.story_assault
		or state.day != 2
		or state.ledger.test_daily_amount(state.day) < 0
		or state.building_count("warehouse") != 0
		or DataConvert.to_int(state.fort.get("warehouse"), -1) != 0
		or state.gold < state.building_price("warehouse")
	):
		return false
	var morning := DefenseBot.CampaignDay._morning(db, state)
	if not morning.works.buildings.any(func(site: SiegeBuilding) -> bool: return site.hp > 0):
		return false
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	if copy == null or not copy.build(db, "warehouse").is_empty():
		return false
	if not Assist._admitted(db, copy, true):
		return false
	return state.build(db, "warehouse").is_empty()


func _fight_day(state: CampaignState, scene: Scene) -> String:
	scene.signed_raid_night = ""
	var failed := _battle(state, false, scene)
	if failed.is_empty() and state.phase == CampaignState.Phase.NIGHT:
		if CampaignBattle.raid_due(state):
			failed = _night_battle(state, scene)
			if not failed.is_empty():
				return " raid: " + failed
	if not failed.is_empty():
		return ": " + failed
	return _settled_day(state)


static func _settled_day(state: CampaignState) -> String:
	# A story assault settles straight into the next morning (or its victory).
	if state.phase == CampaignState.Phase.NIGHT:
		state.ransom()
		if not state.advance():
			return ": the campaign did not advance after the battle"
	elif state.phase not in [CampaignState.Phase.MORNING, CampaignState.Phase.VICTORY]:
		return ": unexpected campaign phase %s" % CampaignState.Phase.keys()[state.phase]
	return ""


## One opted-in bridge plan on the real dawn, in place of (not in addition to) reinforcement.
## Neither this path nor the default runner counts a lost or refused battle as a scene win.
func _paid_bridge_day(story: StoryProfile, morning: String, scene: Scene) -> String:
	var state := CampaignCodec.decode(morning, db)
	if state == null:
		return ": the paid bridge morning did not reopen"
	print(
		(
			"Act I paid bridge d%d dawn %s (gold %d, fit %d, keep %d)."
			% [
				state.day,
				morning.sha256_text(),
				state.gold,
				state.fit_count(),
				DataConvert.to_int(state.fort.get("keep_hp"), -1)
			]
		)
	)
	var plan := PalePlan.new()
	var gold := state.gold
	var failure := plan.prepare_day(db, state)
	if not failure.is_empty():
		return ": " + failure
	var prepared := CampaignCodec.encode(state)
	state = CampaignCodec.decode(prepared, db)
	if state == null or CampaignCodec.encode(state) != prepared:
		return ": the ordinary paid bridge preparation did not reopen"
	print(
		(
			"Act I paid bridge d%d prep %s (paid %d, fit %d, powder %d)."
			% [
				state.day,
				prepared.sha256_text(),
				gold - state.gold,
				state.fit_count(),
				state.powder
			]
		)
	)
	story.battle = state
	_pale_plan = plan
	failure = _battle(state, false, scene)
	_pale_plan = null
	if not failure.is_empty():
		return ": " + failure
	if state.phase == CampaignState.Phase.NIGHT and CampaignBattle.raid_due(state):
		failure = _paid_bridge_night(story, plan, scene)
		if not failure.is_empty():
			return " raid: " + failure
	return _paid_bridge_advance(story.battle)


func _paid_bridge_night(story: StoryProfile, plan: PalePlan, scene: Scene) -> String:
	var state := CampaignCodec.decode(CampaignCodec.encode(story.battle), db, false, true)
	if state == null:
		return "the earned bridge night did not reopen"
	var failure := plan.prepare_night(db, state)
	if not failure.is_empty():
		return failure
	story.battle = state
	return _night_battle(state, scene)


func _paid_bridge_advance(state: CampaignState) -> String:
	var failure := _settled_day(state)
	if not failure.is_empty():
		return failure
	if (
		not state.audit().is_empty()
		or CampaignCodec.decode(CampaignCodec.encode(state), db) == null
	):
		return ": the settled bridge checkpoint did not reopen with a clean ledger"
	return ""


## This is an optional paid test-bot purchase, not a player action. Snapshot only after
## the purchase so a later masonry alternative reuses the same ledger, never pays twice.
func _night_battle(state: CampaignState, scene: Scene) -> String:
	if test_daily_gold and assist and prep:
		RaidRations.prepare(db, state, true)
	if _paid_raid_enabled():
		scene.signed_raid_night = CampaignCodec.encode(state)
	return _battle(state, true, scene)


func _paid_raid_enabled() -> bool:
	return test_daily_gold and tactical_assist and assist and prep


## From the actual signed end of the held day. The caller uses this only after a verified
## raid defeat. A held retry replaces that already counted raid: never add a second bout.
## No morning preparation, funding, or orders run on the retry.
func _retry_paid_raid(night: String) -> CampaignState:
	if not _paid_raid_enabled() or night.is_empty():
		return null
	var state := CampaignCodec.decode(night, db, false, true)
	if state == null or RaidMasonry.prepare(db, state, true).is_empty():
		return null
	if not state.audit().is_empty():
		return null
	var trial := Scene.new()
	if (
		not _battle(state, true, trial).is_empty()
		or trial.battles != 1
		or state.phase != CampaignState.Phase.NIGHT
	):
		return null
	state.ransom()
	if not state.advance() or not state.audit().is_empty():
		return null
	return state


## Empty when the battle ran on the C++ owner to an outcome the campaign settled as held
## (counted in scene.battles); otherwise why not.
func _battle(
	state: CampaignState, raid: bool, scene: Scene, day_report: DayReport = null
) -> String:
	if not CampaignBattle.begin(state, raid):
		return "the campaign refused to begin the battle"
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(world, false)
	_generation += 1
	var admitted := (
		runner.begin_assault(state, _generation)
		if state.story_assault
		else runner.begin_defense(state, _generation)
	)
	if day_report != null:
		day_report.admitted = admitted
		day_report.tick = world.tick
	if not admitted:
		var named := "" if state.story_assault else Refusal.first(state, db, _generation + 1)
		return "refused at tick 0: %s" % (named if named else SimRoute.refusal(world, true))
	var bot: AssaultBot = AssaultBot.new(source) if state.story_assault else null
	var defender: DefenseBot = DefenseBot.new(source) if day_report != null else null
	var campaign_bot: DefenseBot.CampaignDay
	if (
		day_report == null
		and prep
		and not raid
		and not state.story_assault
		and state.day > 1
		and DefenseBot.CampaignDay.handles(state.story_id)
	):
		campaign_bot = DefenseBot.CampaignDay.new(source)
		defender = DefenseBot.new(source)
	if player_tactics and prep and not raid and not state.story_assault:
		if defender == null:
			defender = DefenseBot.new(source)
			defender.fieldcraft_only = true
			defender.counter_battery = not _observed.is_empty()
		defender.hero_screen = DefenseBot.HeroScreen.new()
	var ladders: PaleLadders
	if _pale_plan != null and not raid:
		ladders = PaleLadders.new(source, _pale_plan)
		var preflight := ladders.preflight(world, state)
		if not preflight.is_empty():
			return preflight
	if probe != null:
		probe.call(&"begin", state, world, raid)
	var failed := _run(
		runner, world.siege.assault_end + SLACK_TICKS, bot, defender, campaign_bot, ladders
	)
	if day_report != null:
		day_report.tick = world.tick
		day_report.native_ticks = world.cpp_ticks
	if failed.is_empty():
		failed = _verify(state, source, world)
	if failed.is_empty() and player_tactics and not raid and not state.story_assault:
		_observed.clear()
		for machine in world.siege.machines:
			if machine.shots > 0 and machine.profile.mode in DefenseBot.CounterBattery.ARTILLERY:
				_observed.append(machine.pos)
	# Settle the owner's receipt, not the projected view.
	if failed.is_empty() and not runner.live.settle(state, world):
		failed = "the campaign could not settle the C++ outcome"
	if failed.is_empty():
		scene.battles += 1
		if state.phase == CampaignState.Phase.DEFEAT:
			failed = LOST
	if probe != null:
		probe.call(&"finish", state, world, failed)
	return failed


## Steps the admitted owner to an outcome. Empty when the world shows the winner.
func _run(
	runner: SimRunner,
	limit: int,
	bot: AssaultBot,
	defender: DefenseBot,
	campaign_bot: DefenseBot.CampaignDay,
	ladders: PaleLadders = null
) -> String:
	var ran := 0
	var live := runner.live
	while live.winner == SimWorld.NO_WINNER and live.stopped.is_empty() and ran < limit:
		var busy := bot != null and bot.act(runner)
		if defender != null:
			busy = defender.act(runner)
		if campaign_bot != null:
			busy = (
				defender.campaign_pulse(runner, campaign_bot)
				if defender != null
				else campaign_bot.act(runner)
			)
		busy = busy or (defender != null and defender.focus(runner))
		var solo := defender == null and campaign_bot == null
		var batch := BATCH_TICKS if solo else DefenseBot.PULSE_TICKS
		if ladders != null:
			var refusal := ladders.queue(runner)
			if not refusal.is_empty():
				return refusal
		runner.start(1 if busy or ladders != null else batch)
		runner.collect()
		if probe != null:
			probe.call(&"sample", runner.world)
		if ladders != null and not ladders.confirmed(runner):
			return "the native bridge ladder push did not apply as journaled"
		if runner.last_tick_count == 0 and live.winner == SimWorld.NO_WINNER:
			break
		ran += runner.last_tick_count
	if not live.stopped.is_empty():
		return live.stopped
	if live.winner == SimWorld.NO_WINNER:
		return "no outcome after %d ticks" % ran
	if runner.world.get_winner() == SimWorld.NO_WINNER:
		return "the owner published winner %d but the world shows none" % live.winner
	return ""


## Empty when the finished battle is wholly the C++ owner's (every tick, no fallback), its world
## passes validate and a fresh owner replays the taken orders to the same proof (as a save is
## resumed); otherwise why not.
func _verify(state: CampaignState, source: Replay, world: SimWorld) -> String:
	if world.cpp_failed or world.cpp_ticks != world.tick or world.cpp_generation == 0:
		return "the battle left the C++ owner (%d of %d ticks)" % [world.cpp_ticks, world.tick]
	var problems := world.validate()
	if not problems.is_empty():
		return "validate: %s" % problems[0]
	if not state.story_assault:
		_generation += 1
		return preload("res://tools/act1_defense_replay.gd").verify(
			state, source, world, _generation
		)
	var proof := Proof.claim(world)
	var copy := SimRunner.new(BattleSetup.from_replay(db, source), false)
	_generation += 1
	if (
		proof.is_empty()
		or not copy.begin_assault(state, _generation)
		or not copy.live.restore(copy.world, world.tick, BattleWitness.taken_orders(source), proof)
	):
		return "the C++ owner did not replay its own battle to t%d" % world.tick
	return ""


func fund_test_dawn(state: CampaignState) -> void:
	if not test_daily_gold:
		return
	var added := CampaignLedger.grant_test_dawn(state)
	if added >= 0:
		print(
			(
				"Test dawn gold %s d%d: +%d/%d (unverified)"
				% [state.story_id, state.day, added, CampaignLedger.TEST_DAILY_GOLD]
			)
		)


func _story_from_predecessor(id: String) -> StoryProfile:
	var story := StoryProfile.new()
	story.completed = _predecessor(id)
	return story


func _predecessor(id: String) -> PackedStringArray:
	return preload("res://tools/act1_route.gd").predecessors(db.story, id)
