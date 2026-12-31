class_name AssaultPractice
extends RefCounted


static func replay(seed_value: int) -> Replay:
	var result := BattleSetup.sandbox_replay(seed_value, true)
	result.setup_id = "assault_practice"
	result.setup["player_assault"] = true
	# One arquebusier fewer since 0.15.0: with the sturdier castle that must be held and the
	# defenders' new target choice, the practice storm won only one battle in four.
	result.setup["left"] = BattleSetup.army_to_json(
		{&"pikeman": 2, &"archer": 2, &"arquebusier": 1, &"sapper": 1}
	)
	# The player's storming army; +1 rondashier, swordsman, pikeman and militia (800 gold) since
	# towers became twice as sturdy and the player gets 800 more gold in every mode.
	result.setup["right"] = BattleSetup.army_to_json(
		{
			&"rondashier": 5,
			&"swordsman": 4,
			&"pikeman": 3,
			&"militia": 1,
			&"arquebusier": 3,
			&"gendarme": 2
		}
	)
	return result


static func prepare(world: SimWorld) -> void:
	world.attacker_controlled = true
	SideStats.restyle(world)
	world.siege.assault_end = (
		SimWorld.TICK_RATE * maxi(190, world.db.rules.director.siege_seconds)
	)
	var wall := world.siege.fortress
	var gate := wall.gate_index
	var enemy_gate := wall.segments[gate]
	enemy_gate.max_hp = roundi(world.siege.catalog.number("enemy_gate_hp"))
	enemy_gate.hp = enemy_gate.max_hp
	var flank := maxi(0, gate - 1)
	for squad in world.squads:
		if squad.team != 1:
			continue
		squad.stance = SimSquad.Stance.HOLD_GROUND
		squad.anchor.x -= 700.0
		squad.prev_anchor = squad.anchor
		for member in squad.members:
			member.pos = world.clamp_to_field(squad.slot_position(member.slot_index))
			member.prev_pos = member.pos
			world.grid.move(member)
	world.siege.add_machine(&"ram", gate, wall.face(wall.segments[gate], 1, 280.0))
	# A second ram behind the first: since 0.15.0 the keep's cannon leads a rolling ram and
	# breaks one on its way (its job), and one ram alone no longer reached the gate.
	world.siege.add_machine(&"ram", gate, wall.face(wall.segments[gate], 1, 360.0))
	world.siege.add_machine(&"ladder", flank, wall.face(wall.segments[flank], 1, 160.0))
	world.siege.add_machine(&"bombard", gate, wall.face(wall.segments[gate], 1, 465.0))
	world.siege.message("Command the attackers. Breach the wall and reach the keep.")
