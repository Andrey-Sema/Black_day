extends TestCase
## Front and back views of soldiers (SoldierViews, ArmySpriteCatalog.view_rows): the choice of
## view and its hysteresis, the fallback without art and the atlas of a type with art.

const Fixture := preload("res://tests/view_atlas_fixture.gd")
const VIEW := SoldierViews.View
const KEEP: int = SoldierViews.KEEP


func after_each() -> void:
	Fixture.remove()


func test_mostly_vertical_headings_take_the_front_or_back() -> void:
	assert_eq(SoldierViews.wanted(Vector2(0, 1), VIEW.SIDE), VIEW.FRONT)
	assert_eq(SoldierViews.wanted(Vector2(0, -1), VIEW.SIDE), VIEW.BACK)
	assert_eq(SoldierViews.wanted(Vector2(1, 0), VIEW.SIDE), VIEW.SIDE)
	assert_eq(SoldierViews.wanted(Vector2(-1, 0), VIEW.FRONT), VIEW.SIDE)
	assert_eq(SoldierViews.wanted(Vector2.ZERO, VIEW.BACK), KEEP)
	# A diagonal keeps whatever is drawn: the gap between the two slopes.
	assert_eq(SoldierViews.wanted(Vector2(1, 1), VIEW.SIDE), VIEW.SIDE)
	assert_eq(SoldierViews.wanted(Vector2(1, 1), VIEW.FRONT), VIEW.FRONT)
	assert_eq(SoldierViews.wanted(Vector2(-1, -1), VIEW.BACK), VIEW.BACK)
	# Turning round on the diagonal does not jump from front to back.
	assert_eq(SoldierViews.wanted(Vector2(1, -1), VIEW.FRONT), VIEW.SIDE)


func test_a_view_changes_only_after_being_wanted_for_a_while() -> void:
	var state := SoldierViews.start(VIEW.SIDE)
	for i in SoldierViews.TURN_TICKS - 1:
		state = SoldierViews.next(state, VIEW.FRONT)
		assert_eq(SoldierViews.view_of(state), VIEW.SIDE, "a short turn changes nothing")
	state = SoldierViews.next(state, KEEP)
	state = SoldierViews.next(state, VIEW.FRONT)
	assert_eq(SoldierViews.view_of(state), VIEW.FRONT, "no preference keeps the count")
	# Wanting the drawn view again starts over, and so does wanting a third one.
	state = SoldierViews.next(state, VIEW.BACK)
	state = SoldierViews.next(state, VIEW.FRONT)
	for i in SoldierViews.TURN_TICKS - 1:
		state = SoldierViews.next(state, VIEW.BACK)
	state = SoldierViews.next(state, VIEW.SIDE)
	assert_eq(SoldierViews.view_of(state), VIEW.FRONT)
	for i in SoldierViews.TURN_TICKS - 1:
		state = SoldierViews.next(state, VIEW.SIDE)
	assert_eq(SoldierViews.view_of(state), VIEW.SIDE)
	assert_eq(SoldierViews.start(KEEP), VIEW.SIDE)
	assert_eq(SoldierViews.start(VIEW.BACK), VIEW.BACK)


func test_a_heading_wavering_at_a_border_does_not_flicker() -> void:
	for first: int in [VIEW.SIDE, VIEW.FRONT]:
		var state := SoldierViews.start(first)
		# Around the border he would have to cross: 53 degrees from the side, 37 from the front.
		var border := 53.0 if first == VIEW.SIDE else 37.0
		for i in 60:
			var angle := deg_to_rad(border + (3.0 if i % 2 == 0 else -3.0))
			var toward := Vector2.from_angle(angle)
			state = SoldierViews.next(
				state, SoldierViews.wanted(toward, SoldierViews.view_of(state))
			)
			assert_eq(SoldierViews.view_of(state), first, "tick %d from %d" % [i, first])


func test_heading_is_the_foe_then_the_walk_then_the_squad_front() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 3, Rect2(-500, -500, 1000, 1000))
	var squad := world.spawn_squad(&"swordsman", 0, Vector2.ZERO, Vector2.DOWN)
	var foes := world.spawn_squad(&"swordsman", 1, Vector2(200, 0), Vector2.LEFT)
	var unit := squad.members[0]
	unit.velocity = Vector2.ZERO
	assert_eq(SoldierViews.heading(world, unit, squad), squad.facing)
	unit.velocity = Vector2(unit.def.speed, 0)
	assert_eq(SoldierViews.heading(world, unit, squad), unit.velocity)
	unit.velocity = Vector2(1, 0)
	assert_eq(SoldierViews.heading(world, unit, squad), squad.facing, "a nudge is not a walk")
	unit.state = SimUnit.State.ATTACKING
	unit.target_id = foes.members[0].id
	foes.members[0].pos = unit.pos + Vector2(0, -20)
	assert_eq(SoldierViews.heading(world, unit, squad), Vector2(0, -20))


func test_without_art_nothing_changes() -> void:
	Fixture.install([])
	for kind: StringName in ArmySpriteCatalog.KINDS:
		assert_eq(ArmySpriteCatalog.view_rows(kind), ArmySpriteCatalog.NO_VIEWS, str(kind))
		var rows := ArmySpriteCatalog.render_row_count(kind)
		assert_eq(ArmySpriteCatalog.atlas_row_count(kind), rows, str(kind))
	var world := _vertical_world()
	var art := _reference_art()
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	for batch: SoldierArt.Batch in art._batches.values():
		assert_true(batch.views.is_empty())
		for i in batch.ids.size():
			var unit := batch.units[i]
			assert_eq(batch.frames[i], art.unit_frame(unit, world.tick))
			var state := SoldierFacing.start(
				SoldierFacing.wanted(world, unit, world.get_squad(unit.squad_id))
			)
			assert_eq(batch.facings[i], float(SoldierFacing.side(state)))
	art.free()


func test_a_view_needs_its_atlas_and_mask_at_the_right_size() -> void:
	Fixture.install(["archer_front", "swordsman_front", "swordsman_back", "pikeman_front"])
	DirAccess.remove_absolute(Fixture.ROOT + "swordsman_front_mask.png")
	Image.create_empty(192, 144, false, Image.FORMAT_RGBA8).save_png(
		Fixture.ROOT + "pikeman_front_atlas.png"
	)
	ArmySpriteCatalog.set_view_root(Fixture.ROOT)
	var swordsman := ArmySpriteCatalog.render_row_count(&"swordsman")
	assert_eq(ArmySpriteCatalog.view_rows(&"swordsman"), Vector2i(-1, swordsman), "no front mask")
	var archer := ArmySpriteCatalog.render_row_count(&"archer")
	assert_eq(ArmySpriteCatalog.view_rows(&"archer"), Vector2i(archer, -1), "no back")
	assert_eq(ArmySpriteCatalog.view_rows(&"pikeman"), ArmySpriteCatalog.NO_VIEWS, "wrong size")
	assert_eq(ArmySpriteCatalog.view_rows(&"militia"), ArmySpriteCatalog.NO_VIEWS)


func test_the_atlas_holds_the_views_unmirrored_below_the_side_rows() -> void:
	Fixture.install([])
	var side := ArmySpriteCatalog.render_texture(&"swordsman").get_image()
	Fixture.install(["swordsman_front", "swordsman_back"])
	var atlas := ArmySpriteCatalog.render_texture(&"swordsman").get_image()
	var rows := ArmySpriteCatalog.view_rows(&"swordsman")
	var height := ArmySpriteCatalog.atlas_row_count(&"swordsman") * int(ArmySpriteCatalog.CELL.y)
	assert_eq(atlas.get_size(), Vector2i(side.get_width(), height))
	assert_eq(rows.y, rows.x + ArmySpriteCatalog.VIEW_ROWS)
	var kept := atlas.get_region(Rect2i(Vector2i.ZERO, side.get_size()))
	assert_true(kept.get_data() == side.get_data(), "the side rows are unchanged")
	var size := Fixture.size()
	for view in 2:
		var top := rows[view] * int(ArmySpriteCatalog.CELL.y)
		var body := atlas.get_region(Rect2i(Vector2i(0, top), size))
		var mask := atlas.get_region(Rect2i(Vector2i(size.x, top), size))
		assert_true(body.get_data() == Fixture.atlas(view == 1).get_data(), "view %d body" % view)
		assert_true(mask.get_data() == Fixture.mask().get_data(), "view %d mask" % view)


func test_views_take_their_rows_unmirrored_and_other_poses_stay_side_on() -> void:
	Fixture.install(["swordsman_front", "swordsman_back", "archer_front"])
	var world := _vertical_world()
	var art := _reference_art()
	var front := ArmySpriteCatalog.view_rows(&"swordsman").x
	var back := ArmySpriteCatalog.view_rows(&"swordsman").y
	var down := world.squads[0].members[0]
	var up := world.squads[1].members[0]
	var archer := world.squads[2].members[0]
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	var idle := ((world.tick + down.id) / 4) % SliceRig.FRAMES
	_expect(art, down, VIEW.FRONT, front + SliceRig.Pose.IDLE, idle)
	idle = ((world.tick + up.id) / 4) % SliceRig.FRAMES
	_expect(art, up, VIEW.BACK, back + SliceRig.Pose.IDLE, idle)
	# The second squad looks up and a little left: drawn side on it would be mirrored.
	assert_true(SoldierFacing.wanted(world, up, world.squads[1]) == -1)
	idle = ((world.tick + archer.id) / 4) % SliceRig.FRAMES
	_expect(art, archer, VIEW.SIDE, SliceRig.Pose.IDLE, idle)
	# A strike (the second swing has no row of its own in a view) and then a hit.
	art.strikes[down.id] = world.tick + SoldierArt.ATTACK_TICKS
	art._alt_strikes[down.id] = art.strikes[down.id]
	art.flashes[up.id] = world.tick + SoldierArt.HIT_TICKS
	world.tick += 1
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	var batch: SoldierArt.Batch = art._batches[&"swordsman"]
	assert_eq(batch.attack2_row, 7, "the swordsman has a second swing")
	var swing := SoldierArt.one_shot(world.tick, art.strikes[down.id], SoldierArt.ATTACK_TICKS)
	_expect(art, down, VIEW.FRONT, front + SliceRig.Pose.ATTACK, swing)
	var recoil := SoldierArt.one_shot(world.tick, art.flashes[up.id], SoldierArt.HIT_TICKS)
	_expect(art, up, VIEW.SIDE, SliceRig.Pose.HIT, recoil)
	var at := batch.ids.find(up.id)
	assert_eq(batch.facings[at], -1.0, "the side view keeps mirroring")
	assert_eq(roundi(batch.frames[at].g), 1, "the team tint stays")
	art.free()


func test_a_view_with_a_hit_row_recoils_in_it() -> void:
	Fixture.rows = ArmySpriteCatalog.VIEW_ROWS_HIT
	Fixture.install(["swordsman_front", "swordsman_back"])
	Fixture.rows = ArmySpriteCatalog.VIEW_ROWS
	var rows := ArmySpriteCatalog.view_rows(&"swordsman")
	assert_eq(rows.y, rows.x + ArmySpriteCatalog.VIEW_ROWS_HIT)
	assert_eq(
		ArmySpriteCatalog.atlas_row_count(&"swordsman"), rows.y + ArmySpriteCatalog.VIEW_ROWS_HIT
	)
	var world := _vertical_world()
	var art := _reference_art()
	var up := world.squads[1].members[0]
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	art.flashes[up.id] = world.tick + SoldierArt.HIT_TICKS
	world.tick += 1
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	var recoil := SoldierArt.one_shot(world.tick, art.flashes[up.id], SoldierArt.HIT_TICKS)
	_expect(art, up, VIEW.BACK, rows.y + SoldierViews.HIT_ROW, recoil)
	art.free()


func test_climbers_take_the_climb_row_in_their_view() -> void:
	Fixture.install(["swordsman_back"])
	var world := _vertical_world()
	var art := _reference_art()
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	var down := world.squads[0].members[0]
	var up := world.squads[1].members[0]
	for unit: SimUnit in [down, up]:
		unit.pos += Vector2(0, -150)
		unit.prev_pos = unit.pos
	world.tick += 1
	art.render(world, 0.5, SoldierArt.VISIBLE_BOUNDS)
	assert_true(art.crossing.climbing(up.id) and art.crossing.climbing(down.id))
	art.glide(0.75, 0.007)
	var back := ArmySpriteCatalog.view_rows(&"swordsman").y
	var step := (world.tick / 2) % SliceRig.FRAMES
	_expect_drawn(art, up, back + SoldierViews.CLIMB_ROW, step, 1.0)
	_expect_drawn(art, down, SliceRig.Pose.WALK, step, 1.0)
	art.free()


func test_a_gallop_stays_side_on() -> void:
	Fixture.install(["scout_rider_front"])
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 4, Rect2(-500, -500, 1000, 1000))
	var squad := world.spawn_squad(&"scout_rider", 0, Vector2.ZERO, Vector2.DOWN)
	var rider := squad.members[0]
	rider.velocity = Vector2(0, rider.def.speed)
	var art := _reference_art()
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	var front := ArmySpriteCatalog.view_rows(&"scout_rider").x
	var trot := (world.tick / 3 + rider.id) % SliceRig.FRAMES
	_expect(art, rider, VIEW.FRONT, front + SliceRig.Pose.WALK, trot)
	rider.run_ticks = 4
	world.tick += 1
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	var gallop := (world.tick * 2 / 3 + rider.id) % SliceRig.FRAMES
	_expect(art, rider, VIEW.SIDE, ArmySpriteCatalog.GALLOP_ROW, gallop)
	art.free()


## Two swordsman squads looking down and up (the second a little to the left) and archers
## looking up, all standing.
func _vertical_world() -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 8, Rect2(-800, -800, 1600, 1600))
	world.spawn_squad(&"swordsman", 0, Vector2(-200, -100), Vector2.DOWN)
	world.spawn_squad(&"swordsman", 1, Vector2(200, 100), Vector2(-0.4, -0.9))
	world.spawn_squad(&"archer", 0, Vector2(0, -300), Vector2.UP)
	return world


func _reference_art() -> SoldierArt:
	var was := NativeBridge.enabled
	NativeBridge.enabled = false
	var art := SoldierArt.new()
	NativeBridge.enabled = was
	tree.root.add_child(art)
	return art


func _expect(art: SoldierArt, unit: SimUnit, view: int, row: int, frame: int) -> void:
	for batch: SoldierArt.Batch in art._batches.values():
		var at := batch.ids.find(unit.id)
		if at < 0:
			continue
		var tile := roundi(batch.frames[at].r * 255.0)
		assert_eq(tile, row * SliceRig.FRAMES + frame, "soldier %d: row and frame" % unit.id)
		var drawn := int(batch.views[at]) if at < batch.views.size() else VIEW.SIDE
		assert_eq(drawn, view, "soldier %d: view" % unit.id)
		if view != VIEW.SIDE:
			assert_eq(batch.facings[at], 1.0, "soldier %d: not mirrored" % unit.id)
		return
	fail("soldier %d is not drawn" % unit.id)


## The record sent to the renderer: the frame tile and the x scale.
func _expect_drawn(art: SoldierArt, unit: SimUnit, row: int, frame: int, side: float) -> void:
	for batch: SoldierArt.Batch in art._batches.values():
		var at := batch.ids.find(unit.id)
		if at < 0:
			continue
		var record := (batch.body_count + at) * SoldierArt.STRIDE
		var tile := roundi(batch.buffer[record + 8] * 255.0)
		assert_eq(tile, row * SliceRig.FRAMES + frame, "soldier %d climbs" % unit.id)
		assert_eq(signf(batch.buffer[record]), side, "soldier %d: x scale" % unit.id)
		return
	fail("soldier %d is not drawn" % unit.id)
