extends TestCase
## Actual campaign UI, worker, display consumption and replay on day one of a defense.
const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const PROFILE := "native_defense_test"
const A = SiegeCommand.Action
const PHASE = CampaignState.Phase
var scene: BattleSession


func _frames(n: int) -> void:
	for i in n:
		await tree.process_frame
		if is_instance_valid(scene) and DisplayServer.get_name() == "headless":
			scene.call("_on_frame_pre_draw")


func _open(native: bool, mission := "raven_keep", purchases := []) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = native
	scene.experimental_assault = true  # This flag alone must never select defense.
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	var hud := scene._hud
	hud.options.native_battles = false  # This fixture selects the path via launch flags.
	hud.menu.hide()
	scene._story.open = true
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = PROFILE
	# The pilots are proven at the default challenge; never inherit the shared options file.
	scene._story.options.challenge = 0
	scene._story.options.oaths = 0
	if mission == "salt_road":
		scene._story.profile.completed.append("raven_keep")
	elif mission == "white_mill":
		scene._story.profile.completed = PackedStringArray(["raven_keep", "salt_road"])
	elif mission not in ["raven_keep", "iron_pass"]:
		const Veteran = preload("res://tests/sim/test_session_defense_pale.gd")
		scene._story.profile.completed = PackedStringArray(Veteran.predecessors(mission))
	elif mission == "iron_pass":
		var route := preload("res://tests/sim/test_session_defense_iron.gd").ROUTE
		scene._story.profile.completed = PackedStringArray(route)
	scene._story.dirty = true
	await _frames(2)
	hud.story._select(mission)
	hud.story._deploy.pressed.emit()
	await _frames(3)
	assert_true(scene.runner.live == null)
	scene.ticker.paused = true
	for key: String in purchases:
		scene._campaign.receive("build", key)
		await _frames(2)
	if "smithy" in purchases:
		for i in 2:
			scene._campaign.receive("smithy_crew", "1")
			await _frames(2)
	await _advance()


func _advance() -> void:
	scene._hud.campaign_panel._advance.pressed.emit()
	await _frames(3)


func _airborne(w: SimWorld) -> Dictionary:
	var rows := {}
	var species := {&"wyvern": 0, &"harpy": 0}
	for u in w.units:
		if u.hp <= 0 or not u.def.flyer:
			continue
		assert_true(u.velocity.length_squared() > 0)
		species[u.def.id] += 1
		rows[u.id] = [u.def.id, u.squad_id, u.hp, u.pos, u.velocity]
	assert_eq(species, {&"wyvern": 4, &"harpy": 6})
	return rows


func _play_day(id: String, title: String, terminal: int, checkpoint: int) -> void:
	await _open(true, id)
	await _campaign_checkpoint(title, terminal, checkpoint)
	scene.queue_free()


func _ride_to_barn() -> void:
	var sim := scene.runner
	var w := scene.world
	var ids := PackedInt32Array([10])
	var barn := w.siege.incidents.barn_spot
	assert_eq(w.get_squad(10).def.id, &"captain")
	assert_false(scene._submit_order(MoveCommand.create(1, ids, barn)))
	scene.call("_submit", SiegeCommand.create(1, A.OPEN_GATE, 9))
	sim.start(1)
	sim.collect()
	await _frames(1)
	assert_false(scene._submit_order(MoveCommand.create(2, PackedInt32Array([5]), barn)))
	assert_false(scene._submit_order(MoveCommand.create(2, ids, barn + Vector2(1, 0))))
	scene.call("_submit", MoveCommand.create(2, ids, barn))
	sim.start(583)
	sim.collect()
	await _frames(1)
	assert_eq(w.tick, 584)
	assert_false(w.siege.incidents.barn_taken)
	assert_eq(w.supplies.found_gold, 0)
	assert_eq(scene.replay.commands.size(), 2)
	assert_eq(sim.live.owner.frame().commands, 2)


## Move the garrison south using real orders, never by editing the world.
func _expose_well() -> void:
	var sim := scene.runner
	for tick in range(1, 14):
		var id := tick - 1
		if not id:
			scene.call("_submit", SiegeCommand.create(tick, A.OPEN_GATE, 9))
		else:
			var point := Vector2(250 + 50 * id, 1470)
			scene.call("_submit", MoveCommand.create(tick, PackedInt32Array([id]), point))
		sim.start(1)
		sim.collect()
		await _frames(1)
	assert_eq(scene.replay.commands.size(), 13)
	assert_eq(sim.live.owner.frame().commands, 13)


func _campaign_checkpoint(mission: String, terminal: int, checkpoint := 1400) -> void:
	var sim := scene.runner
	var w := scene.world
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(sim.live == null)
		return
	if sim.live == null:
		fail("%s not admitted: %s" % [mission, SimRoute.refusal(w, true)])
		return
	var start := SimPathProbe.sample(w)
	if mission in ["Ferrymen Bank", "Black Sluice"]:
		await _ride_to_barn()
	if mission == "Tidevault recovery":
		await _expose_well()
	if mission == "Tarn Mill open":
		scene.call("_submit", SiegeCommand.create(1, A.OPEN_GATE, 9))
		sim.start(1)
		sim.collect()
		await _frames(1)
		assert_eq(sim.live.owner.frame().commands, 1)
	sim.start(checkpoint - w.tick)
	scene._save_battle()
	await _frames(3)
	var path := BattleSave.story_path(PROFILE)
	var save := BattleSave.read(path)
	if save == null:
		fail(mission + " checkpoint not found")
		return
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	var replayed := BattleSetup.from_replay(scene.db, save.replay)
	assert_true(save.fast_forward(replayed))
	assert_eq(w.cpp_ticks, checkpoint)
	if mission == "Raven town":
		assert_eq(w.supplies.armor, 2)
		assert_eq(w.supplies.armor, replayed.supplies.armor)
		assert_eq(w.siege.works.buildings.size(), 6)
		for i in w.siege.works.buildings.size():
			assert_eq(w.siege.works.buildings[i].hp, replayed.siege.works.buildings[i].hp)
		assert_eq(w.siege.incidents.sabotaged, replayed.siege.incidents.sabotaged)
	if mission in ["Dawn Citadel", "Hollow Bank"]:
		var bank := mission == "Hollow Bank"
		var boss := 7 if bank else 9
		var hp := 64 if bank else 114
		for at: int in [checkpoint, checkpoint + 1, 1000]:
			if w.tick < at:
				sim.start(at - w.tick)
				sim.collect()
				await _frames(1)
				for tick in range(replayed.tick, at):
					replayed.step()
			for world: SimWorld in [w, replayed]:
				assert_eq(world.front.boss_engine, boss)
				var ram := world.siege.get_machine(boss)
				assert_eq(ram.profile.id, &"ogre_ram")
				assert_eq(ram.target_section, 7)
				assert_eq(ram.hp, hp if at == checkpoint else 0)
				assert_eq(world.front.objective_met(world), at > checkpoint)
				assert_eq(world.get_winner(), SimWorld.NO_WINNER)
	if mission == "Tidevault recovery":
		assert_eq(w.front.well_taint, 1)
		assert_eq(replayed.front.well_taint, 1)
		assert_false(w.front.well_lost)
		for at: int in [1122, 1195, 1245]:
			sim.start(at - w.tick)
			sim.collect()
			await _frames(1)
			for tick in range(replayed.tick, at):
				replayed.step()
			assert_eq(w.front.well_taint, 1 if at == 1195 else 0)
			assert_eq(w.front.well_taint, replayed.front.well_taint)
			assert_false(w.front.well_lost)
	if mission == "Tarn Mill open":
		for world: SimWorld in [w, replayed]:
			var mounted := world.get_squad(22)
			assert_eq(mounted.wall_section, 11)
			assert_eq(mounted.wall_since, 1471)
			assert_eq(mounted.target_squad_id, -1)
			assert_eq(world.get_unit(123).pos, Vector2(1116, 720))
	if mission == "Reed Refuge":
		assert_eq(w.front.evacuated, 5)
		assert_eq(w.front.evacuated, replayed.front.evacuated)
		for at: int in [600, 686]:
			sim.start(at - w.tick)
			sim.collect()
			await _frames(1)
			for tick in range(replayed.tick, at):
				replayed.step()
			assert_eq(w.front.evacuated, 16)
			assert_eq(w.front.evacuated, replayed.front.evacuated)
		for world: SimWorld in [w, replayed]:
			assert_eq(
				world.commander.captain_kinds,
				[&"drill_captain", &"drill_captain", &"drill_captain", &"shield_captain"]
			)
			for id: int in [15, 17, 59, 61]:
				assert_eq(world.get_squad(id).escort_id, id - 1)
				assert_eq(world.get_squad(id).anchor, replayed.get_squad(id).anchor)
	# Ready deadline, independent second digger, its lane, max x after the crossing.
	var tunnels := {
		"Dawn Outwork": [1460, 72, 5, 1170.0],
		"Ashwatch Pass": [1459, 61, 11, 1157.0],
		"Snowbound Road": [1388, 74, 5, 1121.0],
		"Burnt Gatehouse": [1389, 60, 5, 1091.0],
		"Hearthward": [1392, 65, 11, 1100.0]
	}
	if mission in tunnels:
		var route: Array = tunnels[mission]
		var opens: int = route[0]
		for at: int in [opens - 120, opens - 1, opens, 1500]:
			if w.tick < at:
				sim.start(at - w.tick)
				sim.collect()
				await _frames(1)
				for tick in range(replayed.tick, at):
					replayed.step()
			for world: SimWorld in [w, replayed]:
				var digger := world.get_squad(26)
				assert_eq(digger.assault_lane, 11)
				assert_eq(digger.tunnel_ready, opens)
				assert_eq(digger.tunnel_open, at >= opens)
				assert_eq(digger.anchor, replayed.get_squad(26).anchor)
				var other := world.get_squad(route[1] as int)
				assert_eq(other.assault_lane, route[2])
				assert_eq(other.tunnel_ready, 0)
			if mission == "Snowbound Road":
				assert_eq(w.front.evacuated, 16)
			if mission == "Burnt Gatehouse":
				assert_eq(w.siege.fortress.gates[3].hp, 0)
			if at == opens - 120:
				assert_eq(w.siege.notices.count(["Tunnel detected at section %d", [12]]), 1)
				assert_empty(sim.live.take_display(w))
				assert_eq(w.siege.notices.count(["Tunnel detected at section %d", [12]]), 1)
		assert_true(w.get_squad(26).anchor.x < (route[3] as float))
	if mission == "Crown Gate":
		for world: SimWorld in [w, replayed]:
			assert_eq(world.front.visibility(), 0.71)
			assert_eq(world.commander.spent, 6015)
			assert_eq(world.siege.fortress.segment(56).hp, 0)
			assert_true(world.front.objective_met(world))
			for id: int in [15, 17, 36, 38]:
				assert_eq(world.get_squad(id).escort_id, id - 1)
				assert_eq(world.get_squad(id).anchor, replayed.get_squad(id).anchor)
			assert_eq(world.front.layout_speed(world.get_unit(76).pos), 0.45)
			assert_eq(world.get_unit(76).pos, replayed.get_unit(76).pos)
		sim.start(160)
		sim.collect()
		await _frames(1)
		for tick in 160:
			replayed.step()
		assert_eq(w.front.layout_speed(w.get_unit(76).pos), 1.0)
		assert_eq(w.get_unit(76).pos, replayed.get_unit(76).pos)
	if mission == "The Drowned Road":
		for world: SimWorld in [w, replayed]:
			assert_eq(world.front.raised, 0)
			assert_eq(world.front.visibility(), 0.71)
			assert_eq(world.front.camp_id, 1)
			assert_eq(world.siege.get_machine(1).hp, 225)
			assert_false(world.front.objective_met(world))
			assert_eq(world.commander.captain_kinds, [&"shield_captain", &"shield_captain"])
			for id: int in [14, 16]:
				assert_eq(world.get_squad(id).escort_id, id - 1)
				assert_eq(world.get_squad(id).anchor, replayed.get_squad(id).anchor)
		sim.start(1)
		sim.collect()
		await _frames(1)
		replayed.step()
		for world: SimWorld in [w, replayed]:
			assert_eq(world.front.raised, 1)
			assert_eq(world.get_squad(74).def.id, &"risen")
			assert_eq(world.get_squad(74).anchor, replayed.get_squad(74).anchor)
	if mission == "Fen Bell":
		for world: SimWorld in [w, replayed]:
			assert_eq(world.siege.fortress.segment(47).hp, 0)
			assert_true(world.front.objective_met(world))
			assert_eq(world.commander.spent, 11730)
			assert_eq(world.commander.ruses.reserve_at, 1046)
			assert_eq(world.front.layout_speed(world.get_unit(157).pos), 0.45)
			assert_eq(world.get_unit(157).pos, replayed.get_unit(157).pos)
		for at: int in [1046, 1090]:
			sim.start(at - w.tick)
			sim.collect()
			await _frames(1)
			for tick in range(replayed.tick, at):
				replayed.step()
			for world: SimWorld in [w, replayed]:
				assert_eq(world.commander.spent, 14025)
				assert_eq(world.commander.ruses.reserve_gold, 0)
				assert_eq(world.get_unit(157).pos, replayed.get_unit(157).pos)
				assert_eq(
					world.front.layout_speed(world.get_unit(157).pos), 0.45 if at == 1046 else 1.0
				)
	if mission == "Black Sluice":
		for world: SimWorld in [w, replayed]:
			assert_eq(world.siege.incidents.barn_gold, 1355)
			assert_false(world.siege.incidents.barn_taken)
			assert_eq(world.supplies.found_gold, 0)
			assert_eq(world.commander.captain_kinds, [&"shield_captain", &"war_captain"])
			assert_eq(world.get_squad(15).escort_id, 14)
			assert_eq(world.get_squad(17).escort_id, 16)
		sim.start(1)
		sim.collect()
		await _frames(1)
		replayed.step()
		for world: SimWorld in [w, replayed]:
			assert_eq(world.tick, 585)
			assert_true(world.siege.incidents.barn_taken)
			assert_eq(world.supplies.found_gold, 1355)
			assert_eq(world.get_squad(10).anchor, replayed.get_squad(10).anchor)
		# At t1880 the newly raised squad is already inside the ring.
		# With every defender to its right it must not march west.
		sim.start(1880 - w.tick)
		sim.collect()
		await _frames(1)
		var risen := w.get_squad(125)
		assert_eq(risen.def.id, &"risen")
		assert_eq(risen.members[0].id, 663)
		assert_eq(risen.target_squad_id, -1)
		assert_eq(risen.anchor, Vector2(200.83049, 598.0202))
		assert_true(risen.anchor.x > risen.prev_anchor.x)
	if mission == "Fen Lantern":
		for world: SimWorld in [w, replayed]:
			assert_eq(world.front.raised, 1)
			assert_eq(world.front.objective, "hold")
			assert_eq(world.commander.captain_kinds, [&"drill_captain", &"war_captain"])
			for id: int in [15, 17]:
				assert_eq(world.get_squad(id).escort_id, id - 1)
				assert_eq(world.get_squad(id).anchor, replayed.get_squad(id).anchor)
		sim.start(1)
		sim.collect()
		await _frames(1)
		replayed.step()
		for world: SimWorld in [w, replayed]:
			assert_eq(world.front.raised, 3)
			for id: int in [150, 151]:
				assert_eq(world.get_squad(id).def.id, &"risen")
				assert_eq(world.get_squad(id).anchor, replayed.get_squad(id).anchor)
	if mission == "Silt Well":
		for world: SimWorld in [w, replayed]:
			assert_eq(world.front.raised, 5)
			assert_eq(world.get_squad(94).def.id, &"risen")
			assert_eq(world.get_squad(94).order, SimSquad.Order.ATTACK_MOVE)
			assert_eq(world.get_squad(94).order_point, world.front.well_point(world))
			assert_eq(world.get_squad(15).escort_id, 14)
			assert_eq(world.get_squad(17).escort_id, 16)
		assert_eq(w.get_squad(15).anchor, replayed.get_squad(15).anchor)
	if mission == "Tarn Mill":
		for world: SimWorld in [w, replayed]:
			assert_true(world.water == null)
			assert_eq(world.commander.captain_kinds, [&"shield_captain", &"drill_captain"])
			assert_eq(world.get_squad(27).order, SimSquad.Order.ATTACK_MOVE)
			assert_eq(world.get_squad(27).order_point, world.front.well_point(world))
		assert_eq(w.front.well_taint, replayed.front.well_taint)
	if mission == "Tidevault":
		assert_eq(w.front.well_taint, replayed.front.well_taint)
		assert_eq(w.front.well_lost, replayed.front.well_lost)
		for world: SimWorld in [w, replayed]:
			assert_eq(world.get_squad(27).order, SimSquad.Order.ATTACK_MOVE)
			assert_eq(world.get_squad(27).order_point, world.front.well_point(world))
			assert_true(world.get_unit(155).pos.x > 1012.57)
		assert_eq(w.get_unit(155).pos, replayed.get_unit(155).pos)
	if mission == "Shale Beacon":
		var body := w.get_unit(155)
		assert_eq(body.pos, replayed.get_unit(155).pos)
		assert_eq(body.hp, replayed.get_unit(155).hp)
		assert_eq(w.front.speed(body.pos, w.bounds.size.y), 0.72)
		var wing := w.get_unit(134)
		assert_eq(wing.pos, replayed.get_unit(134).pos)
		assert_eq(w.front.speed(wing.pos, w.bounds.size.y), 0.75 * 0.72)
		assert_eq(w.siege.incidents.barn_gold, 1222)
		assert_false(w.siege.incidents.barn_taken)
		assert_eq(w.commander.captain_kinds, [&"drill_captain", &"drill_captain"])
	if mission == "Orchard Camp":
		for world: SimWorld in [w, replayed]:
			assert_eq(world.front.boss_squad, 13)
			assert_eq(world.get_squad(13).def.id, &"baron_general")
			assert_eq(world.get_squad(13).members[0].hp, 852)
			assert_false(world.front.objective_met(world))
			assert_false(world.get_squad(13).enraged)
	if mission == "Last Lock":
		assert_eq(w.front.boss_squad, 13)
		assert_eq(w.siege.incidents.barn_gold, 0)
		assert_false(w.siege.incidents.barn_taken)
		assert_eq(w.commander.captain_kinds, [&"shield_captain", &"shield_captain"])
		assert_eq(w.get_unit(73).pos, replayed.get_unit(73).pos)
		assert_eq(w.get_unit(73).hp, replayed.get_unit(73).hp)
		assert_eq(w.get_squad(13).def.id, &"imperial_marshal")
	if mission == "Storm Breakwater":
		assert_eq(w.front.boss_squad, 13)
		var chief := w.get_squad(w.front.boss_squad)
		assert_eq(chief.def.id, &"imperial_marshal")
		assert_eq(chief.enraged, replayed.get_squad(w.front.boss_squad).enraged)
		assert_eq(chief.members[0].hp, replayed.get_squad(w.front.boss_squad).members[0].hp)
		assert_eq(w.get_unit(73).pos, replayed.get_unit(73).pos)
		assert_eq(w.front.layout_speed(w.get_unit(73).pos), 0.45)
	if mission == "Tarn Crossroads":
		assert_eq(w.siege.get_machine(w.front.camp_id).hp, 225)
		assert_eq(w.siege.incidents.barn_gold, 0)
		assert_eq(w.commander.captain_kinds, [&"drill_captain", &"drill_captain"])
		assert_eq(w.get_unit(107).pos, replayed.get_unit(107).pos)
		assert_eq(w.front.layout_speed(w.get_unit(107).pos), 0.45)
	if mission == "Cargo Wall":
		var body := w.get_unit(151)
		assert_eq(body.pos, replayed.get_unit(151).pos)
		assert_eq(w.front.layout_speed(body.pos), 0.45)
		# Continue the actual saved replay across the inner edge while
		# the native worker advances independently from the same tick.
		sim.start(100)
		for i in 100:
			replayed.step()
		while not sim.is_ready():
			await tree.process_frame
		await _frames(3)
		assert_eq(w.cpp_ticks, 800)
		assert_eq(w.get_unit(151).pos, replayed.get_unit(151).pos)
		assert_true(w.get_unit(151).pos.x < 1200.0)
		assert_eq(w.get_unit(151).hp, 355)
		assert_eq(w.front.layout_speed(w.get_unit(151).pos), 1.0)
		assert_eq(w.commander.captain_kinds, [&"shield_captain", &"drill_captain"])
	if mission == "Ferrymen Bank":
		assert_true(w.siege.incidents.barn_taken)
		assert_eq(w.supplies.found_gold, 1004)
		assert_eq(w.front.evacuated, 12)
		assert_eq(replayed.front.evacuated, w.front.evacuated)
		assert_true(replayed.siege.incidents.barn_taken)
		assert_eq(replayed.supplies.found_gold, w.supplies.found_gold)
		assert_eq(w.commander.captain_kinds, [&"drill_captain", &"shield_captain"])
	if mission == "Tarn Bridge":
		assert_eq(w.siege.incidents.barn_gold, 0)
		assert_false(w.siege.incidents.barn_taken)
		assert_eq(w.commander.captain_kinds, [&"shield_captain", &"drill_captain"])
		for id: int in [15, 17]:
			assert_eq(w.get_squad(id).escort_id, id - 1)
			assert_eq(w.get_squad(id).escort_id, replayed.get_squad(id).escort_id)
	if mission == "Harbor Refuge":
		assert_true(w.front.evac_started)
		assert_eq(w.front.evacuated, 5)
		assert_eq(replayed.front.evacuated, w.front.evacuated)
		assert_eq(w.commander.captain_kinds, [&"shield_captain", &"shield_captain"])
		for id: int in [15, 17]:
			var captain := w.get_squad(id)
			assert_eq(captain.escort_id, id - 1)
			assert_eq(captain.escort_id, replayed.get_squad(id).escort_id)
	if mission == "Floodgate Watch":
		assert_false(w.commander.raid)
		assert_eq(w.front.weather, "night")
		assert_eq(replayed.get_squad(6).target_squad_id, -1)
		assert_eq(w.get_squad(6).target_squad_id, replayed.get_squad(6).target_squad_id)
		assert_false(w.siege.incidents.barn_taken)
		assert_eq(w.siege.incidents.barn_gold, 0)
	if mission == "Saltbreak Pier" or mission == "Floodgate Watch":
		assert_eq(w.commander.captain_waves, PackedInt32Array([0, 0]))
		for id: int in [15, 17]:
			var captain := w.get_squad(id)
			assert_eq(captain.def.id, &"drill_captain")
			assert_eq(captain.escort_id, id - 1)
			assert_eq(captain.escort_id, replayed.get_squad(id).escort_id)
		assert_eq(w.commander.spent, replayed.commander.spent)
		assert_eq(w.commander.west_spent, replayed.commander.west_spent)
	if mission == "Troll Causeway":
		assert_eq(w.commander.captain_waves, PackedInt32Array([0, 0]))
		assert_eq(w.get_squad(14).escort_id, 13)
		assert_eq(w.get_squad(16).escort_id, 15)
		assert_eq(w.siege.get_machine(w.front.camp_id).hp, 225)
		assert_eq(w.commander.ruses.reserve_at, 361)
		assert_eq(w.commander.ruses.reserve_gold, 893)
		assert_eq(w.commander.ruses.reserve_gold, replayed.commander.ruses.reserve_gold)
	if mission == "River of Ash":
		assert_eq(w.front.evacuated, 16)
		assert_eq(w.commander.captain_waves, PackedInt32Array([0, 0, 1, 1]))
		for id: int in [15, 17, 40, 42]:
			var captain := w.get_squad(id)
			assert_eq(captain.def.id, &"war_captain")
			assert_eq(captain.escort_id, id - 1)
			assert_eq(captain.ability_ready, replayed.get_squad(id).ability_ready)
			assert_eq(w.get_squad(id - 1).def.id, &"troll")
	if mission == "Silver Quay":
		assert_eq(w.front.evacuated, 16)
		# Western wyvern 43 fell before the third wave.
		assert_eq(_airborne(w), _airborne(replayed))
	if mission == "Tarn Orchards":
		assert_eq(w.commander.captain_waves, PackedInt32Array([0, 0, 1, 1]))
		assert_eq(w.get_squad(42).escort_id, 41)
		assert_eq(w.get_squad(44).escort_id, 43)
		assert_eq(w.get_squad(42).look, EnemyCaptains.faction_look(w))
		assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.RESERVE)
		assert_eq(w.commander.ruses.reserve_at, 1731)
		assert_eq(w.commander.ruses.reserve_gold, 1602)
		assert_eq(w.commander.ruses.machines, PackedInt32Array([26, 27, 28, 29, 30]))
	if mission == "Bracken Rise":
		assert_true(w.front.evac_started)
		assert_eq(w.front.evacuated, 5)
		assert_eq(w.get_squad(25).def.id, &"refugees")
		assert_eq(w.get_squad(26).def.id, &"refugees")
		assert_eq(w.commander.captain_kinds, [&"war_captain"])
		assert_eq(w.get_squad(15).escort_id, 14)
	if mission == "Marrow Gate":
		assert_eq(w.commander.captain_kinds, [&"war_captain"])
		assert_eq(w.get_squad(15).escort_id, 14)
		assert_eq(w.get_squad(15).ability_ready, 0)
		assert_eq(w.commander.ruses.reserve_at, 361)
		assert_eq(w.commander.spent, 1510)
	if mission == "Brass Gate":
		assert_eq(w.commander.captain_kinds, [&"war_captain", &"drill_captain"])
		assert_eq(w.get_squad(15).escort_id, 14)
		assert_eq(w.get_squad(17).escort_id, 16)
		assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.WHEEL)
		assert_eq(w.commander.ruses.target, 7)
	if mission == "Daybreak":
		assert_eq(w.commander.captain_kinds, [&"drill_captain", &"war_captain"])
		assert_eq(w.captain_squads.size(), 1)
		assert_eq(w.commander.ruses.reserve_at, 361)
		assert_eq(w.commander.spent, 1620)
	if mission == "Torch Vale":
		assert_eq(w.commander.captain_kinds, [&"shield_captain"])
		assert_eq(w.commander.spent, 6510)
	if mission == "Drum Keep":
		assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.SPLIT)
		assert_eq(w.commander.ruses.origin, 11)
		assert_false(w.commander.ruses.turned)
		assert_eq(w.commander.ruses.machines.size(), 6)
		assert_eq(w.commander.ruses.squads.size(), 8)
		assert_eq(w.commander.spent, 6855)
	if mission == "Bellfoundry":
		assert_eq(w.commander.captain_kinds, [&"shield_captain"])
		assert_eq(w.captain_squads.size(), 1)
		assert_eq(w.get_squad(15).escort_id, 14)
		assert_eq(w.commander.ruses.reserve_at, 361)
		assert_eq(w.commander.ruses.reserve_gold, 634)
		assert_eq(w.commander.spent, 1390)
	if mission == "Ash Citadel":
		assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.RESERVE)
		assert_eq(w.commander.ruses.reserve_gold, 652)
		assert_eq(w.commander.ruses.reserve_at, 1046)
		assert_eq(w.commander.spent, 3620)
	if mission == "Needle Fort":
		assert_eq(w.siege.ring_turrets.towers.size(), 7)
		assert_eq(w.siege.catapult_quota.fielded, 1)
		assert_eq(w.siege.get_machine(14).profile.id, &"ballista")
		assert_eq(w.siege.get_machine(22).profile.id, &"ballista")
	if mission == "Pale Bridge":
		assert_eq(w.siege.catapult_quota.fielded, 1)
		assert_eq(w.siege.get_machine(7).profile.id, &"catapult")
		assert_eq(w.siege.get_machine(13).profile.id, &"ballista")
		assert_eq(w.siege.get_machine(20).profile.id, &"ballista")
	if mission == "Iron Pass":
		assert_eq(w.get_squad(42).formation, FormationDef.Kind.LOOSE)
		assert_eq(w.front.camp_id, 1)
		assert_eq(w.siege.ring_turrets.towers.size(), 9)
		assert_false(w.player_captain_fell)
	if mission == "Salt Road":
		assert_eq(w.commander.captain_kinds, [&"drill_captain"])
		assert_eq(w.captain_squads.size(), 1)
		assert_eq(w.get_squad(14).escort_id, 13)
	assert_empty(w.validate())
	sim.start(w.siege.assault_end - w.tick)
	while not sim.is_ready():
		await tree.process_frame
	await _frames(4)
	var verdict := SimPathProbe.verdict(start, SimPathProbe.sample(w))
	assert_true(sim.live.stopped.is_empty(), sim.live.stopped)
	assert_eq(verdict.sim_path, "cpp")
	assert_eq(verdict.sim_cpp_ticks, terminal)
	if mission in ["Ferrymen Bank", "Black Sluice"]:
		assert_true(w.siege.incidents.barn_taken)
		assert_eq(w.supplies.found_gold, 1355 if mission == "Black Sluice" else 1113)
	if mission in ["Harbor Refuge", "Ferrymen Bank"]:
		assert_eq(w.front.evacuated, 16)
	if mission == "Iron Pass":
		assert_true(w.player_captain_fell)
	assert_eq(sim.live.display.stats()[&"delivered"], sim.live.display.cursor())
	assert_eq(sim.live.display.stats()[&"repeated_events"], 0)
	assert_eq(scene._campaign.state.phase, PHASE.NIGHT if mission == "Raven town" else PHASE.DEFEAT)
	assert_empty(w.validate())
