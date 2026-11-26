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
const PORTCULLIS := preload(PATH + "bld_gate_portcullis.png")
const FLAG := preload(PATH + "bld_tower_flag.png")
const LADDER := preload(PATH + "prop_siege_ladder.png")
const WHEEL := preload(PATH + "siege_ram_wheel.png")
const CREW := preload(PATH + "siege_ram_crew.png")
const LOG_BEAM := preload(PATH + "siege_ram_log.png")
const END_CAP := preload(STONEWATCH + "bld_wall_endcap_right.png")


static func wall(
	canvas: Node2D, siege: SiegeBattle, section: SiegeSegment, center: Vector2
) -> void:
	var height := siege.fortress.height * BattleSpace.HEIGHT
	var width := siege.fortress.half_width * 2.0
	var rect := Rect2(center - Vector2(width * 0.5, 31.0), Vector2(width, height + 68.0))
	var texture := WALL[section.state()]
	if section.gate:
		texture = GATE[4] if section.leaves_open and section.hp > 0 else GATE[section.state()]
	var tint := Color("dca79b") if section.captured else Color.WHITE
	canvas.draw_texture_rect(texture, rect, false, tint)
	if section.gate and not section.grate_raised and section.hp > 0:
		var opening := Rect2(
			rect.position + rect.size * Vector2(0.23, 0.47), rect.size * Vector2(0.54, 0.51)
		)
		canvas.draw_texture_rect(PORTCULLIS, opening, false)
	if section.index == siege.fortress.segments.size() - 1 and section.hp > 0:
		canvas.draw_texture_rect(
			END_CAP, Rect2(rect.end.x - 4.0, rect.position.y, 15.0, rect.size.y), false
		)


static func tower(
	canvas: Node2D,
	siege: SiegeBattle,
	entry: SiegeTower,
	center: Vector2,
	tick: int,
	palette: Vector2i
) -> void:
	var state := 0
	if entry.hp <= 0:
		state = 2
	elif entry.hp * 2 < entry.max_hp(siege.catalog):
		state = 1
	elif entry.level >= 2:
		state = 3
	var ground := center + Vector2(0.0, siege.fortress.height * BattleSpace.HEIGHT + 24.0)
	var rect := Rect2(ground - Vector2(34, 175), Vector2(68, 175))
	canvas.draw_texture_rect(TOWER[state], rect, false)
	if state != 2:
		var captured := siege.fortress.segments[entry.section].captured
		var color := Heraldry.CLOTH[palette.y if captured else palette.x]
		var flag_end := rect.position + Vector2(35, 2 + sin(tick * 0.18) * 2.0)
		canvas.draw_texture_rect(
			FLAG, Rect2(flag_end, Vector2(23, 12)), false, color.lightened(0.4)
		)


static func ram(canvas: Node2D, machine: SiegeMachine, point: Vector2, tick: int) -> void:
	var mode := 0
	if not machine.active():
		mode = 3
	elif machine.heat_until > tick:
		mode = 2
	elif machine.hp * 2 < machine.profile.hp:
		mode = 1
	var shift := sin(tick * 0.31) * 7.0 if machine.state == SiegeMachine.State.WORK else 0.0
	if mode != 3:
		canvas.draw_texture_rect(
			LOG_BEAM, Rect2(point + Vector2(-61 + shift, -5), Vector2(85, 14)), false
		)
	canvas.draw_texture_rect(RAM[mode], Rect2(point - Vector2(70, 62), Vector2(130, 79)), false)
	if mode != 3:
		var walking := machine.state == SiegeMachine.State.APPROACH
		var frame := (tick + machine.id) % SiegeEffects.FRAMES if walking else 0
		canvas.draw_texture_rect_region(
			CREW, Rect2(point - Vector2(37, 9), Vector2(70, 20)), Rect2(frame * 256, 0, 256, 64)
		)
		var spin := tick * -0.19 if machine.state == SiegeMachine.State.APPROACH else 0.0
		for offset: Vector2 in [Vector2(-33, 0), Vector2(31, 0), Vector2(-25, 4), Vector2(38, 4)]:
			canvas.draw_set_transform(point + offset, spin)
			canvas.draw_texture_rect(WHEEL, Rect2(-10, -10, 20, 20), false)
		canvas.draw_set_transform(Vector2.ZERO)
	if mode == 2:
		SiegeEffects.flame(canvas, point + Vector2(8.0, -25.0), tick + machine.id)
