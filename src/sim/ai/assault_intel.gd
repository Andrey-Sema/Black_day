class_name AssaultIntel
extends RefCounted
## Observations from the previous day's assault. The next commander can favour a lane
## slightly, even if the defenders have repaired it, and field a limited counter force.

const MAX_BREACH_WEIGHT: int = 120
const MAX_OBSERVED_TROOPS: int = 30
const MAX_STATION_WEIGHT: int = 60
const STATION_WEIGHT: int = 15

var lanes := PackedInt32Array()
var troops := Vector2i.ZERO


static func observe(world: SimWorld, before: Dictionary) -> AssaultIntel:
	var intel := AssaultIntel.new()
	var walls: Array = before.get("walls", [])
	for section in world.siege.fortress.segments:
		var previous := (
			DataConvert.to_int(walls[section.index])
			if section.index < walls.size()
			else section.max_hp
		)
		var damage := maxi(0, previous - section.hp)
		intel.lanes.append(mini(MAX_BREACH_WEIGHT, damage * MAX_BREACH_WEIGHT / section.max_hp))
	for squad in world.squads:
		if squad.team != 0 or squad.routed or squad.def.has_tag(&"civilian"):
			continue
		var size := squad.members.size()
		var segment := world.siege.fortress.section_at(squad.anchor.y)
		intel.lanes[segment.index] = maxi(
			-MAX_STATION_WEIGHT, intel.lanes[segment.index] - STATION_WEIGHT
		)
		intel.troops.x += size if squad.def.is_ranged() else 0
		intel.troops.y += size if squad.def.has_tag(&"cavalry") else 0
	intel.troops = intel.troops.clampi(0, MAX_OBSERVED_TROOPS)
	return intel


static func read(raw: Variant, sections: int) -> AssaultIntel:
	var intel := AssaultIntel.new()
	if not raw is Dictionary:
		return intel
	var data: Dictionary = raw
	var values: Variant = data.get("lanes", [])
	if values is Array and (values as Array).size() == sections:
		for value: Variant in values:
			intel.lanes.append(
				clampi(DataConvert.to_int(value), -MAX_STATION_WEIGHT, MAX_BREACH_WEIGHT)
			)
	intel.troops = Vector2i(
		clampi(DataConvert.to_int(data.get("ranged")), 0, MAX_OBSERVED_TROOPS),
		clampi(DataConvert.to_int(data.get("cavalry")), 0, MAX_OBSERVED_TROOPS)
	)
	return intel


func write() -> Dictionary:
	return {"lanes": Array(lanes), "ranged": troops.x, "cavalry": troops.y}


func lane_weight(index: int) -> int:
	return lanes[index] if index < lanes.size() else 0


func threat(present: Vector2i) -> Vector2i:
	return (present * 3 + troops) / 4
