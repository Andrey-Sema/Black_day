extends TestCase
## Fixes from the first hands-on playtest: picking soldiers by their drawn body, waves that
## march in from beyond the view, attackers that no longer idle at the wall foot, soldiers that
## climb over the wall instead of teleporting, smoothed crowds, the result banner and tooltips.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_click_on_the_drawn_body_selects_the_soldier() -> void:
	var world := BattleSetup.open_field(db, 3, {&"pikeman": 1}, {&"archer": 1})
	var unit := world.units[0]
	var foot := BattleSpace.unit_position(unit, 1.0)
	var chest := foot - Vector2(0.0, BattleSpace.BODY_HEIGHT * 0.6)
	var picked := Selection.unit_at(world.units, chest, BattleSpace.PROJECTION, 1.0, unit.team)
	assert_eq(picked, unit, "clicking the chest, ~28 px above the feet, picks the soldier")
	var above := foot - Vector2(0.0, BattleSpace.BODY_HEIGHT + 20.0)
	assert_eq(Selection.unit_at(world.units, above, BattleSpace.PROJECTION, 1.0, unit.team), null)
	var selection := Selection.new(unit.team)
	var heads := Rect2(foot - Vector2(30.0, BattleSpace.BODY_HEIGHT), Vector2(60.0, 12.0))
	selection.select_rect(world.units, heads, BattleSpace.PROJECTION, 1.0, false)
	assert_true(selection.has(unit.squad_id), "a box around the heads catches the squad")


func test_waves_march_in_from_beyond_the_view_and_the_clock_covers_the_walk() -> void:
	var rules := db.rules.director
	var plain := BattleSetup.from_replay(db, BattleSetup.commander_replay(5, 1, 0))
	var clock := roundi(db.siege.number("assault_seconds") * SimWorld.TICK_RATE)
	assert_eq(plain.siege.assault_end, SideStats.slow_clock(plain, clock + rules.approach_ticks))
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(5, 1, 0))
	world.step()
	var wall := world.siege.fortress
	var marching := 0
	for squad in world.squads:
		if squad.team != 1:
			continue
		assert_true(squad.anchor.x - wall.x > 900.0, "%s enters far out" % squad.def.id)
		assert_true(squad.march_x < squad.anchor.x, "and has a place in the wave to reach")
		marching += int(squad.march_speed > 1.0)
	assert_true(marching > 3, "the wave force-marches")
	for machine in world.siege.machines:
		assert_true(machine.pos.x - wall.x > 900.0, "%s rolls in from afar" % machine.profile.id)
	for i in SimWorld.TICK_RATE * 25:
		world.step()
	for squad in world.squads:
		if squad.team == 1 and squad.anchor.x <= squad.march_x:
			assert_eq(squad.march_speed, 1.0, "the march ends at the wave's position")


## With no engine left the infantry storms the wall side by side and hacks at it. It used to
## queue in one column on its lane, up to a field's width long, and stand there (a player's
## report, 0.18.0: "the enemy infantry does not storm the walls, it just stands and stares").
func test_attackers_without_a_way_in_storm_the_wall_side_by_side() -> void:
	_assert_storm(BattleSetup.from_replay(db, BattleSetup.commander_replay(9, 1, 0)))


func test_field_works_do_not_keep_the_infantry_away() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(9, 1, 0))
	world.step()
	var wall := world.siege.fortress
	var behind := Vector2(wall.x - 200.0, wall.segments[2].center())
	assert_true(world.siege.works.build_tower(behind, &"arrow") != null)
	for machine in world.siege.machines:
		machine.state = SiegeMachine.State.DESTROYED
	var lane := wall.segments[1]
	var squad := world.spawn_squad(&"swordsman", 1, wall.face(lane, 1, 400.0), Vector2.LEFT)
	squad.assault_lane = lane.index
	var start := squad.anchor.x
	for i in 10:
		SiegeOrders._await_entry(world, squad, world.siege.keep.point)
		world.step()
	assert_true(squad.anchor.x < start - 5.0, "heads for the wall, not back to the waiting line")


## Runs [param world] up to two minutes of the enemy's clock (SideStats.slow_clock: its
## march is slowed) with every engine gone: a moment comes when no melee squad stands back
## waiting and several hack at the wall (or are through it).
func _assert_storm(world: SimWorld) -> void:
	assert_true(
		world.siege.ring_turrets != null, "the actual gatehouse and corner defenses stay active"
	)
	var waiting := PackedStringArray()
	var storming := 0
	for i in SideStats.slow_clock(world, SimWorld.TICK_RATE * 120) + 1:
		world.step()
		# Each reinforcement wave buys fresh hardware. Destroy it on purchase, before
		# a ladder can actually become a way in and turn this into a ladder test.
		for machine in world.siege.machines:
			machine.state = SiegeMachine.State.DESTROYED
		if world.tick % SimWorld.TICK_RATE != 0:
			continue
		waiting.clear()
		storming = _count_storming(world, waiting)
		if waiting.is_empty() and storming >= 4:
			return
	assert_empty(waiting, "squads stand out instead of storming")
	assert_true(storming >= 4, "several squads hack at the wall at once (%d)" % storming)


## Attacker melee squads holding outside the wall: those standing 600 px out or more are
## listed in [param waiting]; returns how many stand within 120 px of the wall or got inside.
func _count_storming(world: SimWorld, waiting: PackedStringArray) -> int:
	var wall := world.siege.fortress
	var storming := 0
	for squad in world.squads:
		if (
			squad.team != 1
			or not squad.is_alive()
			or squad.routed
			or squad.def.is_ranged()
			or squad.wall_section >= 0
			or squad.def.has_tag(&"flyer")
			or squad.def.has_tag(&"healer")
		):
			continue
		if wall.side(squad.anchor) < 0.0:
			storming += 1  # through a breach: the storm got in (0.21.0, the guns have blind zones)
			continue
		if squad.mode != SimSquad.Mode.HOLD:
			continue
		var gap := squad.anchor.x - wall.x
		if gap >= 600.0:
			waiting.append("%s %.0f px out" % [squad.def.id, gap])
		storming += int(gap < 120.0)
	return storming


func test_saboteurs_go_in_once_their_section_is_down() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(4, 1, 0))
	var wall := world.siege.fortress
	var lane := wall.segments[1]
	var squad := world.spawn_squad(&"saboteur", 1, wall.face(lane, 1, 200.0), Vector2.LEFT)
	squad.assault_lane = lane.index
	assert_true(world.commander.coordinate(world, squad), "walks up to blast the section")
	lane.hp = 0
	assert_false(world.commander.coordinate(world, squad), "the breach is open: go in")


func test_melee_squads_ignore_enemies_on_another_level() -> void:
	var world := BattleSetup.open_field(db, 6, {&"swordsman": 1}, {&"swordsman": 1})
	var squad := world.squads[0]
	var enemy := world.squads[1]
	enemy.anchor = squad.anchor + Vector2(60.0, 0.0)
	squad.retarget_phase = 0
	assert_eq(SquadAI._target_squad(world, squad, false), enemy)
	enemy.wall_section = 0
	squad.target_squad_id = -1
	assert_eq(SquadAI._target_squad(world, squad, false), null, "out of reach on the wall")


func test_soldiers_climb_over_the_wall_along_an_arc() -> void:
	var world := BattleSetup.open_field(db, 2, {&"pikeman": 1}, {&"archer": 1})
	var unit := world.units[0]
	var crossing := WallCrossing.new()
	var ground := Vector2(400.0, 300.0)
	var top := Vector2(340.0, 220.0)
	assert_eq(crossing.place(unit.id, unit.slot_index, ground, 10.0), ground)
	var start := crossing.place(unit.id, unit.slot_index, top, 11.0)
	assert_true(start.distance_to(ground) < 1.0 or crossing.climbing(unit.id), "the jump is eased")
	var slot := unit.slot_index % WallCrossing.MAX_STAGGER_SLOTS
	var delay := float(slot) * WallCrossing.STAGGER_TICKS
	var highest := INF
	var previous_x := ground.x
	for step in range(1, 10):
		var at := 11.0 + delay + WallCrossing.CLIMB_TICKS * step / 10.0
		var point := crossing.position_of(unit.id, top, at)
		assert_true(point.x <= previous_x + 0.01, "moves steadily towards the wall walk")
		previous_x = point.x
		highest = minf(highest, point.y)
	assert_true(highest < top.y, "the arc rises above the wall walk: %.1f" % highest)
	var done := crossing.position_of(unit.id, top, 11.0 + delay + WallCrossing.CLIMB_TICKS + 1.0)
	assert_eq(done, top)
	assert_false(crossing.climbing(unit.id))
	var drawn: Dictionary[int, Vector2] = {}
	crossing.prune(drawn)
	assert_eq(
		crossing.place(unit.id, unit.slot_index, ground, 30.0),
		ground,
		"a forgotten soldier starts fresh"
	)


func test_crowd_jitter_is_smoothed_but_marching_keeps_up() -> void:
	var shaken := Vector2.ZERO
	for i in 20:
		var target := Vector2(2.0 if i % 2 == 0 else -2.0, 0.0)
		shaken = SoldierArt._smooth(shaken, target, 1.0 - exp(-1.0 / 60.0 * SoldierArt.SMOOTH_RATE))
	assert_true(absf(shaken.x) < 1.0, "a 2 px shake is drawn below 1 px: %s" % shaken)
	var far := SoldierArt._smooth(Vector2.ZERO, Vector2(100.0, 0.0), 0.1)
	assert_near(far.x, 100.0 - SoldierArt.SMOOTH_LAG, 0.01, "lag is bounded")


func test_a_walker_closes_the_gap_ahead_fast_and_a_shove_aside_slowly() -> void:
	var delta := 1.0 / 60.0
	var resting := 1.0 - exp(-delta * SoldierArt.SMOOTH_RATE)
	var walking := Vector2(40.0, 0.0)  # px/s, a steady march to the right
	var ahead := SoldierArt._follow(Vector2.ZERO, Vector2(2.0, 0.0), walking, delta, resting)
	var plain := SoldierArt._smooth(Vector2.ZERO, Vector2(2.0, 0.0), resting)
	assert_true(ahead.x > plain.x * 1.5, "ahead: %s, plain low-pass: %s" % [ahead, plain])
	var aside := SoldierArt._follow(Vector2.ZERO, Vector2(0.0, 2.0), walking, delta, resting)
	assert_near(aside.y, plain.x, 0.0001, "a shove to the side is smoothed as at rest")
	var back := SoldierArt._follow(Vector2.ZERO, Vector2(-2.0, 0.0), walking, delta, resting)
	assert_near(back.x, -plain.x, 0.0001, "and so is one against the march")
	var slow := Vector2(SoldierArt.SPEED_FLOOR * 0.5, 0.0)
	var drift := SoldierArt._follow(Vector2.ZERO, Vector2(2.0, 0.0), slow, delta, resting)
	assert_eq(drift, plain, "a crowd's slow drift is no march")


## Input lag (docs/OPTIMIZATION.md): a marching soldier used to be drawn ~2 px (80 ms) behind
## his place by the crowd low-pass; the steady-speed term keeps him close.
func test_marching_soldiers_are_drawn_close_to_their_place() -> void:
	var world := BattleSetup.open_field(db, 4, {&"swordsman": 1}, {&"swordsman": 1}, 1600.0)
	var squad := world.squads[0]
	var ids := PackedInt32Array([squad.id])
	world.queue_command(MoveCommand.create(1, ids, squad.anchor + Vector2(600.0, 0.0)))
	var art := SoldierArt.new()
	tree.root.add_child(art)
	var view := Rect2(-100000, -100000, 200000, 200000)
	var lag := 0.0
	var samples := 0
	for i in SimWorld.TICK_RATE * 4:
		world.step()
		for f in 3:
			var alpha := f / 3.0
			if f == 0:
				art.render(world, alpha, view, 1.0 / 60.0)
			else:
				art.glide(alpha, 1.0 / 60.0)
			if i < SimWorld.TICK_RATE * 2:
				continue  # under way first
			for unit in squad.members:
				if unit.state == SimUnit.State.MOVING and art.drawn.has(unit.id):
					var place := BattleSpace.project(unit.prev_pos.lerp(unit.pos, alpha), unit.z)
					lag += art.drawn[unit.id].distance_to(place)
					samples += 1
	assert_true(samples > 100, "soldiers marched: %d" % samples)
	assert_true(lag / samples < 1.0, "mean drawn lag %.2f px" % (lag / maxi(samples, 1)))
	art.free()


func test_result_banner_shows_once_per_battle_until_dismissed() -> void:
	var banner := BattleResult.new()
	tree.root.add_child(banner)
	banner.show_outcome(false, 0, "", false)
	assert_false(banner.visible, "hidden while the battle runs")
	banner.show_outcome(true, -1, "The enemy reached the keep.", false)
	assert_true(banner.visible)
	assert_eq(banner._title.text, "Defeat")
	assert_true(banner._restart.visible and not banner._retry.visible)
	banner.show_outcome(true, -1, "", true)
	assert_true(banner._retry.visible and not banner._restart.visible, "campaign: retry the day")
	banner._dismissed = true
	banner.show_outcome(true, 1, "", false)
	assert_false(banner.visible, "Keep watching hides it")
	banner.reset()
	banner.show_outcome(true, 1, "", false)
	assert_eq(banner._title.text, "Victory")
	banner.show_outcome(true, 1, "", true)
	assert_true(banner.visible, "a campaign won on its last day ends on the banner")
	assert_true(banner._map.visible and banner._restart.visible, "map or a new campaign")
	assert_false(banner._retry.visible, "nothing to retry after a victory")
	var world := BattleSetup.from_replay(db, BattleSetup.endless_replay(3, 1, 0))
	assert_true(UiText.outcome(world, -1, false).begins_with("Waves held"))
	var field := BattleSetup.open_field(db, 1, {&"pikeman": 1}, {&"archer": 1})
	assert_false(UiText.outcome(field, 1, false).is_empty())
	assert_true(UiText.outcome(field, 1, true).contains("map"), "a won campaign points to the map")
	banner.free()


## Regression: a campaign that held to its last night (VICTORY) hid every button, so the
## player was stuck after the third night. It now ends on a banner that leads to the map.
func test_a_campaign_won_on_its_last_night_offers_the_map() -> void:
	var state := CampaignState.start(db, 4, 0, 0)
	state.phase = CampaignState.Phase.NIGHT
	state.day = state.duration
	assert_true(state.advance())
	assert_eq(state.phase, CampaignState.Phase.VICTORY)
	assert_false(state.can_manage(), "no morning or night panel is left after the last night")
	var banner := BattleResult.new()
	tree.root.add_child(banner)
	banner.show_outcome(true, 1, "", true)
	assert_true(banner.visible, "the victory banner shows")
	assert_true(banner._map.visible, "the world map leads on")
	assert_eq(banner._restart.text, "New campaign")
	banner.free()


func test_every_battle_button_explains_itself_and_why_it_is_disabled() -> void:
	var panel := SelectionPanel.new()
	tree.root.add_child(panel)
	var empty: Array[SimSquad] = []
	panel.update_selection(empty, BattleOrders.new(), 0, db.rules.heroes)
	for action: StringName in panel._buttons:
		var tip := panel._buttons[action].tooltip_text
		assert_false(tip.is_empty(), "%s has a tooltip" % action)
		if panel._buttons[action].disabled:
			assert_true(tip.contains(UiHints.NO_SQUAD), "%s says to select a squad" % action)
	panel.free()
	var siege := SiegePanel.new()
	tree.root.add_child(siege)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(2, 1, 0))
	siege.bind_scenario(world.siege)
	siege.update_scenario(world, empty)
	for action: int in siege._buttons:
		var button: Button = siege._buttons[action]
		assert_false(button.tooltip_text.is_empty(), "siege action %d has a tooltip" % action)
		if button.disabled:
			assert_true(button.tooltip_text.contains("\n"), "action %d says why not" % action)
	siege.free()
	for hint: String in UiHints.ORDERS.values() + UiHints.SIEGE.values():
		assert_true(hint.length() > 10)


func test_battle_statistics_credit_kills_to_squads_and_towers() -> void:
	var world := BattleSetup.open_field(db, 11, {&"archer": 3, &"swordsman": 2}, {&"militia": 4})
	var stats := BattleStats.new()
	var crits := 0
	for i in SimWorld.TICK_RATE * 40:
		world.step()
		stats.feed(world, world.events, 0)
		for event in world.events:
			crits += int(event.type == SimEvent.Type.HIT and event.critical)
		if world.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(stats.enemy_dead > 0, "enemies fell")
	assert_eq(stats.crits_dealt + stats.crits_taken, crits, "every crit is counted once")
	var credited := stats.tower_kills
	for squad: int in stats.kills:
		credited += stats.kills[squad]
	assert_eq(credited, stats.enemy_dead, "every kill is credited once")
	assert_true(stats.damage_dealt > 0)
	assert_false(stats.top_squads().is_empty())
	assert_true(stats.describe().contains("\n1. "))
	assert_false(stats.summary().is_empty())
	var siege := BattleSetup.from_replay(db, BattleSetup.commander_replay(6, 1, 0))
	siege.step()
	stats.reset()
	var none: Array[SimEvent] = []
	stats.feed(siege, none, 0)
	siege.siege.machines[0].destroy()
	stats.feed(siege, none, 0)
	assert_eq(stats.engines_destroyed, 1, "a destroyed engine is counted once")
	stats.feed(siege, none, 0)
	assert_eq(stats.engines_destroyed, 1)


func test_squads_answer_orders_with_a_call_and_a_line() -> void:
	var world := BattleSetup.open_field(db, 4, {&"pikeman": 2}, {&"archer": 1})
	var voice := OrderVoice.new()
	tree.root.add_child(voice)
	var squad := world.squads[0].id
	var ids := PackedInt32Array([squad])
	voice.acknowledge(MoveCommand.create(1, ids, Vector2(500, 200)))
	assert_eq(voice.bubbles.size(), 1, "the squad answers")
	assert_true(voice.bubbles[0].text in OrderVoice.LINES[OrderVoice.Kind.MOVE])
	voice.acknowledge(MoveCommand.create(1, ids, Vector2(510, 200)))
	assert_eq(voice.bubbles.size(), 1, "no spam within the cooldown")
	voice.update(OrderVoice.COOLDOWN + 0.01)
	voice.acknowledge(AttackCommand.create(1, ids, world.squads[1].id))
	assert_true(voice.bubbles[0].text in OrderVoice.LINES[OrderVoice.Kind.ATTACK])
	assert_eq(OrderVoice.kind_of(HeroCommand.create(1, squad)), -1, "abilities answer silently")
	voice.paint(world, {})
	voice.update(OrderVoice.BUBBLE_SECONDS + 0.1)
	assert_true(voice.bubbles.is_empty(), "bubbles fade")
	voice.queue_free()
	var root := VBoxContainer.new()
	tree.root.add_child(root)
	var sounds := UiSounds.new()
	root.add_child(sounds)
	var early := Button.new()
	root.add_child(early)
	sounds.watch(root)
	var late := Button.new()
	root.add_child(late)
	early.pressed.emit()
	late.pressed.emit()
	assert_eq(sounds.clicks, 2, "buttons added later click too")
	sounds.build()
	root.queue_free()
	await frames(1)


func test_tutorial_follows_the_player_and_can_be_skipped() -> void:
	var guide := Tutorial.new()
	tree.root.add_child(guide)
	var battle := Tutorial.Stage.BATTLE
	var facts := {
		"selected": false,
		"orders": 0,
		"tab": &"orders",
		"popup": false,
		"seen": false,
		"siege": true,
		"hero_present": false,
		"sector": true,
		"aimed": 0,
	}
	guide.update_facts(facts, battle, 0.016)
	assert_eq(guide.waiting_for(), "tab", "a battle skips the morning's hiring step")
	assert_eq(guide.wanted(), &"towers")
	facts["tab"] = &"towers"
	guide.update_facts(facts, battle, 0.016)
	assert_eq(guide.waiting_for(), "popup")
	facts["popup"] = true
	guide.update_facts(facts, battle, 0.016)
	assert_eq(guide.waiting_for(), "aimed", "a gun tower: turning its sector is taught (0.21.0)")
	facts["aimed"] = 1
	guide.update_facts(facts, battle, 0.016)
	facts["tab"] = &"traps"
	guide.update_facts(facts, battle, 0.016)
	assert_eq(guide.waiting_for(), "selected", "the keep, doctrines and assault steps are skipped")
	facts["selected"] = true
	guide.update_facts(facts, battle, 0.016)
	assert_eq(guide.waiting_for(), "formation", "selecting a squad completes the step")
	facts["formation"] = 1
	guide.update_facts(facts, battle, 0.016)
	assert_eq(guide.waiting_for(), "orders", "the morning's orders talk and no hero: skipped")
	facts["orders"] = 1
	guide.update_facts(facts, battle, 0.016)
	assert_eq(guide.waiting_for(), "seen", "no hero: his step is skipped")
	var ended: Array = []
	guide.finished.connect(func() -> void: ended.append(true))
	guide.finish()
	assert_true(guide.done and ended.size() == 1, "skipping ends it once")
	guide.finish()
	assert_eq(ended.size(), 1)
	guide.restart()
	facts = {
		"selected": true,
		"formation": 1,
		"orders": 1,
		"tab": &"orders",
		"siege": false,
		"hero_present": true,
		"sector": false,
	}
	guide.update_facts(facts, battle, 0.016)
	guide.update_facts(facts, battle, 0.016)
	guide.update_facts(facts, battle, 0.016)
	assert_eq(guide.waiting_for(), "hero", "an open field skips the wall and tower steps")
	var options := GameOptions.new()
	options.apply({GameOptions.TUTORIAL_KEY: true})
	assert_eq(options.snapshot()[GameOptions.TUTORIAL_KEY], true)
	assert_false(GameOptions.new().tutorial_done, "the new tutorial shows to everyone once")
	guide.queue_free()
	await frames(1)
