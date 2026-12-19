extends TestCase
## The enemy camp's tents hire mages and monsters from day two on (White Mill's mage tent
## sends a curse mage at level 3). The director must hand the owner a definition for every
## kind a tent can send: a wave entry without one refuses the whole second morning.
const Director = preload("res://src/sim/siege/siege_session_director.gd")


func _parents(db: GameDB, id: String) -> PackedStringArray:
	var route := PackedStringArray()
	while id != db.story.start:
		var parent := ""
		for prior: String in db.story.order:
			if id in db.story.next_after(prior):
				parent = prior
				break
		if parent.is_empty() or parent in route:
			break
		route.insert(0, parent)
		id = parent
	return route


func test_director_defines_every_tent_kind() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var story := StoryProfile.new()
	story.completed = _parents(db, "raven_keep")
	var state := story.prepare(db, "raven_keep")
	StoryBot.prepare(db, state)
	assert_true(CampaignBattle.begin(state, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var works := SiegeSession.Defense.configuration(w, true)
	assert_false(works.is_empty())
	var sample := SiegeSession.Ring.fresh(db, w.rng_seed, w.army_balance, works)
	sample.attacker_controlled = false
	sample.siege_tuning = w.siege_tuning
	sample.castle_balance = w.castle_balance
	var captured := SiegeSession.Roster.capture(w, sample)
	assert_false(captured.is_empty())
	var tables: Array = captured.roster
	assert_false(Director.roster(w, sample, tables).is_empty())
	var indexes: Dictionary = tables[2]
	for branch: StringName in EnemyCamp.BRANCHES:
		for kind: StringName in EnemyCamp.TENT_SQUADS[branch]:
			assert_true(indexes.has("%s:1" % kind), "no definition for tent kind %s" % kind)
