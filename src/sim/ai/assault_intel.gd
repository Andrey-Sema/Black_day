class_name AssaultIntel
extends RefCounted
## Observations from the previous day's assault. The next commander can favour a lane
## slightly, even if the defenders have repaired it, and field a limited counter force. It
## also shuns the lane where its men fell yesterday (0.19.0, a playtest: every day the waves
## went back into the same killing ground): up to LOSS_WEIGHT by that lane's share of the dead.

const MAX_BREACH_WEIGHT: int = 120
const MAX_OBSERVED_TROOPS: int = 30
## The approach watched by the forward scouts, not the hidden interior or rear ramparts.
const SCOUT_DEPTH: float = 260.0
const MAX_STATION_WEIGHT: int = 60
const STATION_WEIGHT: int = 15
## Weight against the lane that held all of yesterday's attacker dead (a tower on a section
## weighs 150 in AssaultDirector.weakest); counted from MIN_DEAD fallen attackers.
const LOSS_WEIGHT: int = 150
const MIN_DEAD: int = 12
const MIN_WEIGHT: int = -MAX_STATION_WEIGHT - LOSS_WEIGHT

## Recent losses make a lane temporarily unattractive while this assault is in progress.
const LOSS_WINDOW: int = 90 * SimWorld.TICK_RATE
const LOSS_THREAT: int = 18
const LOSS_THREAT_CAP: int = 270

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
		if not scouted(world.siege.fortress, squad):
			continue
		var size := squad.members.size()
		var segment := world.siege.fortress.section_at(squad.anchor.y)
		intel.lanes[segment.index] = maxi(
			-MAX_STATION_WEIGHT, intel.lanes[segment.index] - STATION_WEIGHT
		)
		intel.troops.x += size if squad.def.is_ranged() else 0
		intel.troops.y += size if squad.def.has_tag(&"cavalry") else 0
	intel.troops = intel.troops.clampi(0, MAX_OBSERVED_TROOPS)
	_count_losses(world, intel)
	return intel


## This is a bounded frontage observation, not a map-wide roster or general fog of war.
static func scouted(wall: SiegeFortress, squad: SimSquad) -> bool:
	if squad.team != 0 or squad.routed or not squad.is_alive() or squad.def.has_tag(&"civilian"):
		return false
	if squad.wall_section >= 0 and not FieldRamparts.is_field(squad.wall_section):
		return squad.wall_section < wall.segments.size()
	var depth := squad.anchor.x - wall.x
	return depth >= 0.0 and depth <= SCOUT_DEPTH


## Lowers each lane's weight by its share of the attackers fallen before the keep's wall.
static func _count_losses(world: SimWorld, intel: AssaultIntel) -> void:
	var wall := world.siege.fortress
	var dead: Array[int] = []
	dead.resize(wall.segments.size())
	var total := 0
	for corpse in world.corpses:
		if corpse.team == 1 and wall.side(corpse.pos) > 0.0:
			dead[wall.section_at(corpse.pos.y).index] += 1
			total += 1
	if total < MIN_DEAD:
		return
	for index in dead.size():
		intel.lanes[index] = maxi(
			MIN_WEIGHT, intel.lanes[index] - LOSS_WEIGHT * dead[index] / total
		)


static func read(raw: Variant, sections: int) -> AssaultIntel:
	var intel := AssaultIntel.new()
	if not raw is Dictionary:
		return intel
	var data: Dictionary = raw
	var values: Variant = data.get("lanes", [])
	if values is Array and (values as Array).size() == sections:
		for value: Variant in values:
			intel.lanes.append(clampi(DataConvert.to_int(value), MIN_WEIGHT, MAX_BREACH_WEIGHT))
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


static func recent_losses(world: SimWorld, scouting_depth: float) -> PackedInt32Array:
	var wall := world.siege.fortress
	var result := PackedInt32Array()
	result.resize(wall.segments.size())
	for corpse in world.corpses:
		if (
			corpse.team == 1
			and corpse.tick >= world.tick - LOSS_WINDOW
			and corpse.pos.x > wall.x
			and corpse.pos.x < wall.x + scouting_depth
		):
			result[wall.section_at(corpse.pos.y).index] += 1
	return result


static func pressure(observed: PackedInt32Array, lane: int) -> int:
	if lane < 0 or lane >= observed.size():
		return 0
	return mini(LOSS_THREAT_CAP, observed[lane] * LOSS_THREAT)
