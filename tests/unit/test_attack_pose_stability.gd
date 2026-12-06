extends TestCase


func test_attacks_keep_their_pose_while_other_hits_land() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var striker := SimUnit.new(1, db.get_unit(&"swordsman"), 0, Vector2.ZERO)
	var target := SimUnit.new(2, db.get_unit(&"militia"), 1, Vector2.ZERO)
	var art := SoldierArt.new()
	for cue: SimEvent.Type in [SimEvent.Type.SWING, SimEvent.Type.FIRE]:
		art.events([], 20)
		# Both orders of the collected queue must land on the attack animation.
		art.events(
			[
				SimEvent.between(SimEvent.Type.HIT, target, striker),
				SimEvent.between(cue, striker, target)
			],
			21
		)
		assert_eq(_tile(art.unit_frame(striker, 21)), 0)
		for tick in range(22, 31):
			art.events([SimEvent.between(SimEvent.Type.HIT, target, striker)], tick)
			assert_eq(_tile(art.unit_frame(striker, tick)), (tick - 21) * SliceRig.FRAMES / 10)
		art.events([], 32)
		art.flashes.clear()
		art.strikes.clear()
	(
		art
		. events(
			[
				SimEvent.between(SimEvent.Type.SWING, striker, target),
				SimEvent.between(SimEvent.Type.HIT, target, striker),
			],
			40
		)
	)
	assert_eq(_tile(art.unit_frame(striker, 40)), 0, "attack wins even when the hit is last")
	art.free()


func test_repeated_hits_do_not_restart_an_idle_recoil_clip() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var striker := SimUnit.new(1, db.get_unit(&"militia"), 0, Vector2.ZERO)
	var target := SimUnit.new(2, db.get_unit(&"militia"), 1, Vector2.ZERO)
	var art := SoldierArt.new()
	for tick in range(20, 26):
		art.events([SimEvent.between(SimEvent.Type.HIT, target, striker)], tick)
		assert_eq(roundi(art.unit_frame(striker, tick).r * 255), SliceRig.Pose.HIT * 6 + tick - 20)
	art.free()


static func _tile(frame: Color) -> int:
	return roundi(frame.r * 255) - SliceRig.Pose.ATTACK * SliceRig.FRAMES
