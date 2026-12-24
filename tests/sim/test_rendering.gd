extends TestCase
## Drawing work tied to the simulation tick: the landscape layer redraws only on a new tick,
## and soldiers regroup (cull, depth sort, frames) once per tick while every frame only
## moves them, writing one MultiMesh buffer per atlas.


## Records the poses a CanvasLoop asks for, in or out of a recording.
class LoopProbe:
	extends Node2D
	var recording: bool = false
	var poses: Array[float] = []

	func _draw() -> void:
		if recording:
			CanvasLoop.begin(10)
		CanvasLoop.paint(self, 10.0, 8.0, 4, func(at: float) -> void: poses.append(at))
		CanvasLoop.end()


var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_landscape_redraws_only_when_the_battle_changes() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(4, 1, 0))
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	var view := Rect2(0, 0, 1600, 900)
	for i in 5:
		layer.render(world, view.grow(i), Vector2i(0, 1))
		await frames(1)
	assert_eq(layer.redraws, 1, "same tick, a siege: one drawing despite camera moves")
	assert_eq(layer.live_redraws, 1, "the ground and the engines once too")
	var key := LandscapeLayer.masonry_key(world)
	world.step()
	assert_eq(LandscapeLayer.masonry_key(world), key, "a quiet tick leaves the fortress as it was")
	layer.render(world, view, Vector2i(0, 1))
	await frames(1)
	assert_eq(layer.redraws, 1, "a new tick does not redraw an unchanged fortress")
	assert_eq(layer.live_redraws, 2, "a new tick redraws the ground and the engines")
	layer.render(world, view, Vector2i(2, 1))
	await frames(1)
	assert_eq(layer.redraws, 2, "a new palette redraws")
	var gate := world.siege.fortress.segments[world.siege.fortress.gate_index]
	gate.leaves_open = not gate.leaves_open
	layer.render(world, view, Vector2i(2, 1))
	await frames(1)
	assert_eq(layer.redraws, 3, "the gate's leaves redraw the fortress on the same tick")
	var field := BattleSetup.open_field(db, 2, {&"pikeman": 1}, {&"archer": 1})
	layer.render(field, view, Vector2i(2, 1))
	await frames(1)
	var ground := layer.live_redraws
	layer.render(field, view.grow(30.0), Vector2i(2, 1))
	await frames(1)
	assert_eq(layer.live_redraws, ground + 1, "an open field's sky follows the camera")
	assert_true(layer._chunks.is_empty(), "an open field has no fortress")
	assert_eq(layer.redraws, 3, "and its camera draws none")
	layer.queue_free()
	await frames(1)


## A fortification order rebuilds the battle: what looks new is drawn at once, the rest of the
## castle over the next frames, and every canvas ends up showing the new battle.
func test_a_fortification_order_redraws_the_castle_over_several_frames() -> void:
	var state := CampaignState.start(db, 72, 0, 0)
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	var view := Rect2(0, 0, 1600, 900)
	var before := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	layer.render(before, view, Vector2i(0, 1), {}, 0, state)
	await frames(1)
	var steps := layer._chunks.size()
	assert_true(steps > LandscapeLayer.LATE_PER_FRAME, "a castle of many canvases")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var section := world.siege.fortress.segments[0]
	section.hp = section.max_hp / 4
	layer.render(world, view, Vector2i(0, 1), {}, 0, state)
	await frames(1)
	var fresh := 0
	for chunk in layer._chunks:
		fresh += int(chunk.drawn == 2)
		if chunk.step.name == "wall %d" % section.index:
			assert_eq(chunk.drawn, 2, "the changed section shows at once")
	assert_true(fresh < steps, "not the whole castle in one frame: %d of %d" % [fresh, steps])
	for i in ceili(float(steps) / LandscapeLayer.LATE_PER_FRAME):
		layer.render(world, view, Vector2i(0, 1), {}, 0, state)
		await frames(1)
	for chunk in layer._chunks:
		assert_eq(chunk.drawn, 2, "%s shows the new battle" % chunk.step.name)
	layer.render(world, view, Vector2i(2, 1), {}, 0, state)
	await frames(1)
	for chunk in layer._chunks:
		assert_eq(chunk.drawn, 3, "a palette redraws %s at once" % chunk.step.name)
	layer.queue_free()
	await frames(1)


## The fortress lies on a canvas per step (FortressChunks): a crack in one section redraws
## that section, not the castle.
func test_a_damaged_section_redraws_only_its_own_canvas() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(4, 1, 0))
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	var view := Rect2(0, 0, 1600, 900)
	layer.render(world, view, Vector2i(0, 1))
	await frames(1)
	var steps := layer._chunks.size()
	assert_true(steps > 5, "the fortress lies on a canvas per step")
	assert_eq(layer.chunk_redraws, steps, "the first drawing draws them all")
	for chunk in layer._chunks:
		assert_eq(chunk.drawn, 1, "%s drawn once" % chunk.step.name)
	var section := world.siege.fortress.segments[0]
	section.hp = section.max_hp / 2
	layer.render(world, view, Vector2i(0, 1))
	await frames(1)
	assert_eq(layer.redraws, 2, "the crack redraws the fortress")
	var redrawn: Array[String] = []
	for chunk in layer._chunks:
		if chunk.drawn > 1:
			redrawn.append(chunk.step.name)
	assert_true("wall %d" % section.index in redrawn, "its own section: %s" % [redrawn])
	assert_true(redrawn.size() <= 2, "and little else: %s" % [redrawn])
	assert_eq(layer._chunks.size(), steps, "the same steps")
	layer.render(world, view, Vector2i(1, 1))
	await frames(1)
	assert_eq(layer.chunk_redraws, steps * 2 + redrawn.size(), "a palette redraws them all")
	layer.queue_free()
	await frames(1)


## With the bars off (GameOptions.battle_bars) the damage shows by the art alone.
func test_the_fortress_bars_can_be_switched_off() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(4, 1, 0))
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	var view := Rect2(0, 0, 1600, 900)
	layer.render(world, view, Vector2i(0, 1))
	await frames(1)
	var held := 0
	var painted: Array[int] = []
	for chunk in layer._chunks:
		held += chunk.bars.size()
		chunk.bars.assign([func(_on: Node2D) -> void: painted.append(1)])
	assert_true(held > 0, "the fortress holds its bars back")
	layer._live.queue_redraw()
	await frames(1)
	assert_eq(painted.size(), layer._chunks.size(), "shown by default")
	painted.clear()
	layer.conditions = false
	await frames(2)
	assert_true(SiegeView.conditions, "the switch holds only while the layer draws")
	assert_eq(painted.size(), 0, "none once switched off")
	layer.queue_free()
	await frames(1)


## The fortress's canvas follows the stages of damage its art shows, not every hit: the health
## bars are drawn over it on each tick.
func test_fortress_key_follows_damage_stages_not_hit_points() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(4, 1, 0))
	var siege := world.siege
	var section := siege.fortress.segments[0]
	var key := LandscapeLayer.masonry_key(world)
	section.hp -= 1
	assert_eq(section.state(), SiegeSegment.State.INTACT, "a scratch does not breach the wall")
	var wall_light := LandscapeLayer.masonry_key(world)
	assert_true(wall_light != key, "an authored wall shows damage on the first hit")
	section.hp -= 1
	assert_eq(LandscapeLayer.masonry_key(world), wall_light, "another light hit only moves the bar")
	section.hp = section.max_hp / 2
	var damaged := LandscapeLayer.masonry_key(world)
	assert_true(damaged != wall_light, "the wall changes to heavy damage at half health")
	section.hp -= 1
	assert_eq(LandscapeLayer.masonry_key(world), damaged, "another heavy hit only moves the bar")
	section.heat_until = world.tick + 40
	assert_true(LandscapeLayer.masonry_key(world) != damaged, "a burning wall shows its fire")
	section.heat_until = 0
	assert_eq(LandscapeLayer.masonry_key(world), damaged, "the fire out, as before")
	assert_false(siege.towers.is_empty(), "the commander's siege has towers")
	var tower: SiegeTower = siege.towers.values()[0]
	var most := tower.max_hp(siege.catalog)
	tower.hp = most - 1
	var scratched := LandscapeLayer.masonry_key(world)
	if StructureDamageArt.has_texture(
		"towers/" + String(tower.profile.id), StructureDamageArt.Stage.LIGHT
	):
		assert_true(scratched != damaged, "approved light damage has its own retained art")
	else:
		assert_eq(scratched, damaged, "a tower without new art still looks whole")
	tower.hp = most - 2
	assert_eq(
		LandscapeLayer.masonry_key(world),
		scratched,
		"another hit in the same stage is not a redraw"
	)
	tower.hp = most / 2 - 1
	assert_true(LandscapeLayer.masonry_key(world) != scratched, "below half a tower is worn")


## A loop recorded into a canvas draws every pose of its period once; outside a recording only
## the pose of the tick.
func test_canvas_loop_records_every_pose_of_its_period() -> void:
	var canvas := LoopProbe.new()
	tree.root.add_child(canvas)
	await frames(1)
	assert_eq(canvas.poses, [10.0], "outside a recording: the pose of the tick")
	canvas.recording = true
	canvas.poses.clear()
	canvas.queue_redraw()
	await frames(1)
	assert_eq(canvas.poses, [0.0, 2.0, 4.0, 6.0], "a recording: the loop's own ticks, in order")
	assert_false(CanvasLoop.record, "the recording ends with the draw")
	canvas.queue_free()
	await frames(1)


func test_soldiers_regroup_once_per_tick_and_fill_the_multimesh_buffer() -> void:
	var world := BattleSetup.open_field(db, 7, {&"pikeman": 3, &"archer": 2}, {&"swordsman": 3})
	var art := SoldierArt.new()
	tree.root.add_child(art)
	var view := Rect2(-2000, -2000, 8000, 6000)
	art.render(world, 0.0, view, 0.016)
	var drawn := 0
	for batch: SoldierArt.Batch in art._batches.values():
		drawn += batch.count
		assert_eq(batch.frames.size(), batch.units.size())
		assert_true(batch.buffer.size() >= batch.count * SoldierArt.STRIDE)
		assert_eq(batch.node.multimesh.visible_instance_count, batch.count)
		if batch.count > 0:
			var first := batch.units[0]
			var foot: Vector2 = art.drawn[first.id]
			var origin_x := foot.x + batch.center.x * batch.buffer[0]
			assert_near(batch.buffer[3], origin_x, 0.01, "origin written for the first sprite")
			assert_eq(batch.buffer[5], 1.0, "unit scale on the y axis")
	assert_eq(drawn, world.units.size(), "every soldier is drawn once")
	var grouped := art._grouped_tick
	art.render(world, 0.5, view, 0.016)
	assert_eq(art._grouped_tick, grouped, "same tick: no regrouping")
	world.step()
	art.render(world, 0.0, view, 0.016)
	assert_eq(art._grouped_tick, world.tick, "a new tick regroups")
	art.render(world, 0.0, view.grow(1.0), 0.016)
	assert_eq(art._grouped_cull, SoldierArt._snapped(view.grow(105.0)))
	for batch: SoldierArt.Batch in art._batches.values():
		for i in range(1, batch.units.size()):
			assert_true(batch.units[i - 1].pos.y <= batch.units[i].pos.y, "depth order")
	art.reset()
	assert_true(art._def_batch.is_empty(), "a reset forgets the cached atlases")
	art.queue_free()
	await frames(1)


## Order bubbles are redrawn only while there are bubbles (and once more to erase the last);
## the empty layer used to redraw on every frame.
func test_order_bubbles_redraw_only_while_shown() -> void:
	var world := BattleSetup.open_field(db, 4, {&"pikeman": 1}, {&"archer": 1})
	var voice := OrderVoice.new()
	tree.root.add_child(voice)
	voice.paint(world, {})
	await frames(2)
	var idle := voice.redraws
	for i in 3:
		voice.update(0.016)
		await frames(1)
	assert_eq(voice.redraws, idle, "no bubbles: no redraws")
	var ids := PackedInt32Array([world.squads[0].id])
	voice.acknowledge(MoveCommand.create(1, ids, Vector2(500, 200)))
	voice.update(0.016)
	await frames(1)
	assert_eq(voice.redraws, idle + 1, "a bubble is drawn")
	voice.update(OrderVoice.BUBBLE_SECONDS)
	await frames(1)
	assert_eq(voice.redraws, idle + 2, "the expired bubble is erased")
	voice.update(0.016)
	await frames(1)
	assert_eq(voice.redraws, idle + 2, "then the layer rests")
	voice.update(OrderVoice.COOLDOWN)
	voice.acknowledge(MoveCommand.create(1, ids, Vector2(520, 200)))
	voice.reset()
	await frames(1)
	assert_eq(voice.redraws, idle + 3, "a reset erases the bubbles at once")
	voice.queue_free()
	await frames(1)


func test_statistics_panel_refreshes_after_events_hidden_or_visible() -> void:
	var world := SimWorld.new(db, 7, db.siege.march_field())
	SiegeSetup.install(world, false)
	var panel := StatsPanel.new()
	tree.root.add_child(panel)
	var allies := world.spawn_squad(&"swordsman", 0, Vector2(180, 220), Vector2.RIGHT)
	var enemies := world.spawn_squad(&"pikeman", 1, Vector2(350, 220), Vector2.LEFT)
	var hit := SimEvent.between(SimEvent.Type.HIT, allies.members[0], enemies.members[0], 5)
	hit.critical = true
	panel.refresh()
	var initial := panel._body.text
	panel.hide()
	panel.stats.feed(world, [hit], 0)
	panel.refresh()
	assert_eq(panel._body.text, initial, "do not update while hidden")
	panel.show()
	_assert_stats_refresh(panel)
	var death := SimEvent.between(SimEvent.Type.DIED, enemies.members[0], enemies.members[0])
	panel.stats.feed(world, [death], 0)
	_assert_stats_refresh(panel)
	var engine := world.siege.add_machine(
		&"ram", world.siege.fortress.gate_index, Vector2(350, 220), true
	)
	panel.stats.feed(world, [], 0)
	engine.state = SiegeMachine.State.DESTROYED
	panel.stats.feed(world, [], 0)
	_assert_stats_refresh(panel)
	panel.stats.reset()
	_assert_stats_refresh(panel)
	panel.free()


func test_statistics_panel_refreshes_on_locale_change_and_stats_replacement() -> void:
	var old_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	var catalog := Translation.new()
	catalog.locale = "fr"
	catalog.add_message("Enemies slain %d · our losses %d", "Ennemis %d · pertes %d")
	TranslationServer.add_translation(catalog)
	var world := BattleSetup.open_field(db, 7, {&"pikeman": 1}, {&"swordsman": 1})
	var soldier: SimUnit = world.units[0]
	var death := SimEvent.between(SimEvent.Type.DIED, soldier, soldier)
	var panel := StatsPanel.new()
	tree.root.add_child(panel)
	panel.stats.feed(world, [death], 0)
	panel.refresh()
	TranslationServer.set_locale("fr")
	_assert_stats_refresh(panel)
	var current_revision := panel.stats.display_revision
	panel.stats = BattleStats.new()
	panel.stats.reset()
	assert_eq(panel.stats.display_revision, current_revision, "replacement shares a revision")
	_assert_stats_refresh(panel)
	panel.free()
	TranslationServer.remove_translation(catalog)
	TranslationServer.set_locale(old_locale)


func _assert_stats_refresh(panel: StatsPanel) -> void:
	var previous := panel._body.text
	panel.refresh()
	assert_eq(panel._body.text, panel.stats.describe())
	assert_true(panel._body.text != previous, "a changed statistic must be shown")
