class_name PendingOrders
extends RefCounted
## Orders given that the simulation has not taken yet: those given during the tactical pause,
## which start when the battle resumes. Drawn as an arrow from each squad to where it goes
## (or to the squad it attacks), so the player sees the plan, as in Total War. An order
## leaves the list once the world reaches its tick.

const MOVE_COLOR := Color(0.45, 0.85, 1.0, 0.85)
const ATTACK_COLOR := Color(1.0, 0.45, 0.35, 0.9)

var _commands: Array[SimCommand] = []


func add(command: SimCommand) -> void:
	if command is MoveCommand or command is AttackCommand or command is FormLineCommand:
		_commands.append(command)


func clear() -> void:
	_commands.clear()


func size() -> int:
	return _commands.size()


func draw(canvas: Node2D, world: SimWorld) -> void:
	_commands = _commands.filter(func(order: SimCommand) -> bool: return order.tick > world.tick)
	for command in _commands:
		var squads := (command as SquadCommand).squad_ids
		var goal := Vector2.INF
		var color := MOVE_COLOR
		if command is MoveCommand:
			goal = (command as MoveCommand).point
		elif command is FormLineCommand:
			var line := command as FormLineCommand
			goal = (line.start + line.end) * 0.5
			canvas.draw_line(
				BattleSpace.project(line.start), BattleSpace.project(line.end), color, 3
			)
		elif command is AttackCommand:
			var target := world.get_squad((command as AttackCommand).target_id)
			goal = target.anchor if target != null else Vector2.INF
			color = ATTACK_COLOR
		if not goal.is_finite():
			continue
		var tip := BattleSpace.project(goal)
		for id in squads:
			var squad := world.get_squad(id)
			if squad != null and squad.is_alive():
				canvas.draw_dashed_line(BattleSpace.project(squad.anchor), tip, color, 2.0, 10.0)
		canvas.draw_circle(tip, 9.0, color, false, 3.0)
