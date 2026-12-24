class_name SoldierStream
extends RefCounted
## Transfers published siege rows to the sprite kernel and changed batches to Godot.


## SoldierArt.glide: the same feet, frames and buffers as its loop.
static func glide(
	path: SoldierArtNative,
	art: SoldierArt,
	alpha: float,
	now: float,
	delta: float,
	follow: float,
	settle: float
) -> bool:
	var tick := art._grouped_tick
	path._glides += 1
	if path.streaming:
		path._sprites.call(&"stream_frame", path.gpu_motion)
	else:
		path._sprites.call(&"begin_frame")
	for batch in art._moving:
		batch.count = batch.body_count
		var output: PackedFloat32Array = path._sprites.call(
			&"glide_batch",
			batch.buffer,
			batch.count,
			batch.center,
			batch.ids,
			batch.frames,
			batch.facings,
			batch.starts,
			batch.ends,
			batch.heights,
			batch.slots,
			batch.teams,
			batch.sizes,
			alpha,
			now,
			delta,
			follow,
			settle,
			tick,
			art.drawn
		)
		var placed: int = path._sprites.call(&"stream_count" if path.streaming else &"placed_count")
		var changed := placed >= 0
		if not changed:
			placed = -1 - placed
		var mesh := batch.node.multimesh
		if (
			output.size() != batch.buffer.size()
			or placed < batch.count
			or placed > mesh.instance_count
		):
			return false
		batch.count = placed
		batch.buffer = output
		if SoldierViews.climb_records(batch, tick):
			changed = true
		if path.gpu_motion:
			var material := batch.node.material as ShaderMaterial
			material.set_shader_parameter("motion_alpha", alpha)
		if changed or batch.refresh:
			RenderingServer.multimesh_set_buffer(mesh.get_rid(), batch.buffer)
			path.uploads += 1
		batch.refresh = false
		if mesh.visible_instance_count != placed:
			mesh.visible_instance_count = placed
	path._sprites.call(&"end_frame")
	return true


## The siege owner publishes actors in squad and live slot order. Supply
## atlas metadata once per squad. Other worlds use the object gather above.
static func prepare_rows(
	path: SoldierArtNative, art: SoldierArt, world: SimWorld, actors: PackedFloat64Array
) -> bool:
	if not path.streaming or actors.is_empty() or actors.size() != 23 * world.units.size():
		return false
	var groups := PackedFloat64Array()
	groups.resize(world.squads.size() * 8)
	var deck := PackedFloat32Array()
	var at := 0
	var first := 0
	for squad in world.squads:
		var def := squad.def
		var batches := art._batch_map(squad.team)
		if not batches.has(def) or squad.members.is_empty():
			return false
		var batch: SoldierArt.Batch = batches[def]
		if batch != null and SoldierAttackArt.individual_look(def):
			var model := art._attack_art.actor_model(squad.members[0], squad)
			batch = art._batches.get(model)
			if batch == null:
				return false
		var kind := 0
		if ArmySpriteCatalog.model(def) in ArmySpriteCatalog.CAVALRY:
			kind |= SoldierArtNative.CAVALRY
		if def.is_ranged():
			kind |= SoldierArtNative.RANGED
		if def.tier == 5:
			kind |= SoldierArtNative.ELITE
		groups[at] = squad.id
		groups[at + 1] = squad.members.size()
		groups[at + 2] = squad.facing.x
		groups[at + 3] = batch.index if batch != null else -1
		groups[at + 4] = art._def_size[def]
		groups[at + 5] = def.speed
		groups[at + 6] = def.attack_interval_ticks
		groups[at + 7] = kind
		if not squad.wall_modules.is_empty() and world.siege != null:
			if deck.is_empty():
				deck.resize(world.units.size())
			for k in squad.members.size():
				var unit := squad.members[k]
				if unit.z > 0:
					deck[first + k] = (
						BattleSpace.rampart_deck_offset(unit, squad, world.siege.fortress).y
					)
		at += 8
		first += squad.members.size()
	var rows: Array = path._sprites.call(&"gather_rows", actors, groups, deck)
	if rows.size() != 17:
		return false
	path._back.ids = rows[0] as PackedInt32Array
	path._back.starts = rows[1] as PackedVector2Array
	path._back.ends = rows[2] as PackedVector2Array
	path._back.heights = rows[3] as PackedFloat64Array
	path._back.velocities = rows[4] as PackedVector2Array
	path._back.speeds = rows[5] as PackedFloat64Array
	path._back.alongs = rows[6] as PackedFloat64Array
	path._back.squad_x = rows[7] as PackedFloat64Array
	path._back.batches = rows[8] as PackedInt32Array
	path._back.slots = rows[9] as PackedInt32Array
	path._back.teams = rows[10] as PackedInt32Array
	path._back.sizes = rows[11] as PackedFloat32Array
	path._back.states = rows[12] as PackedInt32Array
	path._back.run_ticks = rows[13] as PackedInt32Array
	path._back.cooldowns = rows[14] as PackedInt32Array
	path._back.intervals = rows[15] as PackedInt32Array
	path._back.kinds = rows[16] as PackedByteArray
	path._back.world = world
	path._back.tick = world.tick
	path.row_frames += 1
	return true
