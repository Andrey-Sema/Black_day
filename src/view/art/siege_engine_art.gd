class_name SiegeEngineArt
extends RefCounted
## Artillery and siege towers use ground-anchored bodies with separate moving parts.

const ROOT := "res://assets/art/fortress/engines/"
const CATAPULT := preload(ROOT + "catapult.png")
const BALLISTA := preload(ROOT + "ballista.png")
const BOMBARD := preload(ROOT + "bombard.png")
const TOWER := preload(ROOT + "siege_tower.png")


static func engine(canvas: Node2D, machine: SiegeMachine, point: Vector2, tick: int) -> void:
	var foot := point + Vector2(0, 11)
	var tint := Color("b2a18d") if machine.hp * 2 < machine.profile.hp else Color.WHITE
	match machine.profile.mode:
		&"lob":
			var width := 111.0 if machine.profile.id == &"trebuchet" else 86.0
			CitadelBuildings.paint(canvas, CATAPULT, foot, width, tint)
			_arm(canvas, foot - Vector2(0, 29), arm_angle(machine, tick), width * .46)
		&"ball":
			var at := foot + Vector2(recoil(machine, tick) * 9.0, 0.0)
			CitadelBuildings.paint(canvas, BOMBARD, at, 84, tint)
		&"bolt":
			CitadelBuildings.paint(canvas, BALLISTA, foot, 77, tint)


static func label_lift(machine: SiegeMachine) -> float:
	match machine.profile.mode:
		&"lob":
			return 75.0
		&"access":
			return 0.0 if machine.profile.id == &"ladder" else 108.0
		&"ball", &"bolt":
			return 38.0
	return 0.0


static func tower(
	canvas: Node2D, siege: SiegeBattle, machine: SiegeMachine, point: Vector2
) -> void:
	var size := 75.0 if machine.profile.id == &"great_tower" else 55.0
	var foot := point + Vector2(0, 10)
	var tint := Color("b2a18d") if machine.hp * 2 < machine.profile.hp else Color.WHITE
	if machine.state == SiegeMachine.State.ACCESS:
		var wall := siege.fortress
		var section := wall.segments[machine.target_section]
		var start := BattleSpace.project(wall.center(section), wall.height)
		var end := foot + Vector2(-8, -size * 1.47)
		canvas.draw_line(start, end, Color("65482e"), 20, true)
		for i in 5:
			var at := start.lerp(end, (i + 0.4) / 5.0)
			canvas.draw_line(at + Vector2(0, -8), at + Vector2(0, 8), Color("a17950"), 2, true)
	CitadelBuildings.paint(canvas, TOWER, foot, size, tint)


static func work_age(machine: SiegeMachine, tick: int) -> int:
	if machine.state != SiegeMachine.State.WORK or machine.shots == 0:
		return -1
	return tick - (machine.ready_at - machine.profile.period)


static func recoil(machine: SiegeMachine, tick: int) -> float:
	var age := work_age(machine, tick)
	return 0.0 if age < 0 else 1.0 - smoothstep(0.0, 7.0, float(age))


static func arm_angle(machine: SiegeMachine, tick: int) -> float:
	if machine.state != SiegeMachine.State.WORK:
		return -0.50
	var age := work_age(machine, tick)
	if age >= 0 and age < 11:
		return lerpf(-2.19, -0.50, smoothstep(0.0, 11.0, float(age)))
	var phase := 1.0 - clampf(float(machine.ready_at - tick) / machine.profile.period, 0.0, 1.0)
	var load := lerpf(-0.50, -0.22, smoothstep(0.22, 0.80, phase))
	return lerpf(load, -2.19, smoothstep(0.88, 1.0, phase))


static func _arm(canvas: Node2D, joint: Vector2, angle: float, reach: float) -> void:
	var direction := Vector2.from_angle(angle)
	var hand := joint + direction * reach
	var base := joint - direction * reach * 0.27
	canvas.draw_line(base, hand, Color("513726"), 8, true)
	canvas.draw_line(base + Vector2(0, -1), hand + Vector2(0, -1), Color("b68c5b"), 4, true)
	canvas.draw_circle(joint, 4.4, Color("38342c"), true, -1, true)
	canvas.draw_circle(joint - Vector2(1, 1), 1.8, Color("d7b77d"), true, -1, true)
	canvas.draw_arc(hand - Vector2(0, 2), 6.0, 0.0, PI, 12, Color("a08255"), 3, true)
