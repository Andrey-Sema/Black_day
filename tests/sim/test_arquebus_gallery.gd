extends TestCase
## An occupied gallery is scenery, not another squad, volley or source of events.

const AT := Vector2(1594, 320)
var db: GameDB
var art: SoldierArt
var layer: LandscapeLayer


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.misfortune.jam_chance = 0.0


func _begin() -> void:
	art = SoldierArt.new()
	layer = LandscapeLayer.new()
	layer.galleries.soldiers = art
	tree.root.add_child(layer)
	tree.root.add_child(art)


func _finish() -> void:
	layer.free()
	art.free()


func _world() -> SimWorld:
	var world := SimWorld.new(db, 317, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	return world


func test_real_launch_one_flash_one_shooter_and_three_sprites_on_either_side() -> void:
	_begin()
	_check_flights()
	_finish()


func _check_flights() -> void:
	for direction: float in [-1.0, 1.0]:
		var world := _world()
		var siege := world.siege
		var tower := siege.works.build_tower(AT, &"arquebus")
		if tower == null:
			fail(siege.works.blocker(FieldWorks.TOWER, AT))
			return
		var powder := db.rules.economy.powder_per_shot
		world.supplies = BattleSupplies.new({"powder": 2 * powder}, db.rules.economy)
		world.spawn_squad(&"militia", 1, AT + Vector2(170 * direction, 0), Vector2.LEFT, 1)
		world.tick = 1
		SiegeWarfare.update(world, siege)
		assert_eq(siege.shots.size(), 1)
		if siege.shots.is_empty():
			return
		var shot := siege.shots[0]
		assert_eq(shot.look, &"arquebus")
		assert_eq(world.supplies.powder, powder)
		var checksum := world.checksum()
		var population := world.units.size()
		var foot := FieldWorksArt.tower_foot(siege, tower)
		var camera := BattleCamera.new()
		tree.root.add_child(camera)
		camera.field = Rect2(-4000, -4000, 8000, 8000)
		camera.make_current()
		camera.center_on(foot)
		camera.force_update_scroll()
		var feedback := BattleFeedback.new()
		feedback.soldiers = art
		tree.root.add_child(feedback)
		var ticker := FixedTicker.new(SimWorld.TICK_RATE)
		layer.render(world, camera.visible_area(), Vector2i(0, 1))
		art.render(world, 0.0, camera.visible_area())
		var post := layer.galleries.posts[tower.get_instance_id()]
		assert_eq(post.multimesh.visible_instance_count, 3)
		assert_eq(post.rail.texture, ArquebusGallery.FRONT)
		assert_eq(post.direction, direction)
		assert_eq(post.fired, shot.start_tick)
		assert_eq(post.texture, art._batch(&"arquebusier").node.texture)
		assert_eq(post.material, art._batch(&"arquebusier").node.material)
		assert_eq(post.rail.get_parent(), post)
		var expected := foot + Vector2(53.0 * direction, -295.0 / 3.0)
		var offset := SiegeFlightArt.muzzle_offset(siege, shot)
		assert_true(SiegeFlightArt.flight(shot, shot.start_tick, offset).is_equal_approx(expected))
		assert_eq(
			SiegeFlightArt.flight(shot, shot.hit_tick, offset), BattleSpace.project(shot.point)
		)
		var selection := Selection.new(0)
		ticker.paused = true
		for repeat in 3:
			feedback.update(world, selection, ticker, camera, 0.016)
			layer.render(world, camera.visible_area(), Vector2i(0, 1))
		assert_eq(feedback._effects.size(), 1, "pause cannot replay a shot")
		if not feedback._effects.is_empty():
			assert_true(feedback._effects[0].point.is_equal_approx(expected))
			assert_eq(feedback._effects[0].direction, direction)
		assert_eq(siege.shots.size(), 1)
		assert_eq(world.units.size(), population)
		assert_eq(world.checksum(), checksum)
		feedback.free()
		camera.free()
		world.tick += 9
		SiegeWarfare.update(world, siege)
		layer.galleries.sync(world)
		assert_true(siege.shots.is_empty())
		assert_eq(post.fired, shot.start_tick, "reload lives beyond the flight")
		assert_true(siege.works.damage_tower(tower, tower.hp))
		layer.galleries.sync(world)
		assert_true(layer.galleries.posts.is_empty())
		assert_eq(layer.galleries.get_child_count(), 0)


func test_idle_preparation_and_reload_are_staggered_with_only_one_attack() -> void:
	for lead: int in [1, 2]:
		var cycling: Array[Dictionary] = [{}, {}, {}]
		for age in 60:
			var attacking := 0
			for i in 3:
				var frame := ArquebusGallery.pose(i, lead, 50 + age, age)
				var action := frame / SliceRig.FRAMES
				cycling[i][frame] = true
				if action == SliceRig.Pose.ATTACK:
					assert_eq(i, lead)
					attacking += 1
			assert_eq(attacking, int(age < ArquebusGallery.RECOIL.size()))
		for frames_seen in cycling:
			assert_true(frames_seen.size() >= 12)


func test_western_wall_load_capture_and_no_false_release_on_cooldown() -> void:
	_begin()
	_check_checkpoint()
	_finish()


func _check_checkpoint() -> void:
	var state := CampaignState.start(db, 23, AssaultDirector.Difficulty.RECRUIT, 0)
	CampaignSupplyFixture.commission(db, state)
	CampaignSupplyFixture.stock(db, state)
	state.fort["west_field"] = true
	state.earn("assault", 1300)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	CampaignFort.restore(siege, state.fort)
	var west: SiegeSegment
	for piece in siege.fortress.ring.pieces:
		if siege.fortress.west_section(piece.index) and not piece.gate:
			west = piece
			if piece.band.x > siege.fortress.bounds.position.y + SiegeBattle.TOWER_MARGIN:
				break
	var action := SiegeCommand.Action.BUILD_WALL_TOWER
	var placed := CampaignFort.change(state, db, action, west.index, &"arquebus")
	assert_eq(placed, "")
	if not placed.is_empty():
		return
	var saved := CampaignCodec.encode(state)
	var loaded := CampaignCodec.decode(saved, db)
	assert_true(loaded != null)
	if loaded == null:
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(loaded, db))
	var entry := world.siege.tower_on(west.index)
	assert_true(entry != null)
	if entry == null:
		return
	var foot := MarchFortress.tower_foot(world.siege, entry.site)
	var width := TowerArt.module_width(world.siege, entry)
	assert_true(is_finite(width))
	assert_eq(
		TowerArt.pick_bounds(foot, entry, width, -1.0), TowerArt.pick_bounds(foot, entry, width)
	)
	entry.ready_at = 53
	layer.galleries.sync(world)
	var post := layer.galleries.posts[entry.get_instance_id()]
	assert_eq(post.fired, -1, "a cooldown alone is not a shot")
	assert_eq(post.direction, -1.0)
	assert_eq(post.multimesh.visible_instance_count, 3)
	var block := world.siege.fortress.segment(entry.section)
	block.captured = true
	layer.galleries.sync(world)
	assert_eq(post.multimesh.visible_instance_count, 0)
	assert_true(post.rail.visible)
	entry.hp = 0
	layer.galleries.sync(world)
	assert_true(layer.galleries.posts.is_empty())
	assert_eq(TowerArt.variant(entry), TowerArt.Kind.RUIN)
	var next := BattleSetup.from_replay(db, CampaignBattle.scenario(loaded, db))
	layer.galleries.sync(next)
	assert_eq(layer.galleries.posts.size(), 1)
	var rebuilt := next.siege.tower_on(west.index)
	assert_eq(layer.galleries.posts[rebuilt.get_instance_id()].fired, -1)


func test_distinct_card_and_registered_layers() -> void:
	var card := UiIcons.tower(&"arquebus") as AtlasTexture
	assert_true(card != null)
	if card != null:
		assert_true(card.atlas.resource_path.ends_with("/arquebus_icon.png"))
		assert_true(card.get_height() <= 144 and card.get_width() <= 144)
		assert_eq(UiIcons.tower(&"arquebus"), card)
		assert_true(card != UiIcons.tower(&"bombard"))
	assert_eq(ArquebusGallery.BODY.get_size(), TowerArt.CELL)
	assert_eq(ArquebusGallery.FRONT.get_size(), TowerArt.CELL)
	assert_eq(ArquebusGallery.SHADOW.get_size(), TowerArt.SHADOW_CELL)
