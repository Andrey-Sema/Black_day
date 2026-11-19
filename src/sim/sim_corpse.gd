class_name SimCorpse
extends RefCounted
## A fallen soldier. Used later by morale (fear of piles of dead) and necromancers.

var pos: Vector2
var def: UnitDef
var team: int
var tick: int


func _init(p_pos: Vector2, p_def: UnitDef, p_team: int, p_tick: int) -> void:
	pos = p_pos
	def = p_def
	team = p_team
	tick = p_tick
