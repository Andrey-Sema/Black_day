class_name FortressArt
extends RefCounted

const PATH: String = "res://assets/art/fortress/"
const STONEWATCH: String = PATH + "stonewatch/"
const WALL: Array[Texture2D] = [
	preload(STONEWATCH + "bld_wall_segment_0.png"),
	preload(STONEWATCH + "bld_wall_segment_1.png"),
	preload(STONEWATCH + "bld_wall_segment_2.png"),
	preload(STONEWATCH + "bld_wall_segment_3.png"),
]
const GATE: Array[Texture2D] = [
	preload(STONEWATCH + "bld_gate_0.png"),
	preload(STONEWATCH + "bld_gate_1.png"),
	preload(STONEWATCH + "bld_gate_2.png"),
	preload(STONEWATCH + "bld_gate_3.png"),
	preload(STONEWATCH + "bld_gate_4.png"),
]
const TOWER: Array[Texture2D] = [
	preload(STONEWATCH + "bld_tower_0.png"),
	preload(STONEWATCH + "bld_tower_1.png"),
	preload(STONEWATCH + "bld_tower_2.png"),
	preload(STONEWATCH + "bld_tower_3.png"),
]
const RAM: Array[Texture2D] = [
	preload(PATH + "siege_ram_0.png"),
	preload(PATH + "siege_ram_1.png"),
	preload(PATH + "siege_ram_2.png"),
	preload(PATH + "siege_ram_3.png"),
]
const CANOPY := preload(PATH + "march/ram_roof.png")
const LADDER := preload(PATH + "prop_siege_ladder.png")
const WHEEL := preload(PATH + "siege_ram_wheel.png")
const CREW := preload(PATH + "siege_ram_crew.png")
const LOG_BEAM := preload(PATH + "siege_ram_log.png")
## Soldiers drawn behind a ram, leaning into its frame: the ram is pushed, not self-driven.
const PUSHER_ATLAS := preload("res://assets/art/units/army/unit_militia_atlas.png")
const PUSHERS: Array[Vector2] = [Vector2(51, 6), Vector2(64, -4)]
const PUSHER_SCALE: float = 0.47
const PUSHER_LEAN: float = -0.32


## The crew behind a ram: walking and leaning into it on the approach, braced while it swings.
static func ram_pushers(
	canvas: Node2D, machine: SiegeMachine, point: Vector2, tick: int, bearing := 1.0
) -> void:
	var walking := machine.state == SiegeMachine.State.APPROACH
	var pose: int = SliceRig.Pose.WALK if walking else SliceRig.Pose.READY
	var cell := ArmySpriteCatalog.CELL
	for i in PUSHERS.size():
		var frame := ((tick + machine.id * 5) / 3 + i * 3) % SliceRig.FRAMES if walking else 0
		var region := Rect2(Vector2(frame, pose) * cell, cell)
		var lean := PUSHER_LEAN if walking else PUSHER_LEAN * 0.5
		var at := point + PUSHERS[i] * Vector2(bearing, 1.0)
		canvas.draw_set_transform(
			at, lean * bearing, Vector2(-PUSHER_SCALE * bearing, PUSHER_SCALE)
		)
		canvas.draw_texture_rect_region(PUSHER_ATLAS, Rect2(-ArmySpriteCatalog.FOOT, cell), region)
	canvas.draw_set_transform(Vector2.ZERO)


static func ram(
	canvas: Node2D, machine: SiegeMachine, point: Vector2, tick: int, bearing := 1.0
) -> void:
	var mode := 0
	if not machine.active():
		mode = 3
	elif machine.heat_until > tick:
		mode = 2
	elif machine.hp * 2 < machine.profile.hp:
		mode = 1
	var shift := MarchFortress.ram_shift(machine, tick)
	if mode != 3:
		ram_pushers(canvas, machine, point, tick, bearing)
	if bearing < 0.0:
		canvas.draw_set_transform(Vector2(2.0 * point.x, 0.0), 0.0, Vector2(-1.0, 1.0))
	if mode != 3:
		canvas.draw_texture_rect(
			LOG_BEAM, Rect2(point + Vector2(-61 + shift, -5), Vector2(85, 14)), false
		)
	var chassis := RAM[3] if mode == 3 else CANOPY
	var patina := Color("ab8c74") if mode == 1 else Color.WHITE
	canvas.draw_texture_rect(
		chassis, Rect2(point - Vector2(55, 56), Vector2(108, 68)), false, patina
	)
	if mode != 3:
		var walking := machine.state == SiegeMachine.State.APPROACH
		var frame := (tick + machine.id) % SiegeEffects.FRAMES if walking else 0
		canvas.draw_texture_rect_region(
			CREW, Rect2(point - Vector2(37, 9), Vector2(70, 20)), Rect2(frame * 256, 0, 256, 64)
		)
		var spin := tick * -0.19 if machine.state == SiegeMachine.State.APPROACH else 0.0
		for offset: Vector2 in [Vector2(-11, 4), Vector2(36, -2)]:
			canvas.draw_set_transform(point + offset * Vector2(bearing, 1.0), spin * bearing)
			canvas.draw_texture_rect(WHEEL, Rect2(-10, -10, 20, 20), false)
	if mode != 3 or bearing < 0.0:
		canvas.draw_set_transform(Vector2.ZERO)
	if mode == 2:
		SiegeEffects.flame(canvas, point + Vector2(8.0 * bearing, -25.0), tick + machine.id)
