class_name SiegeSetup
extends RefCounted
## Fixed first siege scenario, restored from the same replay setup as the deployed armies.


## The replay opts into the current enemy durability. Without it old reports keep their HP.
static func install(world: SimWorld, scripted: bool = true, tougher_engines: bool = false) -> void:
	world.siege = SiegeBattle.new(world.db.siege, world.bounds)
	var siege := world.siege
	if tougher_engines:
		siege.enemy_engine_hp_percent = roundi(siege.catalog.number("enemy_engine_hp_percent"))
	var wall := siege.fortress
	var near := wall.gate_index
	var stride := wall.lane_stride
	var upper := maxi(0, near - stride)
	var lower := mini(wall.segments.size() - 1, near + stride)
	if scripted:
		_install_scripted(world, upper, lower, near)
	# The original platform pattern covers the whole frontage, not a single gate.
	# Keep traps and scripted engines gate-relative, but do not leave the second
	# entrance undefended when the old central gate becomes two entrances.
	var center := wall.segments.size() / 2
	var wing := maxi(0, center - 2 * stride)
	siege.build_tower(wing, &"arrow")
	siege.build_tower(center, &"cannon")
	siege.build_tower(mini(wall.segments.size() - 1, center + 2 * stride), &"watch")
	siege.build_trap(upper if wing > 0 else 0, &"stakes")
	var tar := mini(wall.segments.size() - 1, lower + stride)
	siege.build_trap(tar if wing > 0 else wall.segments.size() - 1, &"tar_pit")
	siege.build_trap(lower, &"moat")
	var bow_count := 0
	for squad in world.squads:
		if squad.team == 0 and squad.def.is_ranged() and bow_count < 3:
			var preferred := mini(wall.segments.size() - 1, wing + bow_count * stride)
			if wall.ring == null:
				siege.mount(world, squad, wall.segments[preferred])
			else:
				var pair := WallPlaces.plan(world, squad, preferred)
				if pair.is_empty() or not siege.mount(world, squad, wall.segment(pair[0]), 0, pair):
					continue
			squad.stance = SimSquad.Stance.HOLD_GROUND
			bow_count += 1
	if world.assault_player == null:
		siege.message("Hold the keep. Watch the ladders, ram and mining dust.")


static func _install_scripted(world: SimWorld, upper: int, lower: int, near: int) -> void:
	var siege := world.siege
	var wall := siege.fortress
	_add(siege, &"ladder", upper, 100)
	_add(siege, &"siege_tower", lower, 410)
	_add(siege, &"ram", near, 480)
	_add(siege, &"catapult", 0, 800)
	_add(siege, &"trebuchet", wall.segments.size() - 1, 1050)
	_add(siege, &"ballista", upper, 880)
	_add(siege, &"bombard", near, 910)
	_add(siege, &"petardier", near, 580)
	_add(siege, &"miner", lower, 340)
	_add(siege, &"barrel_raider", wall.segments.size() - 1, 720)
	world.spawn_squad(&"halberdier", 1, wall.face(wall.segments[upper], 1, 82), Vector2.LEFT)
	world.spawn_squad(&"swordsman", 1, wall.face(wall.segments[lower], 1, 240), Vector2.LEFT)


static func _add(siege: SiegeBattle, kind: StringName, section: int, distance: float) -> void:
	var point := siege.fortress.face(siege.fortress.segments[section], 1, distance)
	siege.add_machine(
		kind, section, point.clamp(siege.fortress.bounds.position, siege.fortress.bounds.end), true
	)
