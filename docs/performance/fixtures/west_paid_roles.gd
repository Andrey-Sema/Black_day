extends SceneTree
## A real paid Raven Keep defense with every western support role and a cannon.


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	state.open_balance("carry", 8500)
	state.powder = state.powder_cap()
	var wall := SiegeFortress.new(db.siege, db.siege.march_field(true))
	var west := wall.ring.rear_sections()
	var posts: Array[int] = [6, 9, 12, 15]
	var roles: Array[StringName] = [&"watch", &"cannon", &"trapper", &"arcane"]
	for i in roles.size():
		var result := CampaignFort.change(
			state, db, SiegeCommand.Action.BUILD_TOWER, west[posts[i]].index, roles[i]
		)
		if not result.is_empty():
			printerr("Can't buy western ", roles[i], ": ", result)
			quit(1)
			return
	# An incoming column chooses a genuinely weak gate. Keep it standing so the
	# bought cannon is restored on the wall, and leave this weakness in the replay.
	var perimeter: Array = state.fort["perimeter"]
	perimeter[west[9].index - wall.segments.size()] = 360
	if not state.audit().is_empty() or not CampaignBattle.begin(state, false):
		printerr("A paid fort must start with a valid ledger")
		quit(2)
		return
	var replay := CampaignBattle.scenario(state, db)
	var a := BattleSetup.from_replay(db, replay)
	var b := BattleSetup.from_replay(db, Replay.from_dict(replay.to_dict()))
	var cannon := a.siege.tower_on(west[9].index)
	var paid_count := 0
	for i in roles.size():
		var rebuilt := a.siege.tower_on(west[posts[i]].index)
		if rebuilt != null and rebuilt.profile.id == roles[i]:
			paid_count += 1
	if cannon == null or not a.siege.west_support_v2 or paid_count != roles.size():
		printerr(
			"Saved role mix or replay flag lost: restored count=",
			paid_count,
			" flag=",
			a.siege.west_support_v2,
			" tower_count=",
			a.siege.towers.size(),
			" saved_sites=",
			state.fort.get("towers")
		)
		quit(3)
		return
	var shots := 0
	var other_cannon_shots := 0
	var gun_at := cannon.point(a.siege.fortress)
	var bad := PackedStringArray()
	var until := mini(a.siege.assault_end, SimWorld.TICK_RATE * 150)
	var restored_points := paid_count
	while (
		a.tick < until
		and a.get_winner() == SimWorld.NO_WINNER
		and b.get_winner() == SimWorld.NO_WINNER
	):
		a.step()
		b.step()
		if a.checksum() != b.checksum():
			bad.append("World fingerprints differ at tick %d" % a.tick)
			break
		for shot in a.siege.shots:
			if shot.start_tick == a.tick and shot.team == 0 and shot.look == &"cannon":
				if not shot.origin.is_equal_approx(gun_at):
					other_cannon_shots += 1
					continue
				if shot.point.x > shot.origin.x:
					bad.append(
						(
							"Western cannon fired inward at tick %d (%s -> %s)"
							% [a.tick, shot.origin, shot.point]
						)
					)
				shots += 1
	if shots == 0:
		bad.append("There was no actual western cannon shot")
	bad.append_array(a.validate())
	print(
		(
			JSON
			. stringify(
				{
					"story": state.story_id,
					"tick": a.tick,
					"west_shots": shots,
					"paid_roles_restored": restored_points,
					"other_cannon_shots": other_cannon_shots,
					"result": a.get_winner(),
					"powder_initial": state.powder,
					"powder_end": a.supplies.powder,
					"state_checksum": a.checksum(),
					"replay_checksum": b.checksum(),
					"issues": bad,
				}
			)
		)
	)
	quit(0 if bad.is_empty() else 4)
