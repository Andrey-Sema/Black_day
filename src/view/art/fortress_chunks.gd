class_name FortressChunks
extends RefCounted
## The fortress's masonry (SiegeView.masonry_works) as an ordered list of steps: the court,
## the shadows, each section of the ring and of the curtain, the courtyard, the traps and
## works, the castle's towers and corners. Sections are independent in the simulation but
## overlap on screen, so the depth order of the steps is kept; each step is a contiguous run
## of that order and can lie on a canvas of its own (LandscapeLayer), redrawn only when its
## key changes: a hit that cracks one section redraws that section, not the whole castle.
##
## A key holds the state its step's painters read, except what LandscapeLayer redraws every
## step for (the world, palette, season, masonry rank, buildings, field works' revision).
## A painter that reads a new field must add it to its step's key; tools/check_landscape_cache.gd
## finds a missing one.


## One step: its name (the same step in the next list keeps its canvas), its key and its
## painter, called with a canvas and the tick.
class Step:
	var name: String
	var key: int
	var paint: Callable

	func _init(p_name: String, p_key: int, p_paint: Callable) -> void:
		name = p_name
		key = p_key
		paint = p_paint


## The steps of [param world]'s fortress, in depth order ([param doors_open]: WallDoors.open).
## Call it with the painters' shared state set (LandscapeLayer._set_state): the wall growth's look
## is read here.
static func steps(
	world: SimWorld,
	palette: Vector2i,
	frozen: bool,
	light: Color,
	plots: Array[CitadelBuildings.Plot],
	masonry: int,
	doors_open: bool,
	ruins: FieldDamageRuins = null
) -> Array[Step]:
	var out: Array[Step] = []
	var siege := world.siege
	if siege == null:
		return out
	var wall := siege.fortress
	var look := WallGrowth.look_of(world)
	var court := func(canvas: Node2D, _tick: int) -> void:
		CitadelCourt.paint(canvas, world, palette.x, light)
	out.append(Step.new("court", 0, court))
	var shadows := func(canvas: Node2D, _tick: int) -> void:
		StonewatchStructures.rampart_shadows(canvas, wall, light)
		for tower: SiegeTower in siege.towers.values():
			var foot := MarchFortress.tower_foot(siege, tower.site)
			TowerArt.cast(canvas, foot, tower, light, TowerArt.module_width(siege, tower))
	out.append(Step.new("shadows", _shadow_key(world), shadows))
	var events := siege.castle_events
	var riding := _convoy_key(world)
	if events != null:
		var inside := func(canvas: Node2D, _tick: int) -> void:
			SiegeView._relief_convoys(canvas, world, events, true, light)
		out.append(Step.new("convoys inside", riding, inside))
	var doors := WallDoors.points(wall)
	var postern := doors[0] if not doors.is_empty() else Vector2.INF
	var opened := doors_open or (events != null and events.postern_open(world))
	if wall.ring != null:
		_ring_steps(out, world, false, palette, light, masonry, look, doors, opened)
	if events != null:
		var outside := func(canvas: Node2D, _tick: int) -> void:
			SiegeView._relief_convoys(canvas, world, events, false, light)
		out.append(Step.new("convoys outside", riding, outside))
	# The houses stand among the court's walls and towers: one step, in one depth order.
	var works := func(canvas: Node2D, tick: int) -> void:
		for trap: SiegeTrap in siege.traps.values():
			SiegeView._trap(canvas, trap, tick, frozen, light)
		for trap in siege.works.traps:
			SiegeView._trap(canvas, trap, tick, frozen, light)
		FieldWorksArt.paint(canvas, siege, light, plots, tick, ruins)
		if wall.ring == null:
			MarchFortress.galleries(canvas, wall, light)
	var fallen := ruins.revision if ruins != null else 0
	var standing := hash([_courtyard_key(siege, plots), _works_key(world), fallen])
	out.append(Step.new("courtyard and works", standing, works))
	# The near section covers the south end of the gate in the battle projection.
	for section in wall.segments:
		var curtain := func(canvas: Node2D, tick: int) -> void:
			SiegeView._wall(canvas, siege, section, tick, palette, light, masonry, look)
		var row := hash(
			[_wall_row(siege, section, world.tick), _towers_on(siege, section, world.tick)]
		)
		out.append(Step.new("wall %d" % section.index, row, curtain))
	if wall.ring != null:
		_castle_steps(out, world, palette, light, masonry, look, doors, opened, postern)
	return out


## Every state the fortress's masonry shows, as one hash (any step's key changes with it).
static func key(world: SimWorld) -> int:
	var siege := world.siege
	if siege == null:
		return 0
	var tick := world.tick
	var catalog := siege.catalog
	var data: Array = [
		WallGrowth.look_of(world),
		world.attacker_controlled,
		siege.keep.destroyed,
		StructureDamageArt.band("keeps", siege.keep.hp, siege.keep.max_hp),
		siege.works.revision,
		_convoy_key(world),
	]
	var wall := siege.fortress
	var whole := CastleArt.of(wall)
	var staged := whole != null and whole.wall_stages_used()
	for section in wall.segments:
		data.append(_section_key(whole, wall, section, tick, staged))
	if wall.ring != null:
		for section in wall.ring.pieces:
			data.append(_section_key(whole, wall, section, tick, staged))
	for tower: SiegeTower in siege.towers.values():
		data.append(tower_row(tower, tick, catalog))
	data.append(_turrets_key(siege, tick))
	data.append(_works_key(world))
	var events := siege.castle_events
	if events != null:
		data.append(events.postern_open(world))
	for building in siege.works.buildings:
		data.append(
			[
				building.kind,
				building.point,
				building.hp > 0,
				StructureDamageArt.band("buildings", building.hp, building.max_hp)
			]
		)
	return hash(data)


## What a section's art shows: its damage stage (SiegeSegment.state()), not its hit points (the
## health bar is drawn over the fortress on every tick), its level, gate, capture, fire and
## tower. One integer, not an array: key() reads ~90 sections on every frame.
static func section_row(
	section: SiegeSegment, tick: int, staged := false, stage_only := false
) -> int:
	var hp := section.hp
	var most := section.max_hp
	return (
		int(hp == 0)
		| int(not stage_only and hp * 3 <= most) << 1
		| int(not stage_only and hp * 3 <= most * 2) << 2
		| int(section.dismantled) << 3
		| int(section.leaves_open) << 4
		| int(section.grate_raised) << 5
		| int(section.captured) << 6
		| int(section.heat_until > tick) << 7
		| (section.level & 0x3FFFFF) << 8
		| (StructureDamageArt.stage(hp, most) if staged else 0) << 30
		| section.tower_profile.hash() << 32
	)


static func _section_key(
	art: CastleArt, wall: SiegeFortress, section: SiegeSegment, tick: int, staged: bool
) -> int:
	var stage_only := StonewatchStructures.painted_outer_stage(art, section)
	return section_row(
		section, tick, staged or stage_only or _modular_stage(art, wall, section), stage_only
	)


## A section's row and, where the castle is drawn whole, its neighbours' ruins (CastleArt).
static func _wall_row(siege: SiegeBattle, section: SiegeSegment, tick: int) -> int:
	var wall := siege.fortress
	var art := CastleArt.of(wall)
	if art == null:
		return section_row(section, tick, _modular_stage(art, wall, section))
	var stage := art.wall_stages_used()
	return hash(
		[
			_section_key(art, wall, section, tick, stage),
			CastleArt.neighbours(wall, section),
			art.turret_row(siege, section)
		]
	)


static func _modular_stage(whole: CastleArt, wall: SiegeFortress, block: SiegeSegment) -> bool:
	if whole != null:
		return false
	var atlas := MarchFortress.damage_source(wall, block)
	return StructureDamageArt.has_stages(MarchFortress.damage_key(atlas))


## A tower's art changes when it falls, below half and below a fifth of its hit points
## (TowerArt, GatehouseTurretArt, SiegeView._gate_tower_has_flag).
static func tower_row(
	tower: SiegeTower, tick: int, catalog: SiegeCatalog, stage_only := false
) -> int:
	var most := tower.max_hp(catalog)
	var hp := tower.hp
	var marks := (
		int(hp > 0)
		| int(not stage_only and hp * 2 < most) << 1
		| int(not stage_only and hp * 2 > most) << 2
		| int(not stage_only and hp * 5 > most) << 3
		| int(tower.heat_until > tick) << 4
		| int(tower.ring_masked) << 5
		| tower.branch << 6
	)
	var band := StructureDamageArt.stage(hp, most) if stage_only else _tower_band(tower, most)
	return hash(
		[
			marks,
			tower.section,
			tower.site,
			tower.profile.id,
			tower.level,
			tower.aim,
			tower.ground,
			band
		]
	)


static func _tower_band(tower: SiegeTower, maximum: int) -> int:
	var hp := tower.hp
	if tower.ring_turret:
		return maxi(
			StructureDamageArt.band("towers", hp, maximum),
			maxi(
				StructureDamageArt.band("keeps", hp, maximum),
				StructureDamageArt.band("walls", hp, maximum)
			)
		)
	var asset := "towers/" + String(tower.profile.id)
	return StructureDamageArt.stage(hp, maximum) if StructureDamageArt.has_stages(asset) else 0


static func _ring_steps(
	out: Array[Step],
	world: SimWorld,
	near: bool,
	palette: Vector2i,
	light: Color,
	masonry: int,
	look: int,
	doors: PackedVector2Array,
	opened: bool
) -> void:
	var siege := world.siege
	var ring := siege.fortress.ring
	for section in ring.pieces:
		if (ring.run_of(section) == SiegeRing.BOTTOM) != near:
			continue
		var piece := func(canvas: Node2D, tick: int) -> void:
			SiegeView._ring_piece(
				canvas, siege, section, tick, palette, light, masonry, look, doors, opened
			)
		var door := siege.fortress.center(section) in doors
		var data: Array = [_wall_row(siege, section, world.tick), door and opened]
		if ring.run_of(section) == SiegeRing.REAR:
			data.append(_towers_on(siege, section, world.tick))
		data.append(_gatehouse_row(siege, section, world.tick))
		out.append(Step.new("ring %d" % section.index, hash(data), piece))


## The castle's far flanking towers, its near runs, then the corners and near towers
## (SiegeView.masonry_works explains the order).
static func _castle_steps(
	out: Array[Step],
	world: SimWorld,
	palette: Vector2i,
	light: Color,
	masonry: int,
	look: int,
	doors: PackedVector2Array,
	opened: bool,
	postern: Vector2
) -> void:
	var siege := world.siege
	var wall := siege.fortress
	var standing := _standing_key(world)
	var flanks := func(canvas: Node2D, tick: int) -> void:
		var part := CastleDress.Part.FLANKS
		CastleDress.paint(canvas, siege, false, tick, palette.x, light, postern, part)
	out.append(Step.new("far flanks", standing, flanks))
	var whole := CastleArt.of(wall)
	if whole != null:
		out.pop_back()  # the flanking towers are in the castle's own picture
	_ring_steps(out, world, true, palette, light, masonry, look, doors, opened)
	if whole != null:
		var stumps := func(canvas: Node2D, _tick: int) -> void: whole.fallen(canvas, siege, light)
		out.append(Step.new("corners", standing, stumps))
		return
	var corners := func(canvas: Node2D, tick: int) -> void:
		# Corner closures cover both adjoining runs; no later wall sprite may cover them.
		MarchFortress.ring_corners(canvas, wall, false, Color(light, 1.0), masonry, look)
		var part := CastleDress.Part.CORNERS
		CastleDress.paint(canvas, siege, false, tick, palette.x, light, postern, part)
		SiegeView._corner_joints(canvas, siege, light, masonry, look)
		MarchFortress.ring_corners(canvas, wall, true, Color(light, 1.0), masonry, look)
		CastleDress.paint(canvas, siege, true, tick, palette.x, light, postern)
		if not world.attacker_controlled:
			CastleDress.mark_ruins(canvas, siege.ring_turrets)
	var joints: Array = [standing]
	for section in SiegeView.joint_sections(siege):
		joints.append(section_row(section, world.tick, _modular_stage(null, wall, section)))
	out.append(Step.new("corners", hash(joints), corners))


## Wall shadows follow breaches, gates and a gate tower's fall, and the towers' casts their
## standing, kind and level (TowerArt.cast): not their wear or fire, which a shadow does not show.
static func _shadow_key(world: SimWorld) -> int:
	var siege := world.siege
	var data: Array = []
	for block in siege.fortress.segments:
		var low := block.gate and StonewatchStructures.low_gate_shadow(siege.fortress, block)
		data.append([block.hp == 0, block.gate, block.passable(), low, block.tower_profile])
	if siege.fortress.ring != null:
		for section in siege.fortress.ring.pieces:
			data.append([section.hp == 0, section.gate and section.passable()])
	for tower: SiegeTower in siege.towers.values():
		var cast: Array = [tower.section, tower.site, tower.profile.id, tower.hp > 0]
		data.append(cast + [tower.level, tower.on_field()])
	return hash(data)


## Whether the castle's towers and corners stand (CastleDress, CornerWatch, the built towers'
## feet that hide a flanking tower), the ruins' marks and the corner turrets.
static func _standing_key(world: SimWorld) -> int:
	var siege := world.siege
	var data: Array = [world.attacker_controlled, _turrets_key(siege, world.tick)]
	# Only the actual fallback castle atlas reads section damage. Standalone purchased
	# tower textures must not invalidate unrelated decorative flanks and corners.
	var act := siege.ring_turrets.act_id if siege.ring_turrets != null else CastleDress.act
	var staged := (
		CastleArt.of(siege.fortress) == null
		and StructureDamageArt.has_stages("towers/castle_%d" % RingTurretLayout.act_key(act))
	)
	for section in siege.fortress.segments:
		data.append(
			[
				section.hp > 0 and not section.dismantled,
				StructureDamageArt.stage(section.hp, section.max_hp) if staged else 0
			]
		)
	for section in siege.fortress.ring.pieces:
		data.append(
			[
				section.hp > 0 and not section.dismantled,
				StructureDamageArt.stage(section.hp, section.max_hp) if staged else 0
			]
		)
	for tower: SiegeTower in siege.towers.values():
		data.append(tower.site)
	return hash(data)


static func _staged_pair(siege: SiegeBattle, tower: SiegeTower, whole: CastleArt) -> bool:
	var ring := siege.ring_turrets
	if ring == null or whole == null:
		return false
	var phase := RingTurrets.FIRST_SITE - tower.site
	if phase < 0 or phase >= ring.plan.size() or ring.towers[phase] != tower:
		return false
	var row := ring.plan[phase]
	if row.pennon:
		return false
	var gate := CastleArt.tower_key(siege.fortress, row)
	var pair := whole._gates.get(gate) as CastleGatePairArt.Pair
	return pair != null and pair.layered


static func _turrets_key(siege: SiegeBattle, tick: int) -> int:
	if siege.ring_turrets == null:
		return 0
	var data: Array = []
	var whole := CastleArt.of(siege.fortress)
	for tower in siege.ring_turrets.towers:
		data.append(tower_row(tower, tick, siege.catalog, _staged_pair(siege, tower, whole)))
	for tower: SiegeTower in siege.ring_turrets.gatehouses.values():
		data.append(tower_row(tower, tick, siege.catalog, _staged_pair(siege, tower, whole)))
	return hash(data)


static func _gatehouse_row(siege: SiegeBattle, section: SiegeSegment, tick: int) -> int:
	if not section.gate or siege.ring_turrets == null:
		return -1
	var turret: SiegeTower = siege.ring_turrets.gatehouses.get(section.index)
	if turret == null:
		return -1
	var staged := _staged_pair(siege, turret, CastleArt.of(siege.fortress))
	return tower_row(turret, tick, siege.catalog, staged)


static func _towers_on(siege: SiegeBattle, section: SiegeSegment, tick: int) -> Array:
	var data: Array = [_gatehouse_row(siege, section, tick)]
	for tower in siege.towers_on(section.index):
		data.append(tower_row(tower, tick, siege.catalog))
	return data


static func _courtyard_key(siege: SiegeBattle, plots: Array[CitadelBuildings.Plot]) -> int:
	var data: Array = [
		siege.keep.destroyed, StructureDamageArt.band("keeps", siege.keep.hp, siege.keep.max_hp)
	]
	for plot in plots:
		var building := plot.building
		data.append(
			[building.hp > 0, StructureDamageArt.band("buildings", building.hp, building.max_hp)]
		)
	return hash(data)


static func _works_key(world: SimWorld) -> int:
	var siege := world.siege
	var tick := world.tick
	var data: Array = []
	for trap: SiegeTrap in siege.traps.values():
		data.append([trap.section, trap.profile.id, trap.spent, trap.heat_until > tick])
	for trap in siege.works.traps:
		data.append([trap.position, trap.spent, trap.heat_until > tick])
	var court := CourtArt.of(siege.fortress) if siege.works.unified_walls else null
	for wall in siege.works.walls:
		# The old art still uses thirds; the optional authored replacement uses half HP.
		var staged := (
			court != null
			or StructureDamageArt.has_stages(
				MarchFortress.damage_key(FieldWorksArt.damage_source(siege.works, wall))
			)
		)
		data.append(
			[
				wall.id,
				wall.level,
				wall.hp * 3 > wall.max_hp * 2,
				wall.hp * 3 > wall.max_hp,
				StructureDamageArt.stage(wall.hp, wall.max_hp) if staged else 0
			]
		)
	for tower in siege.works.towers:
		data.append(tower_row(tower, tick, siege.catalog))
	return hash(data)


## The tick while a relief convoy rides (it moves every tick), else -1.
static func _convoy_key(world: SimWorld) -> int:
	var events := world.siege.castle_events
	if events == null:
		return -1
	for ordinal in CastleSiegeEvents.CAVALRY_COUNT:
		if events.convoy_point(world, ordinal).is_finite():
			return world.tick
	return -1
