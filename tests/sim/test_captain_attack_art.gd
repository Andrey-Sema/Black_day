extends "res://tests/sim/defense_scene_case.gd"
## Real C++ battle display and the signed story Continue use the same officer look.

const LOOK := &"player_garrison"
const ATTACK2 := 7
const ART_PROFILE := "captain_attack_art"
const Proof = preload("res://src/core/siege_proof.gd")


func after_each() -> void:
	BattleSave.remove(BattleSave.story_path(ART_PROFILE))
	if is_instance_valid(scene):
		scene.queue_free()
		await _frames(3)


func test_two_native_directions_and_signed_continue_use_officer_art() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _field("raven_keep")
	if not _check_look():
		return
	scene.runner.start(31)
	scene.runner.collect()
	await _frames(2)
	var checksum := Proof.claim(scene.world)
	scene._save_battle()
	var path := BattleSave.story_path(ART_PROFILE)
	assert_true(BattleSave.read(path) != null)
	assert_true(scene._load_battle(path, true))
	await _frames(2)
	assert_true(_check_look())
	assert_eq(Proof.claim(scene.world), checksum)
	scene.queue_free()
	await _frames(3)
	await _field("ridge_pass")
	if not _check_look():
		return
	assert_true(scene.world.attacker_controlled)
	# A day opener may introduce a newly seen definition. The main draw warms that
	# batch first; then the assault consumes the real native rows in the worker.
	for ticks: int in [1, 2, 8]:
		scene.runner.start(ticks)
		scene.runner.collect()
		await _frames(2)
		assert_true(_check_look())
	var art := scene._soldiers
	var missing := 0
	var empty := 0
	for squad in scene.world.squads:
		empty += int(squad.members.is_empty())
		missing += int(not art._def_batch.has(squad.def))
	assert_true(
		art._native.row_frames > 0,
		"direct officer row stream: %d empty squads, %d cold batches" % [empty, missing]
	)


func test_exact_attack_cycle_is_event_owned_and_fallback_remains_safe() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _field("raven_keep")
	if not _check_look():
		return
	var world := scene.world
	var art := scene._soldiers
	var actor := _actor()
	var cursor := art._attack_art
	var seen := ""
	for i in SoldierAttackArt.OFFICER_PATTERN.length() * 2:
		var hit := SimEvent.new()
		hit.type = SimEvent.Type.HIT
		hit.source_id = actor.id
		art.events([hit], world.tick, world)
		var cue := SimEvent.weapon_at(actor, actor.pos, i % 2 == 0)
		art.strikes.clear()
		art._alt_strikes.clear()
		art.events([cue], world.tick, world)
		art._regroup(world, SoldierArt.VISIBLE_BOUNDS)
		art._attack_art.style(
			art._batch_list, art._alt_strikes, world.db.rules.morale.wound_percent
		)
		var batch: SoldierArt.Batch = art._batches[LOOK]
		var tile := roundi(batch.frames[batch.ids.find(actor.id)].r * 255.0) / SliceRig.FRAMES
		seen += "2" if tile == ATTACK2 else "1"
		# The display's world tick is intentionally held for this exact sequence test.
		# Canonical attack frames other than the chosen row remain untouched.
		assert_true(tile in [ATTACK2, SliceRig.Pose.ATTACK])
	assert_eq(seen, SoldierAttackArt.OFFICER_PATTERN.repeat(2))
	var recovered := SoldierAttackArt.bind(world, scene.replay)
	recovered.recover(world, [SimEvent.weapon_at(actor, actor.pos, false)])
	assert_true(recovered.next(world, actor.id))
	assert_false(recovered.next(world, actor.id))
	assert_eq(cursor.pattern_for(3), SoldierAttackArt.bind(world, scene.replay).pattern_for(3))
	assert_eq(ArmySpriteCatalog.officer_model(&"unpainted", false), &"captain")
	var wounded := ArmySpriteCatalog.officer_portrait(&"garrison", false, true) as AtlasTexture
	assert_eq(wounded.region.position.y, ArmySpriteCatalog.CELL.y * SliceRig.Pose.DEATH)


func test_android_officer_icons_copy_both_cells_without_pinning_the_source_sheet() -> void:
	var old_mode := UiIcons._copy_officer_pair
	var old_icons := UiIcons._cache
	var old_portraits := ArmySpriteCatalog._portraits
	UiIcons._cache = {}
	ArmySpriteCatalog._portraits = {}
	UiIcons._copy_officer_pair = false
	var originals: Array[Image] = []
	# A full painted model, the bishop selected by role, and the non-painted fallback.
	var actors: Array[StringName] = [&"garrison", &"bishop", &"unpainted"]
	for actor in actors:
		for wounded: bool in [false, true]:
			originals.append(UiIcons.officer(actor, actor == &"bishop", wounded).get_image())
	assert_eq(ArmySpriteCatalog._portraits.size(), 6, "the original path caches the sheets")
	UiIcons._cache = {}
	ArmySpriteCatalog._portraits = {}
	UiIcons._copy_officer_pair = true
	var at := 0
	for actor in actors:
		# Asking for the resting face first also prepares the standing face.
		var resting := UiIcons.officer(actor, actor == &"bishop", true)
		var standing := UiIcons.officer(actor, actor == &"bishop", false)
		for icon: Texture2D in [standing, resting]:
			assert_true(icon is ImageTexture, "keep the cropped pixels, not an atlas reference")
			var image := icon.get_image()
			assert_eq(image.get_size(), originals[at].get_size())
			assert_eq(image.get_format(), originals[at].get_format())
			assert_true(image.get_data() == originals[at].get_data(), "portrait pixels")
			at += 1
		assert_true(resting == UiIcons.officer(actor, actor == &"bishop", true))
	assert_true(ArmySpriteCatalog._portraits.is_empty(), "retain no full portrait sheet")
	assert_eq(UiIcons._cache.size(), originals.size(), "both thumbnails cached")
	UiIcons._copy_officer_pair = old_mode
	UiIcons._cache = old_icons
	ArmySpriteCatalog._portraits = old_portraits


func test_ground_pack_covers_68_models_but_does_not_override_gallop() -> void:
	var expected := 0
	for kind: StringName in ArmySpriteCatalog.KINDS.keys() + ArmySpriteCatalog.LOOKS.keys():
		if kind == &"frost_mage":
			assert_eq(ArmySpriteCatalog.attack2_row(kind), -1)
			continue
		var row := 8 if kind in ArmySpriteCatalog.CAVALRY else 7
		assert_eq(ArmySpriteCatalog.attack2_row(kind), row, String(kind))
		assert_eq(ArmySpriteCatalog.render_row_count(kind), row + 1, String(kind))
		expected += 1
	assert_eq(expected, 68)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var field := SimWorld.new(db, 91, Rect2(0.0, 0.0, 600.0, 600.0))
	var tracker := SoldierAttackArt.new()
	for kind: StringName in [&"harpy", &"wyvern", &"dragon"]:
		var squad := field.spawn_squad(kind, 0, Vector2(125.0, 125.0), Vector2.RIGHT)
		assert_false(tracker.next(field, squad.members[0].id), String(kind))
	assert_true(tracker._next.is_empty())


func test_captain_pack_covers_all_profiles_and_the_bishop() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_eq(db.player_captains.entries.size(), 15)
	for profile: PlayerCaptainCatalog.Entry in db.player_captains.entries:
		var kind := StringName("player_" + profile.id)
		assert_eq(ArmySpriteCatalog.officer_model(profile.id, false), kind)
		_check_captain_atlas(kind)
	assert_eq(ArmySpriteCatalog.officer_model(&"garrison", true), &"player_bishop")
	_check_captain_atlas(&"player_bishop")


func _check_captain_atlas(kind: StringName) -> void:
	if ArmySpriteCatalog.attack2_row(kind) != ATTACK2:
		fail("missing officer body or mask: " + kind)
		return
	var atlas := FullCells.atlas(kind)
	assert_eq(atlas.get_size(), Vector2i(2304, 1152))
	var cell := Vector2i(ArmySpriteCatalog.CELL)
	var body_clip := Rect2i(Vector2i(0, ATTACK2 * cell.y), cell)
	var distinct := 0
	for i in SliceRig.FRAMES:
		body_clip.position.x = i * cell.x
		var layer := atlas.get_region(body_clip)
		var coverage := layer.get_used_rect()
		assert_true(coverage.has_area(), "%s second swing frame %d" % [kind, i])
		var mask_clip := Rect2i(body_clip.position + Vector2i(1152, 0), cell)
		# Captain masks cover only dyed textiles, not the entire painted figure.
		var cloth := atlas.get_region(mask_clip).get_used_rect()
		assert_true(cloth.has_area() and coverage.encloses(cloth), String(kind))
		var first_strike := Rect2i(Vector2i(i, SliceRig.Pose.ATTACK) * cell, cell)
		distinct += int(layer.get_data() != atlas.get_region(first_strike).get_data())
	# Finishing back in the same neutral pose is fine; the active sequence must differ.
	assert_true(distinct >= 5, String(kind))


func test_native_troop_attack_updates_a_real_frame_and_signed_continue_keeps_cycle() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _field("raven_keep")
	if not _check_look():
		return
	var actor := _first_live_troop_variant()
	if actor == null:
		fail("no real ordinary C++ attack selected its second animation")
		return
	var art := scene._soldiers
	var world := scene.world
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	var model := art._attack_art.actor_model(actor, world.get_squad(actor.squad_id))
	var batch: SoldierArt.Batch = art._batches[model]
	var index := batch.ids.find(actor.id)
	if index < 0:
		fail("attacking unit is missing from its actual draw batch")
		return
	var row := roundi(batch.frames[index].r * 255.0) / SliceRig.FRAMES
	assert_eq(row, batch.attack2_row)
	_expect_all_renderers(art, world, model, actor.id, row)
	assert_true(art._attack_art._next.has(actor.id))
	var before: int = art._attack_art._next[actor.id]
	var checksum := Proof.claim(world)
	scene._save_battle()
	var path := BattleSave.story_path(ART_PROFILE)
	assert_true(scene._load_battle(path, true))
	await _frames(2)
	assert_eq(art._attack_art._next.get(actor.id, -1), before)
	assert_eq(Proof.claim(scene.world), checksum)
	assert_true(art.strikes.is_empty(), "Continue does not show replayed old attacks")


func _expect_all_renderers(
	art: SoldierArt, world: SimWorld, model: StringName, id: int, expected: int
) -> void:
	assert_true(art._native.streaming, "the latest native renderer is active")
	var native_batch: SoldierArt.Batch = art._batches[model]
	for shader_motion: bool in [false, true]:
		art._native.gpu_motion = shader_motion
		art.glide(0.5, 0.008)
		_expect_packed_row(native_batch, id, expected)
		var at := (native_batch.body_count + native_batch.ids.find(id)) * SoldierArt.STRIDE
		if shader_motion:
			assert_true(native_batch.buffer[at + 9] > 0.0 and native_batch.buffer[at + 9] < 1.0)
		else:
			assert_true(native_batch.buffer[at + 9] in [0.0, 1.0])
	art._native.gpu_motion = false
	var fallback := SoldierArt.new()
	fallback._native = null
	fallback._attack_art = art._attack_art
	fallback.strikes.assign(art.strikes)
	fallback._alt_strikes.assign(art._alt_strikes)
	tree.root.add_child(fallback)
	fallback.render(world, 0.5, SoldierArt.VISIBLE_BOUNDS)
	var drawn_batch: SoldierArt.Batch = fallback._batches[model]
	_expect_packed_row(drawn_batch, id, expected)
	fallback.free()


func _expect_packed_row(batch: SoldierArt.Batch, id: int, expected: int) -> void:
	var index := batch.ids.find(id)
	assert_true(index >= 0)
	if index >= 0:
		var at := (batch.body_count + index) * SoldierArt.STRIDE + 8
		var row := roundi(batch.buffer[at] * 255.0) / SliceRig.FRAMES
		assert_eq(row, expected)


func _first_live_troop_variant() -> SimUnit:
	var art := scene._soldiers
	var world := scene.world
	while world.tick < 1800 and world.get_winner() == SimWorld.NO_WINNER:
		scene.runner.start(24)
		var events := scene._collect_battle_messages()
		art.events(events, world.tick, world)
		for cue: SimEvent in events:
			if (
				SoldierAttackArt.is_attack(cue)
				and art._alt_strikes.has(cue.source_id)
				and not art._attack_art.officers.has(cue.source_id)
			):
				var actor := world.get_unit(cue.source_id)
				if actor != null and actor.z == 0.0:
					return actor
	return null


func _field(mission: String) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = true
	scene.experimental_assault = true
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	scene._hud.menu.hide()
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = ART_PROFILE
	scene._story.options.challenge = 0
	scene._story.options.oaths = 0
	if mission == "ridge_pass":
		scene._story.profile.completed.append(scene.db.story.start)
	scene._story.request("deploy", mission)
	await _frames(3)
	scene.ticker.paused = true
	# Paid-offer legality is covered by test_player_captains. Reuse an already
	# acquired garrison sergeant here to exercise both real render paths.
	var state := scene._campaign.state
	var officer := PlayerCaptain.new()
	officer.id = 1
	officer.kind = &"garrison"
	officer.origin_rank = 1
	officer.squad_id = 1
	state.captains.owned[1] = officer
	state.captains.next_id = 2
	await _advance()


func _actor() -> SimUnit:
	var id: int = scene.world.supplies.officer_matches.get(1, -1)
	var officer := scene.world.get_squad(id)
	return officer.members[0] if officer != null and not officer.members.is_empty() else null


func _check_look() -> bool:
	if scene.runner.live == null:
		fail("native battle refused this officer field")
		return false
	var actor := _actor()
	if actor == null:
		fail("native field has no officer")
		return false
	var art := scene._soldiers
	art.render(scene.world, 0.0, SoldierArt.VISIBLE_BOUNDS)
	assert_true(art.is_native(), "native rendering remains available")
	assert_eq(art._attack_art.officers.get(actor.id), LOOK)
	var batch: SoldierArt.Batch = art._batches.get(LOOK)
	if batch == null or actor.id not in batch.ids:
		fail("could not find officer in the authored native atlas batch")
		return false
	assert_eq(batch.attack2_row, ATTACK2)
	var tile := ArmySpriteCatalog.trim(LOOK).size
	assert_eq(batch.node.texture.get_size(), Vector2(tile * Vector2i(SliceRig.FRAMES * 2, 8)))
	assert_false(actor.player_selectable)
	return true
