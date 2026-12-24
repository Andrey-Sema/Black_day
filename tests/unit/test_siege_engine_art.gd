extends TestCase
## The engines' pictures (SiegeEngineArt): a sheet per side, frames that follow the machine.

const KINDS: Array[StringName] = [
	&"ram",
	&"ogre_ram",
	&"catapult",
	&"trebuchet",
	&"ballista",
	&"bombard",
	&"siege_tower",
	&"great_tower"
]


func test_every_sheet_holds_its_cells() -> void:
	for kind: StringName in SiegeEngineArt.CELLS:
		for view: SiegeEngineArt.View in SiegeEngineArt.View.values():
			var box := SiegeEngineArt.cell(kind, view)
			var size := Vector2i(Vector2(box.x, box.y) * SiegeEngineArt.DENSITY)
			var count := SiegeEngineArt.ROLL + SiegeEngineArt.SWING
			if kind in [&"catapult", &"trebuchet"]:
				count += SiegeEngineArt.SPARE
			var grid := Vector2i(count / 2, 2) if kind != &"wreck" else Vector2i.ONE
			var image := SiegeEngineArt.sheet(kind, view).get_image()
			var what := "%s from the %s" % [kind, SiegeEngineArt.NAMES[view]]
			assert_eq(image.get_size(), size * grid, what)
			assert_true(image.get_width() <= 4096, what)
			var before := PackedByteArray()
			for i in grid.x * grid.y:
				var at := Vector2i(i % grid.x, i / grid.x) * size
				var cell := image.get_region(Rect2i(at, size))
				assert_true(cell.get_used_rect().has_area(), "%s %d" % [what, i])
				assert_true(cell.get_data() != before, "%s %d moves" % [what, i])
				before = cell.get_data()


func test_an_engine_turns_to_the_wall_it_goes_for() -> void:
	assert_eq(SiegeEngineArt.view_facing(Vector2.LEFT), SiegeEngineArt.View.SIDE)
	assert_eq(SiegeEngineArt.view_facing(Vector2.RIGHT), SiegeEngineArt.View.SIDE)
	# The northern wall is met going down the screen, the southern one going up.
	assert_eq(SiegeEngineArt.view_facing(Vector2.DOWN), SiegeEngineArt.View.FRONT)
	assert_eq(SiegeEngineArt.view_facing(Vector2.UP), SiegeEngineArt.View.BACK)
	var east := SiegeEngineArt.muzzle(&"bombard", SiegeEngineArt.View.SIDE, 1.0)
	var west := SiegeEngineArt.muzzle(&"bombard", SiegeEngineArt.View.SIDE, -1.0)
	assert_true(east.x < 0.0 and is_equal_approx(west.x, -east.x))
	var down := SiegeEngineArt.muzzle(&"bombard", SiegeEngineArt.View.FRONT, 1.0)
	var up := SiegeEngineArt.muzzle(&"bombard", SiegeEngineArt.View.BACK, 1.0)
	assert_true(is_zero_approx(down.x) and is_zero_approx(up.x) and up.y < down.y)


func test_frames_follow_the_machine() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind in KINDS:
		var machine := SiegeMachine.new(1, db.siege.machines[kind], 0, Vector2(900, 400))
		var rolled: Dictionary[int, bool] = {}
		for i in 40:
			machine.pos.x -= 1.0
			var cell := SiegeEngineArt.frame(machine, i)
			assert_true(cell < SiegeEngineArt.ROLL, "%s rolls" % kind)
			rolled[cell] = true
		assert_eq(rolled.size(), SiegeEngineArt.ROLL, "%s turns its wheels" % kind)
		machine.state = SiegeMachine.State.WORK
		machine.shots = 1
		var period := machine.profile.period
		machine.ready_at = 100 + period
		var worked: Dictionary[int, bool] = {}
		for tick in range(100, 100 + period):
			worked[SiegeEngineArt.frame(machine, tick)] = true
		assert_true(worked.size() >= 6, "%s works in %d frames" % [kind, worked.size()])
		if machine.profile.mode != &"access":
			assert_true(
				(
					SiegeEngineArt.frame(machine, 100)
					!= SiegeEngineArt.frame(machine, 100 + period * 3 / 5)
				),
				"%s strikes" % kind
			)
	var tower := SiegeMachine.new(1, db.siege.machines[&"siege_tower"], 0, Vector2.ZERO)
	tower.state = SiegeMachine.State.ACCESS
	assert_eq(SiegeEngineArt.frame(tower, 5), SiegeEngineArt.ROLL + SiegeEngineArt.SWING - 1)


func test_missiles_turn_in_flight() -> void:
	var seen: Dictionary[int, bool] = {}
	for age in 22:
		seen[ProjectileArt.spin_frame(age)] = true
	assert_eq(seen.size(), ProjectileArt.SPIN_FRAMES)
	var size := ProjectileArt.SPIN.get_size()
	var cells := Vector2(ProjectileArt.SPIN_FRAMES, ProjectileArt.SPIN_ROWS.size())
	assert_eq(size, cells * ProjectileArt.SPIN_CELL)


func test_the_crew_serves_its_engine_and_never_jumps() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for view: SiegeEngineArt.View in SiegeEngineArt.View.values():
		var size := SiegeCrewArt.sheet(view).get_size()
		var cells := Vector2(SliceRig.FRAMES, SiegeCrewArt.Act.size() * 2)
		assert_eq(size, cells * ArmySpriteCatalog.CELL, "crew sheet %s" % view)
	for kind in KINDS:
		var machine := SiegeMachine.new(1, db.siege.machines[kind], 0, Vector2(900, 400))
		assert_true(SiegeCrewArt.men(machine, 5, SiegeEngineArt.View.SIDE, 1.0).size() >= 2, kind)
		machine.state = SiegeMachine.State.WORK
		machine.shots = 1
		var period := machine.profile.period
		var seen: Dictionary[int, bool] = {}
		var last: Array[SiegeCrewArt.Man] = []
		for tick in range(100, 100 + period * 2):
			machine.ready_at = 100 + period * (1 + (tick - 100) / period)
			var crew := SiegeCrewArt.men(machine, tick, SiegeEngineArt.View.SIDE, 1.0)
			assert_true(crew.size() >= 2, "%s is served" % kind)
			for i in mini(crew.size(), last.size()):
				var step := crew[i].at.distance_to(last[i].at)
				if step > 12.0:
					fail("%s: man %d jumps %.0f px at tick %d" % [kind, i, step, tick])
			for man in crew:
				seen[man.act] = true
			last = crew
		if SiegeCrewArt.PARTS.has(machine.profile.mode):
			assert_true(seen.size() >= 2, "%s has work for its crew" % kind)
	var tower := SiegeMachine.new(1, db.siege.machines[&"siege_tower"], 0, Vector2.ZERO)
	tower.state = SiegeMachine.State.ACCESS
	assert_eq(SiegeCrewArt.men(tower, 5, SiegeEngineArt.View.SIDE, 1.0).size(), 0)
