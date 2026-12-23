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
