class_name Heraldry
extends RefCounted
## The two liveries of the war: main cloth, second cloth (sleeves, stripes) and metal trim.
## The player picks one, the other side wears the one that is left.

const NAMES: Array[String] = ["Purple velvet / gold leaf", "Chocolate / cherry"]
const CLOTH: Array[Color] = [Color("52267c"), Color("40241a")]
const SECOND: Array[Color] = [Color("2c1546"), Color("a3182f")]
const TRIM: Array[Color] = [Color("e0a030"), Color("8f6334")]
## Flags, engine crews and soldiers whose art has a single dyed cloth: the colour that tells
## the sides apart at a glance.
const BANNER: Array[Color] = [Color("5e2d90"), Color("a3182f")]
## The colour-blind pair, by team: blue and orange, the second cloth a deeper shade.
const SAFE_CLOTH: Array[Color] = [Color("0072b2"), Color("ef8a17")]
const SAFE_SECOND: Array[Color] = [Color("00507d"), Color("b4620a")]
const SAFE_TRIM: Array[Color] = [Color("e9e1c6"), Color("33383b")]


## The livery of the other side.
static func other(livery: int) -> int:
	return 1 - clampi(livery, 0, 1)


## Dyes the soldiers of [param kind] drawn with [param material]: [param pair] holds the
## liveries of teams 0 and 1, [param safe] puts the colour-blind pair in their place.
static func dress(material: ShaderMaterial, kind: StringName, pair: Vector2i, safe: bool) -> void:
	var main := CLOTH if kind in ArmySpriteCatalog.TWO_CLOTHS else BANNER
	for team in 2:
		var livery := pair[team]
		var side := "blue" if team == 0 else "red"
		material.set_shader_parameter("cloth_" + side, SAFE_CLOTH[team] if safe else main[livery])
		material.set_shader_parameter(
			"second_" + side, SAFE_SECOND[team] if safe else SECOND[livery]
		)
		material.set_shader_parameter("trim_" + side, SAFE_TRIM[team] if safe else TRIM[livery])
