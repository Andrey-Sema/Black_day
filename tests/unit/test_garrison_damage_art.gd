extends TestCase
## The body selected at 99%, 50%, and 0% must be the exact accepted R4 art and keep its
## original live pivot. A zero-HP inset tower cannot jump onto a nearby terrace after reload.

const STAGE := StructureDamageArt.Stage
const BANDS: Array[StructureDamageArt.Stage] = [STAGE.LIGHT, STAGE.HEAVY, STAGE.RUIN]


class Probe:
	extends Node2D

	var siege: SiegeBattle
	var entries: Array[SiegeTower] = []
	var hits: int = 0
	var drew: bool = false

	func _draw() -> void:
		hits = 0
		for tower in entries:
			var foot := BattleSpace.project(tower.ground)
			var stage := StructureDamageArt.stage(tower.hp, tower.max_hp(siege.catalog))
			hits += int(TowerArt._paint_damage(self, foot, tower, siege, Color.WHITE, stage))
		drew = true


func before_each() -> void:
	StructureDamageArt.active = StructureDamageArt.Cache.new()


func after_each() -> void:
	StructureDamageArt.active = null


func test_owner_accepted_garrison_tower_frames_and_draw_path() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	var probe := Probe.new()
	probe.siege = siege
	for kind in DefenseTowerDress.PROFILES:
		var tower := SiegeTower.new(-1, db.siege.towers[kind], -1)
		tower.set_ground(Vector2(600, 450), siege.fortress)
		var foot := BattleSpace.project(tower.ground)
		var stand := TowerArt._damage_frame(foot, tower, INF)
		var full := tower.max_hp(db.siege)
		var baseline := DefenseTowerDress.body(
			TowerArt.atlas_body(foot, TowerArt.kind_for(kind), TowerArt.scale_for(tower), INF),
			TowerArt.scale_for(tower)
		)
		assert_eq(stand.size_px, Vector2(360, 536))
		assert_eq(stand.body, baseline)
		for i in BANDS.size():
			var damaged := SiegeTower.new(-1, db.siege.towers[kind], -10 - i)
			damaged.set_ground(tower.ground, siege.fortress)
			damaged.hp = [full - 1, full / 2, 0][i] as int
			var frame := TowerArt._damage_frame(foot, damaged, INF)
			assert_eq(frame.body, stand.body, "same standing pivot for every stage")
			var picture := StructureDamageArt.texture(
				"towers/" + String(kind), BANDS[i], frame.size_px
			)
			assert_true(picture != null, "%s stage %d" % [kind, BANDS[i]])
			if picture != null:
				assert_eq(picture.get_size(), Vector2(360, 536))
				assert_true(
					picture.resource_path.ends_with(
						String(kind) + StructureDamageArt.SUFFIXES[BANDS[i]]
					)
				)
			probe.entries.append(damaged)
		assert_eq(
			StructureDamageArt.texture("towers/" + String(kind), STAGE.INTACT, stand.size_px), null
		)
	tree.root.add_child(probe)
	probe.queue_redraw()
	await frames(2)
	assert_true(probe.drew, "headless CanvasItem draw callback executed")
	assert_eq(probe.hits, 9, "all nine accepted bodies selected by actual painter")
	probe.queue_free()
	await frames(1)


func test_watch_inset_ruin_stays_at_its_paid_site() -> void:
	_inset(&"watch")


func test_arrow_inset_ruin_stays_at_its_paid_site() -> void:
	_inset(&"arrow")


func test_crossbow_inset_ruin_stays_at_its_paid_site() -> void:
	_inset(&"crossbow")


func _inset(kind: StringName) -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	siege.fortress.reshape(db.siege, 1)
	RingTurrets.install(siege, 1)
	var section := 3
	var wall := siege.fortress.segment(section)
	if wall == null or wall.gate or not WallTowerWorks.build(siege, section, kind):
		fail("fixture needs a valid inset %s" % kind)
		return
	var entry := siege.tower_on(section)
	if entry == null:
		fail("paid inset missing")
		return
	var site := entry.site
	var foot := MarchFortress.tower_foot(siege, site)
	var width := TowerArt.module_width(siege, entry)
	assert_true(is_finite(width))
	var frame := TowerArt._damage_frame(foot, entry, width)
	entry.hp = 0
	WallTowerWorks.clear_for(siege, entry)
	assert_eq(wall.tower_profile, &"")
	assert_eq(MarchFortress.tower_foot(siege, site), foot)
	assert_eq(TowerArt.module_width(siege, entry), width)
	var saved := CampaignFort.snapshot(siege)
	var restored := CampaignFort.saved_battle(db, saved)
	CampaignFort.restore(restored, saved)
	entry = restored.towers.get(site)
	if entry == null:
		fail("durable tower ruin lost on load")
		return
	assert_true(entry.in_wall)
	assert_eq(entry.hp, 0)
	assert_eq(entry.profile.id, kind)
	assert_eq(MarchFortress.tower_foot(restored, site), foot)
	assert_eq(TowerArt.module_width(restored, entry), width)
	assert_eq(TowerArt._damage_frame(foot, entry, width).body, frame.body)
	assert_eq(MarchFortress.pick_tower_body(restored, foot), entry, "ruin remains selectable")
	assert_false(TowerArt.has_weapon(entry))


func test_owner_approved_armory_stages_keep_original_canvas_and_anchor() -> void:
	var intact := CitadelBuildings.plot_texture("armory", 1)
	assert_eq(intact.get_size(), Vector2(320, 240))
	assert_eq(
		CitadelBuildings.plot_texture("armory", 2), intact, "spare upgraded art is not active"
	)
	var foot := Vector2(480, 240)
	for stage in BANDS:
		var picture := CitadelBuildings.damage_picture(intact, stage)
		assert_true(picture != null, "approved armory stage %d" % stage)
		if picture != null:
			assert_eq(
				CitadelBuildings.sprite_bounds(picture, foot, 96.0, 0.5),
				CitadelBuildings.sprite_bounds(intact, foot, 96.0, 0.5)
			)
	assert_eq(CitadelBuildings.damage_picture(intact, STAGE.INTACT), null)


class KeepProbe:
	extends Node2D

	var siege: SiegeBattle
	var drew: bool = false

	func _draw() -> void:
		CitadelBuildings.keep(self, siege, Color.WHITE)
		drew = true


func test_three_keep_ranks_select_damage_from_actual_hp_and_repair() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 61, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var probe := KeepProbe.new()
	probe.siege = world.siege
	tree.root.add_child(probe)
	await frames(2)
	var keep := world.siege.keep
	var old_rank := CitadelBuildings.keep_rank
	for rank in 3:
		CitadelBuildings.keep_rank = rank
		keep.level = rank
		keep.max_hp = SiegeKeep.capacity(db.siege, rank)
		var intact := StonewatchStructures.KEEP_RANKS[rank]
		var size := intact.get_size()
		assert_eq(size, Vector2(690, 585 if rank == 0 else 695))
		var key := "keeps/" + intact.resource_path.get_file().get_basename()
		var foot := Vector2(540.0, 300.0)
		var pivot := Vector2(size.x * 0.5, size.y - 12.0)
		var rect := TowerArt.rect(foot, size, pivot, TowerArt.PIXEL_SCALE)
		keep.hp = keep.max_hp
		var full_key := FortressChunks.key(world)
		for i in BANDS.size():
			StructureDamageArt.active = StructureDamageArt.Cache.new()
			keep.hp = [keep.max_hp - 1, keep.max_hp / 2, 0][i] as int
			keep.destroyed = keep.hp == 0
			probe.drew = false
			probe.queue_redraw()
			await frames(2)
			assert_true(probe.drew)
			var path := StructureDamageArt.ROOT + key + StructureDamageArt.SUFFIXES[BANDS[i]]
			var picture: Texture2D = StructureDamageArt.active.textures.get(path)
			assert_true(picture != null, "actual keep draw selected " + path)
			if picture != null:
				assert_eq(picture.get_size(), size)
				assert_eq(
					TowerArt.rect(foot, picture.get_size(), pivot, TowerArt.PIXEL_SCALE), rect
				)
			assert_true(FortressChunks.key(world) != full_key)
		keep.hp = keep.max_hp
		keep.destroyed = false
		StructureDamageArt.active = StructureDamageArt.Cache.new()
		probe.queue_redraw()
		await frames(2)
		assert_true(StructureDamageArt.active.textures.is_empty(), "pristine after repair")
		assert_eq(FortressChunks.key(world), full_key)
	CitadelBuildings.keep_rank = old_rank
	probe.queue_free()
	await frames(1)


func test_all_active_tower_profiles_draw_each_accepted_stage_without_moving_foundation() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	var probe := Probe.new()
	probe.siege = siege
	var profiles: Array[StringName] = [
		&"watch",
		&"arrow",
		&"crossbow",
		&"bombard",
		&"tar",
		&"healing",
		&"trapper",
		&"arcane",
		&"flame",
		&"arquebus",
		&"ballista",
		&"cannon",
		&"mortar",
		&"catapult"
	]
	for i in profiles.size():
		var kind := profiles[i]
		var unit := SiegeTower.new(-1, db.siege.towers[kind], -1 - i * 4)
		unit.set_ground(Vector2(600, 450), siege.fortress)
		var foot := BattleSpace.project(unit.ground)
		var original := TowerArt._damage_frame(foot, unit, INF)
		var full := unit.max_hp(db.siege)
		for j in BANDS.size():
			var damaged := SiegeTower.new(-1, unit.profile, -2 - i * 4 - j)
			damaged.set_ground(unit.ground, siege.fortress)
			damaged.hp = [full - 1, full / 2, 0][j] as int
			var frame := TowerArt._damage_frame(foot, damaged, INF)
			assert_eq(frame.body, original.body)
			assert_eq(frame.size_px, original.size_px)
			assert_true(
				(
					StructureDamageArt.texture("towers/" + String(kind), BANDS[j], frame.size_px)
					!= null
				),
				"%s stage %d" % [kind, BANDS[j]]
			)
			if damaged.hp == 0:
				assert_false(TowerArt.has_weapon(damaged))
			probe.entries.append(damaged)
	tree.root.add_child(probe)
	await frames(2)
	assert_true(probe.drew)
	assert_eq(probe.hits, 42, "all 14 actual active tower body profiles, all three stages")
	probe.queue_free()
	await frames(1)


func test_actual_arquebus_gallery_rail_switches_and_disappears_at_zero() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 51, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	var tower := SiegeTower.new(-1, db.siege.towers[&"arquebus"], -1)
	tower.set_ground(Vector2(600, 450), world.siege.fortress)
	world.siege.works.towers.append(tower)
	var gallery := ArquebusGallery.new()
	tree.root.add_child(gallery)
	var full := tower.max_hp(db.siege)
	var key := tower.get_instance_id()
	for hp: int in [full, full - 1, full / 2, 0, full]:
		tower.hp = hp
		gallery.sync(world)
		if hp == 0:
			assert_false(gallery.posts.has(key), "no rail or crew drawn over a zero-HP gallery")
			continue
		assert_true(gallery.posts.has(key))
		var post: ArquebusGallery.Post = gallery.posts.get(key)
		if post == null:
			continue
		assert_eq(post.rail.texture.get_size(), ArquebusGallery.FRONT.get_size())
		if hp == full:
			assert_eq(post.rail.texture, ArquebusGallery.FRONT)
		else:
			var stage := StructureDamageArt.stage(hp, full)
			assert_true(
				post.rail.texture.resource_path.ends_with(
					"arquebus_parapet" + StructureDamageArt.SUFFIXES[stage]
				)
			)
	gallery.queue_free()
	await frames(1)


func test_approved_yard_r6_and_chapel_r3_real_building_variants() -> void:
	var cases: Array[Array] = [
		["smithy", 2],
		["warehouse", 2],
		["infirmary", 2],
		["school", 1],
		["school", 2],
		["chapel", 1]
	]
	var foot := Vector2(500, 250)
	for row in cases:
		var intact := CitadelBuildings.plot_texture(str(row[0]), DataConvert.to_int(row[1]))
		var key := intact.resource_path.get_file().get_basename()
		for stage in BANDS:
			var picture := CitadelBuildings.damage_picture(intact, stage)
			assert_true(picture != null, key + StructureDamageArt.SUFFIXES[stage])
			if picture != null:
				assert_eq(
					CitadelBuildings.sprite_bounds(picture, foot, 100, 0.5),
					CitadelBuildings.sprite_bounds(intact, foot, 100, 0.5)
				)
		assert_eq(CitadelBuildings.damage_picture(intact, STAGE.INTACT), null)
