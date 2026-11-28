class_name FlyerArt
extends RefCounted
## Textured flight poses. The shoulder stays attached while the wing tip sweeps.

const HARPY := preload("res://assets/art/units/unit_harpy_ref.png")
const WYVERN := preload("res://assets/art/units/unit_wyvern_ref.png")
const DRAGON := preload("res://assets/art/units/unit_dragon_ref.png")
const POSES: int = 12
const COLUMNS: int = 8
const ROWS: int = 8

var _profiles: Dictionary[StringName, Profile] = {}


class Profile:
	var texture: Texture2D
	var size: Vector2
	var shoulder: Vector2
	## UV hip centre, lower edge of the torso, and half-width of the leg region.
	var legs: Vector3
	var altitude: float
	var cycle: float
	var poses: Array[ArrayMesh] = []

	func _init(
		p_texture: Texture2D,
		width: float,
		joint: Vector2,
		p_legs: Vector3,
		lift: float,
		ticks: float
	) -> void:
		texture = p_texture
		size = texture.get_size() * (width / texture.get_width())
		shoulder = joint
		legs = p_legs
		altitude = lift
		cycle = ticks


func _init() -> void:
	_profiles[&"harpy"] = Profile.new(
		HARPY, 68.0, Vector2(0.44, 0.63), Vector3(0.37, 0.68, 0.18), 36.0, 12.0
	)
	_profiles[&"wyvern"] = Profile.new(
		WYVERN, 112.0, Vector2(0.64, 0.61), Vector3(0.56, 0.69, 0.24), 50.0, 19.0
	)
	_profiles[&"dragon"] = Profile.new(
		DRAGON, 171.0, Vector2(0.68, 0.55), Vector3(0.59, 0.56, 0.31), 76.0, 28.0
	)
	for profile: Profile in _profiles.values():
		for pose in POSES:
			profile.poses.append(_mesh(profile, TAU * pose / POSES))


func has_sprite(kind: StringName) -> bool:
	return _profiles.has(kind)


func paint(
	canvas: Node2D, kind: StringName, foot: Vector2, direction: float, tick: float, id: int
) -> void:
	var profile: Profile = _profiles.get(kind)
	if profile == null:
		return
	var phase := fposmod(tick / profile.cycle + id * 0.37, 1.0)
	var rise := profile.altitude * (1.0 + 0.09 * sin(TAU * phase - 0.65))
	var shadow := profile.size.x * 0.16
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.34))
	canvas.draw_circle(Vector2.ZERO, shadow, Color(0.10, 0.10, 0.08, 0.28))
	canvas.draw_set_transform(Vector2.ZERO)
	var flip := -1.0 if direction < 0.0 else 1.0
	var position := foot - Vector2(0.0, rise)
	var transform := Transform2D(0.0, Vector2(flip, 1.0), 0.0, position)
	canvas.draw_mesh(profile.poses[int(phase * POSES)], profile.texture, transform)


static func _mesh(profile: Profile, angle: float) -> ArrayMesh:
	var vertices := PackedVector2Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var beat := sin(angle)
	var tuck := 0.5 + 0.5 * sin(angle - 1.15)
	for y in ROWS + 1:
		for x in COLUMNS + 1:
			var point := Vector2(float(x) / COLUMNS, float(y) / ROWS)
			var local := (point - profile.shoulder) * profile.size
			var wing := 1.0 - smoothstep(0.05, profile.shoulder.y, point.y)
			wing *= 1.0 - smoothstep(profile.shoulder.x, 0.9, point.x)
			local.x += profile.size.x * 0.09 * wing * cos(angle - point.x)
			local.y *= 1.0 + 0.68 * wing * beat
			# Feet follow the flap with a short delay and draw toward the body on the lift.
			var legs := profile.legs
			var bend := smoothstep(legs.y, legs.y + 0.21, point.y)
			bend *= 1.0 - smoothstep(legs.z * 0.56, legs.z, absf(point.x - legs.x))
			local -= profile.size * Vector2(0.043, 0.062) * (bend * tuck)
			vertices.append(local)
			uv.append(point)
			if x < COLUMNS and y < ROWS:
				var i := y * (COLUMNS + 1) + x
				var below := i + COLUMNS + 1
				indices.append_array(PackedInt32Array([i, i + 1, below, i + 1, below + 1, below]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
