extends RefCounted
## Explains a lost Act I defense day for tools/act1_play.gd (set as its probe). It samples the
## battle between owner pulses and, when the campaign records a defeat, prints one line: how the
## day was lost (keep or General) and when, the first breaches, the keep's lowest health, who was
## left on the wall and in the yard, and the gold and powder the morning left unspent.
## Sampling is only as fine as the runner's pulses, so ticks are "seen at".

var lines: PackedStringArray = []
var _breaches: Dictionary[int, int] = {}
var _general_at: int = -1
var _keep_min: int = -1
var _keep_first_hit: int = -1
var _inside_at: int = -1
var _raid: bool = false
var _morning: String = ""


func begin(state: CampaignState, world: SimWorld, raid: bool) -> void:
	_breaches.clear()
	_general_at = -1
	_keep_min = -1
	_keep_first_hit = -1
	_inside_at = -1
	_raid = raid
	var yard := 0
	var wall := 0
	for squad in world.squads:
		if squad.team != 0 or not squad.is_alive():
			continue
		if squad.wall_section >= 0:
			wall += squad.members.size()
		else:
			yard += squad.members.size()
	var down := PackedStringArray()
	for index in _sections(world):
		if world.siege.fortress.segment(index).hp <= 0:
			down.append(str(index))
	_morning = (
		"gold %d powder %d keep %d/%d wall %d yard %d down [%s]"
		% [
			state.gold,
			state.powder,
			world.siege.keep.hp,
			world.siege.keep.max_hp,
			wall,
			yard,
			",".join(down)
		]
	)
	sample(world)


func sample(world: SimWorld) -> void:
	if world == null or world.siege == null:
		return
	for index in _sections(world):
		if not _breaches.has(index) and world.siege.fortress.segment(index).hp <= 0:
			_breaches[index] = world.tick
	if _general_at < 0 and world.player_captain_fell:
		_general_at = world.tick
	var keep := world.siege.keep
	if _keep_min < 0 or keep.hp < _keep_min:
		_keep_min = keep.hp
	if _keep_first_hit < 0 and keep.hp < keep.max_hp:
		_keep_first_hit = world.tick
	if _inside_at < 0 and keep.held_ticks > 0:
		_inside_at = world.tick


func finish(state: CampaignState, world: SimWorld, failed: String) -> void:
	if state.phase != CampaignState.Phase.DEFEAT and failed.is_empty():
		return
	sample(world)
	var keep := world.siege.keep
	var wall := 0
	var yard := 0
	var attackers := 0
	for unit in world.units:
		if not unit.is_alive() or unit.def.has_tag(&"civilian"):
			continue
		if unit.team == 1:
			attackers += 1
			continue
		var squad := world.get_squad(unit.squad_id)
		if squad != null and squad.wall_section >= 0:
			wall += 1
		else:
			yard += 1
	var order: Array[int] = []
	order.assign(_breaches.keys())
	order.sort_custom(func(a: int, b: int) -> bool: return _breaches[a] < _breaches[b])
	var breaches := PackedStringArray()
	for index: int in order.slice(0, 6):
		breaches.append("%d@t%d" % [index, _breaches[index]])
	var how := "General fell" if world.player_captain_fell else "keep fell"
	if not keep.destroyed and not world.player_captain_fell and keep.held_ticks > 0:
		how = "keep held by the enemy"
	var supplies := world.supplies
	(
		lines
		. append(
			(
				"LOSS %s d%d%s t%d: %s (General@%s, keep %d/%d min %d, first hit t%s, enemy at keep t%s)"
				% [
					state.story_id,
					state.day,
					" raid" if _raid else "",
					world.tick,
					how,
					str(_general_at),
					keep.hp,
					keep.max_hp,
					_keep_min,
					str(_keep_first_hit),
					str(_inside_at),
				]
			)
		)
	)
	(
		lines
		. append(
			(
				"  breaches %s; left: defenders wall %d yard %d, attackers %d, waves %d"
				% [
					", ".join(breaches) if breaches.size() > 0 else "none",
					wall,
					yard,
					attackers,
					world.commander.waves if world.commander != null else 0,
				]
			)
		)
	)
	(
		lines
		. append(
			(
				"  morning: %s; battle powder left %d spent %d"
				% [
					_morning,
					supplies.powder if supplies != null else -1,
					supplies.powder_spent if supplies != null else -1,
				]
			)
		)
	)
	for line: String in lines.slice(lines.size() - 3):
		print(line)


static func _sections(world: SimWorld) -> PackedInt32Array:
	var out := PackedInt32Array()
	var fortress := world.siege.fortress
	var total := fortress.segments.size()
	if fortress.ring != null:
		total += fortress.ring.pieces.size()
	for index in total:
		if fortress.segment(index) != null:
			out.append(index)
	return out
