class_name Champion
extends RefCounted
## The player's heroes fight like champions (0.18.0, tag "champion"; numbers: rules.json
## "heroes", champion_*): they shrug off most of every blow and shot, and each blow of theirs
## sweeps up to a few more foes standing by the struck one. A level-1 hero beats a full
## tier-5 squad losing at most 40 % health (tools/hero_duel.gd, tests/sim/test_heroes.gd).

static var _near: Array[SimUnit] = []


## [param damage] a champion [param victim] actually takes (others: unchanged).
static func ward(world: SimWorld, victim: SimUnit, damage: int) -> int:
	if not victim.def.champion:
		return damage
	return maxi(1, damage * world.db.rules.heroes.champion_ward_percent / 100)


## The sweep of a champion's blow of [param damage] on [param target]: the nearest other foes
## within reach of the target take a share (no crits, charges or second sweeps).
static func cleave(world: SimWorld, attacker: SimUnit, target: SimUnit, damage: int) -> void:
	if not attacker.def.champion:
		return
	var rules := world.db.rules.heroes
	var most := rules.champion_cleave_targets + DoctrineDrill.cleave(world, attacker.team)
	if most <= 0 or rules.champion_cleave_percent <= 0:
		return
	var reach := rules.champion_cleave_reach + target.def.radius
	_near.clear()
	world.grid.query_opponents(target.pos, reach + world.max_body_radius, attacker.team, _near)
	var picked: Array[SimUnit] = []
	var gaps: Array[float] = []
	for other in _near:
		if other == target or not other.is_alive() or other.team == attacker.team:
			continue
		var gap := other.pos.distance_to(target.pos) - other.def.radius
		if gap > reach or not Combat.melee_possible(world, attacker, other):
			continue
		# Keep the closest few, ties by id: the grid's order never decides who is struck.
		var at := picked.size()
		while (
			at > 0
			and (gaps[at - 1] > gap or (gaps[at - 1] == gap and picked[at - 1].id > other.id))
		):
			at -= 1
		picked.insert(at, other)
		gaps.insert(at, gap)
		if picked.size() > most:
			picked.pop_back()
			gaps.pop_back()
	var share := maxi(1, damage * rules.champion_cleave_percent / 100)
	for other in picked:
		world.events.append(SimEvent.between(SimEvent.Type.HIT, attacker, other, share))
		Combat.apply_damage(world, other, share, attacker.pos)
