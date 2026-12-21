extends TestCase
## Morning purchases of the town and the doctrine that act only through the garrison's drill
## at deployment, on the C++ owner (docs/ACT1_CPP.md, "утренние покупки"): each fixture is a
## real defense morning after the scripted garrison's purchases (StoryBot.prepare) and used to
## be refused at tick 0. Each runs on the owner to its outcome and the campaign settles it.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const Refusal = preload("res://tools/defense_refusal.gd")
const RAVEN_CATHEDRAL := "res://tests/sim/fixtures/raven_keep_d1_cathedral.json"
const RAVEN_HERALDRY := "res://tests/sim/fixtures/raven_keep_d1_heraldry.json"
const RAVEN_DOCTRINES := "res://tests/sim/fixtures/raven_keep_d1_doctrines.json"
## The act 1 bot's real campaign: Linden Gate's first morning after Iron Chapel's victory
## (tools/act1_play.gd), with a guild in the yard and Heraldry.
const RAVEN_SCHOOL_3 := "res://tests/sim/fixtures/raven_keep_d1_bow_school_3.json"
const RAVEN_ARMORY := "res://tests/sim/fixtures/raven_keep_d1_armory.json"
const RAVEN_BOOKS := "res://tests/sim/fixtures/raven_keep_d1_books.json"
## Pale Bridge's first morning after the bot's victory at Reed Tower: the garrison's named
## squads have earned their first veteran grade (CampaignBattle, HeroProgress).
const PALE_VETERANS := "res://tests/sim/fixtures/pale_bridge_d1_veterans.json"
const RAVEN_VETERANS := "res://tests/sim/fixtures/raven_keep_d1_veterans.json"
const RAVEN_OLD_VETERANS := "res://tests/sim/fixtures/raven_keep_d1_old_veterans.json"
const RAVEN_INFIRMARY_2 := "res://tests/sim/fixtures/raven_keep_d1_infirmary_2.json"
const LINDEN_GUILD := "res://tests/sim/fixtures/linden_gate_d1_guild.json"
const GEN := 64019


## A cathedral in the yard: a yard site, a battle building and the garrison's blessing
## (TownDrill: resolve and the ward against the undead), the same on both owners.
func test_cathedral_morning() -> void:
	var w := _matched(RAVEN_CATHEDRAL)
	if w == null:
		return
	assert_true(w.supplies.buildings.has("cathedral"))


## Heraldry, the first rank of the Noble House (hero_morale): the captain's drill resolve.
func test_heraldry_morning() -> void:
	var w := _matched(RAVEN_HERALDRY)
	if w != null:
		assert_eq(w.supplies.doctrine.get("hero_morale", 0), 12)


## Six ranks of the house and six of the war: every drill the doctrine gives at deployment
## (SiegeSession.Defense.DOCTRINE), the heroes' health, armour and crits included.
func test_drill_doctrines_morning() -> void:
	var w := _matched(RAVEN_DOCTRINES)
	if w == null:
		return
	for key: String in w.supplies.doctrine:
		assert_true(key in SiegeSession.Defense.DOCTRINE, "%s is admitted" % key)


## A guild in the yard: a yard site, and a battle building whose effect is the shaved ill
## omen of the first tick (Misfortune.chance, buildings.guild_omen_factor).
func test_guild_morning() -> void:
	var w := _matched(LINDEN_GUILD)
	if w != null:
		assert_true(w.supplies.buildings.has("guild"))


## The bowmen's school at its third stage: the shooters' powder thrift, crits, shot damage
## and kill gold are their drill at deployment (BowSchool.equip), and the school is a yard
## site. Neither refuses the day any more; the school's faster towers (s.tower_rate) are the
## fortress's part (agent A's batch), so this checks the terms rather than a whole battle.
func test_bow_school_terms() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(
		FileAccess.get_file_as_string(RAVEN_SCHOOL_3), db, false, true
	)
	assert_true(state != null and CampaignBattle.begin(state, false))
	if state == null:
		return
	assert_eq(state.bow_school_stage, 3)
	for term: String in Refusal.terms(state, db):
		assert_false("school" in term, "the school refuses the day: %s" % term)


## An armory in the yard: an ordinary site (its weapon kits are the night raid's hiring,
## already played by the owner).
func test_armory_morning() -> void:
	var w := _matched(RAVEN_ARMORY)
	if w != null:
		var kinds := PackedStringArray()
		for b in w.siege.works.buildings:
			kinds.append(b.kind)
		assert_true(kinds.has("armory"), "the armory stands in the yard")


## Two books of the art of war (TownDrill): the swords' and the shooters' stats, and the
## steadiness that makes every morale blow weaker (SquadDrill.steady, owner version 40).
func test_books_morning() -> void:
	var w := _matched(RAVEN_BOOKS)
	if w == null:
		return
	var steady := 0
	for squad in w.squads:
		if squad.team == 0 and squad.drill != null:
			steady = maxi(steady, squad.drill.steady)
	assert_eq(steady, w.db.rules.town.book_ward_percent, "a book steadies its branch")


## Veterans of the first grade: their morale support (grade x morale.veteran_support) and
## the steadier shock when a leader falls (BattleMorale.leader_loss) are the owner's too.
## Raven Keep's morning with two named squads of the first grade matches the reference.
func test_veterans_morning() -> void:
	var w := _matched(RAVEN_VETERANS)
	if w != null:
		assert_eq(_graded(w), 2, "two veterans of the first grade fight")


## Veterans of the second and third grade also speak with the veteran's voice
## (BattleTalk.voice): their lines, chat openers and partners and the authority of their
## words, while listeners still hear them by their own profile. Matches the reference.
func test_old_veterans_morning() -> void:
	var w := _matched(RAVEN_OLD_VETERANS)
	if w == null:
		return
	var grades := PackedInt32Array()
	for squad in w.squads:
		if squad.team == 0 and squad.veteran_grade >= 2:
			grades.append(squad.veteran_grade)
			assert_true(w.talk.voice(squad, w.talk.catalog.profile_of(squad.def)).id != &"pikes")
	assert_eq(grades, PackedInt32Array([2, 3]), "veterans of the second and third grade fight")


## An infirmary of the second rank: one yard site for both ranks (CampaignState.LEVELED),
## as the campaign places it; its rank acts only on the campaign's casualties after the battle.
## The act 1 bot's reinforced Cinder Yard was refused on its fifth morning for this. A yard
## infirmary leaves the frozen reference at tick 160 at either rank, so the owner is the
## reference here (docs/ACT1_CPP.md, "Что меняется в приёмке").
func test_infirmary_of_rank_two_morning() -> void:
	var w := _played(RAVEN_INFIRMARY_2)
	if w == null:
		return
	var sites := 0
	for b in w.siege.works.buildings:
		sites += int(b.kind == "infirmary")
	assert_eq(sites, 1, "one infirmary site")


## The act 1 bot's real Pale Bridge after Reed Tower, whose first admission has the C++
## owner as its reference (docs/ACT1_CPP.md): admitted, played to the outcome, settled.
func test_veterans_after_reed_tower() -> void:
	var w := _played(PALE_VETERANS)
	if w != null:
		assert_true(_graded(w) > 0, "the garrison has veterans")


## Admitted on the C++ owner, played to the outcome on C++ alone (no fallback, the world
## passes validate) and settled by the campaign from the owner's receipt.
func _played(path: String) -> SimWorld:
	if not NativeBridge.enabled or not NativeBridge.available():
		return null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
	assert_true(state != null and CampaignBattle.begin(state, false), "%s begins" % path)
	if state == null:
		return null
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail("%s refused at tick 0: %s" % [path, SimRoute.refusal(w, true)])
		return null
	while runner.live.winner == SimWorld.NO_WINNER and runner.live.stopped.is_empty():
		runner.start(200)
		runner.collect()
		if runner.last_tick_count == 0:
			break
	assert_true(runner.live.stopped.is_empty(), "every tick on C++")
	assert_true(w.get_winner() != SimWorld.NO_WINNER, "an outcome")
	assert_eq(w.cpp_ticks, w.tick, "no fallback")
	assert_true(w.validate().is_empty())
	assert_true(runner.live.settle(state, w), "the campaign settles the receipt")
	return w


func _graded(w: SimWorld) -> int:
	var graded := 0
	for squad in w.squads:
		graded += int(squad.team == 0 and squad.veteran_grade == 1)
	return graded


## Loads [param path] twice: the C++ owner plays one, the frozen reference the other, tick by
## tick to the outcome; both settle the campaign the same way.
func _matched(path: String) -> SimWorld:
	if not NativeBridge.enabled or not NativeBridge.available():
		return null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var text := FileAccess.get_file_as_string(path)
	var state := CampaignCodec.decode(text, db, false, true)
	var other := CampaignCodec.decode(text, db, false, true)
	if state == null or other == null:
		fail("%s must load" % path)
		return null
	assert_true(CampaignBattle.begin(state, false))
	assert_true(CampaignBattle.begin(other, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(other, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var trial := Day.new()
	if not trial.begin(state, db, GEN):
		fail("%s refused at tick 0" % path)
		return null
	var rec := Recorder.new()
	assert_true(rec.capture(w, GEN) == trial.session.snapshot(), "t0 snapshots match")
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not trial.session.step() or rec.capture(w, GEN) != trial.session.snapshot():
			fail("%s mismatch at tick %d" % [path, tick])
			return null
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(w.get_winner() != SimWorld.NO_WINNER, "an outcome")
	assert_true(CampaignBattle.settle(other, w))
	assert_true(trial.settle(state, GEN))
	assert_true(CampaignCodec.encode(state) == CampaignCodec.encode(other), "the same settlement")
	return w
