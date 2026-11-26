class_name SliceRig
extends Skeleton2D
## Shared cut-out skeleton for the art proof scene and flipbook baker.

enum Pose { IDLE, WALK, READY, ATTACK, RELOAD, HIT, DEATH }

const ROOT: String = "res://assets/art/units/unit_"
const FRAMES: int = 6
const KINDS: Array[String] = ["pikeman", "arquebusier"]

var data: Dictionary
var bones: Dictionary[String, Bone2D] = {}
var rests: Dictionary[String, Vector2] = {}
var parts: Array[Dictionary] = []
var kind: String


func assemble(unit_kind: String) -> bool:
	kind = unit_kind
	var text := FileAccess.get_file_as_string(ROOT + kind + "_parts.json")
	var raw: Variant = JSON.parse_string(text)
	if not raw is Dictionary:
		return false
	data = raw
	var rows: Array = data["pieces"]
	for entry: Dictionary in rows:
		var id := str(entry["id"])
		var parent_id := str(entry["parent"])
		var parent: Node2D = self if parent_id.is_empty() else bones.get(parent_id)
		if parent == null or bones.has(id):
			return false
		var position := point(entry["joint"])
		var base := (
			point(parts_for(parent_id)["joint"]) if not parent_id.is_empty() else Vector2.ZERO
		)
		var bone := Bone2D.new()
		bone.name = id
		bone.set_autocalculate_length_and_angle(false)
		bone.set_length(16.0)
		bone.position = position - base
		bone.rest = bone.transform
		parent.add_child(bone)
		bones[id] = bone
		rests[id] = bone.position
		parts.append(entry)
	return not parts.is_empty()


func parts_for(id: String) -> Dictionary:
	for piece in parts:
		if piece["id"] == id:
			return piece
	return {}


func pose(action: int, frame: int) -> void:
	var index := clampi(frame, 0, FRAMES - 1)
	var phase := float(index) / float(FRAMES - 1)
	var swing := sin(TAU * float(index) / FRAMES)
	for id: String in bones:
		bones[id].rotation = 0.0
		bones[id].position = rests[id]
		bones[id].scale = Vector2.ONE
	var pike := kind == "pikeman"
	match action:
		Pose.IDLE:
			bones["hip"].position.y += swing * 1.8
		Pose.WALK:
			bones["hip"].position.y -= absf(swing) * 5.0
			bones["thigh"].rotation = swing * 0.56
			bones["far_thigh"].rotation = -swing * 0.56
			bones["shin"].rotation = maxf(0.0, swing) * 0.38
			bones["far_shin"].rotation = maxf(0.0, -swing) * 0.38
			bones["arm"].rotation = -swing * 0.13
			bones["weapon"].rotation = swing * 0.09
		Pose.READY, Pose.ATTACK:
			var impulse := sin(phase * PI) if action == Pose.ATTACK else 0.0
			bones["hip"].position.x += impulse * (14.0 if pike else -9.0)
			bones["hip"].position.y += 6.0
			bones["torso"].rotation = 0.12 if pike else -0.05
			bones["thigh"].rotation = -0.27
			bones["far_thigh"].rotation = 0.32
			bones["fore"].rotation = -0.21
			bones["weapon"].rotation = 1.34 if pike else -impulse * 0.2
			bones["weapon"].scale.y = 0.66 if pike else 1.0
		Pose.RELOAD:
			bones["fore"].rotation = -0.50 - swing * 0.27
			bones["weapon"].rotation = -0.53 + swing * 0.29
			bones["head"].rotation = swing * 0.10
		Pose.HIT:
			bones["hip"].position.x -= sin(phase * PI) * 9.0
			bones["torso"].rotation = -sin(phase * PI) * 0.27
		Pose.DEATH:
			bones["hip"].position.y += 48.0 * phase
			bones["hip"].rotation = -1.53 * phase
			bones["weapon"].rotation = -0.58 * phase


static func point(value: Variant) -> Vector2:
	var pair: Array = value
	return Vector2(DataConvert.to_float(pair[0]), DataConvert.to_float(pair[1]))


static func source_rect(value: Variant) -> Rect2i:
	var nums: Array = value
	return Rect2i(
		DataConvert.to_int(nums[0]),
		DataConvert.to_int(nums[1]),
		DataConvert.to_int(nums[2]),
		DataConvert.to_int(nums[3])
	)
