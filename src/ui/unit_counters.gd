class_name UnitCounters
extends RefCounted
## Who beats whom, read straight from the unit table: a unit is strong against the tags in
## its bonus_vs, and set pikes (tag "brace") stop charging horsemen. Used by the stat card
## ("Weak against") and the field guide, so the player can pick an answer to a wave.

## A bonus below this does not count as a counter (small edges are not worth a line).
const MIN_BONUS: float = 1.3
const BRACE_BONUS: float = 2.0
## Names listed at most.
const LIMIT: int = 4


## Units that hit [param def] hard, strongest edge first.
static func threats(db: GameDB, def: UnitDef) -> Array[StringName]:
	var edges: Dictionary[StringName, float] = {}
	for id: StringName in db.units:
		var other := db.get_unit(id)
		if other == def or other.has_tag(&"civilian") or other.hidden:
			continue
		var edge := _edge(other, def)
		if edge >= MIN_BONUS:
			edges[id] = edge
	return _ranked(db, edges)


## Units that [param def] hits hard, strongest edge first.
static func prey(db: GameDB, def: UnitDef) -> Array[StringName]:
	var edges: Dictionary[StringName, float] = {}
	for id: StringName in db.units:
		var other := db.get_unit(id)
		if other == def or other.has_tag(&"civilian") or other.hidden:
			continue
		var edge := _edge(def, other)
		if edge >= MIN_BONUS:
			edges[id] = edge
	return _ranked(db, edges)


static func _edge(attacker: UnitDef, target: UnitDef) -> float:
	var best := 1.0
	for tag: StringName in attacker.bonus_vs:
		if target.has_tag(tag):
			best = maxf(best, attacker.bonus_vs[tag])
	if attacker.can_brace() and target.has_tag(&"cavalry") and target.charge_bonus > 0.0:
		best = maxf(best, BRACE_BONUS)
	return best


## Strongest edge first; hireable units before enemy-only ones, then cheaper first.
static func _ranked(db: GameDB, edges: Dictionary[StringName, float]) -> Array[StringName]:
	var ids: Array[StringName] = edges.keys()
	ids.sort_custom(
		func(a: StringName, b: StringName) -> bool:
			if not is_equal_approx(edges[a], edges[b]):
				return edges[a] > edges[b]
			var hire_a := db.get_unit(a).is_hireable()
			if hire_a != db.get_unit(b).is_hireable():
				return hire_a
			return String(a) < String(b)
	)
	return ids.slice(0, LIMIT)
