class_name SiegeSetup
extends RefCounted
## Fixed first siege scenario, restored from the same replay setup as the deployed armies.


static func install(world: SimWorld, scripted: bool = true) -> void:
	world.siege = SiegeBattle.new(world.db.siege, world.bounds)
	var siege := world.siege
	var wall := siege.fortress
	var near := wall.gate_index
	var upper := maxi(0, near - 1)
	var lower := mini(wall.segments.size() - 1, near + 1)
	if scripted:
		_install_scripted(world, upper, lower, near)
	var wing := near - 2
	siege.build_tower(wing, &"arrow")
	siege.build_tower(near, &"cannon")
	siege.build_tower(wall.segments.size() - 1 - wing, &"watch")
	siege.build_trap(upper if wing > 0 else 0, &"stakes")
	siege.build_trap(lower + 1 if wing > 0 else wall.segments.size() - 1, &"tar_pit")
	siege.build_trap(lower, &"moat")
	var bow_count := 0
	for squad in world.squads:
		if squad.team == 0 and squad.def.is_ranged() and bow_count < 3:
			siege.mount(world, squad, wall.segments[near - 2 + bow_count])
			squad.stance = SimSquad.Stance.HOLD_GROUND
			bow_count += 1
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
		kind, section, point.clamp(siege.fortress.bounds.position, siege.fortress.bounds.end)
	)
