extends RefCounted
## Explains a lost Act I defense battle for tools/act1_spread.gd --why. Called with the finished
## world before the campaign settles it, so the state still holds the morning's unspent gold and
## powder. A lost battle prints three lines: how it was lost (keep or General) and when, the
## sections down at the end, the keep's health, who was left on the wall and in the yard, and the
## gold and powder the morning left and the battle spent.

var lines: PackedStringArray = []


func finish(state: CampaignState, world: SimWorld) -> void:
	if world == null or world.siege == null or world.get_winner() != 1:
		return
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
	var down := PackedStringArray()
	for index in _sections(world):
		if world.siege.fortress.segment(index).hp <= 0:
			down.append(str(index))
	var how := "General fell" if world.player_captain_fell else "keep fell"
	if not keep.destroyed and not world.player_captain_fell and keep.held_ticks > 0:
		how = "keep held by the enemy"
	var raid := world.commander != null and world.commander.raid
	var supplies := world.supplies
	var day := (
		"LOSS %s d%d%s t%d: %s, keep %d/%d"
		% [
			state.story_id,
			state.day,
			" raid" if raid else "",
			world.tick,
			how,
			keep.hp,
			keep.max_hp
		]
	)
	var left := (
		"  down at the end [%s]; left: defenders wall %d yard %d, attackers %d"
		% [",".join(down), wall, yard, attackers]
	)
	var spend := (
		"  morning left gold %d powder %d; the battle spent %d powder, %d left"
		% [
			state.gold,
			state.powder,
			supplies.powder_spent if supplies != null else -1,
			supplies.powder if supplies != null else -1,
		]
	)
	for line: String in [day, left, spend]:
		lines.append(line)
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
