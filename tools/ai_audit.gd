extends SceneTree
## AI audit (0.15.0): every unit type fights the same mixed army on the same seeds, three
## squads of it beside a swordsman and an archer squad. Measures what its AI does:
##   target   — value of the enemy squad it fights over the best enemy in sight (1.0 = best;
##              value = wound per blow / health, a charge into set pikes counts a third);
##   react    — seconds from the first enemy in sight to having a target;
##   stale    — share of time it keeps a dead or fleeing target while others are in sight;
##   scatter  — mean distance of soldiers from their places (px), lower = tighter ranks;
##   reverse  — share of moving steps that turn back (twitching);
##   allies   — share of time another friendly squad stands within 220 px;
##   charges, braces, shots — per squad-minute; trade — damage dealt over damage taken;
##   routs    — squads that broke, per squad.
## Usage: godot --headless -s res://tools/ai_audit.gd -- --seeds=2 [--units=pikeman,archer]

const ENEMY: Dictionary = {
	&"militia": 2,
	&"pikeman": 1,
	&"greatsword": 1,
	&"archer": 1,
	&"gendarme": 1,
	&"scout_rider": 1,
}
const SECONDS: int = 75
const SAMPLE: int = 5

var db: GameDB


class Meter:
	extends RefCounted
	var target_sum: float = 0.0
	var target_n: int = 0
	var react_sum: float = 0.0
	var react_n: int = 0
	var stale: int = 0
	var stale_n: int = 0
	var scatter_sum: float = 0.0
	var scatter_n: int = 0
	var moving: int = 0
	var reversals: int = 0
	var allies: int = 0
	var allies_n: int = 0
	var charges: int = 0
	var braces: int = 0
	var shots: int = 0
	var dealt: int = 0
	var taken: int = 0
	var squad_minutes: float = 0.0
	var routs: int = 0
	var squads: int = 0


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var seeds := 2
	var only: PackedStringArray = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			seeds = maxi(1, arg.trim_prefix("--seeds=").to_int())
		elif arg.begins_with("--units="):
			only = arg.trim_prefix("--units=").split(",", false)
	var ids: Array = db.units.keys().filter(
		func(id: StringName) -> bool:
			return id != PlayerCaptainDeployment.UNIT and not db.get_unit(id).has_tag(&"civilian")
	)
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	print(
		(
			"| Unit | target | react s | stale | scatter px | reverse | allies | charges/min"
			+ " | braces/min | shots/min | trade | routs |"
		)
	)
	print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
	for id: StringName in ids:
		if not only.is_empty() and String(id) not in only:
			continue
		var meter := Meter.new()
		for rng_seed in seeds:
			_battle(id, rng_seed, meter)
		_print(id, meter)
	quit()


func _battle(subject: StringName, rng_seed: int, meter: Meter) -> void:
	var left := {subject: 3, &"swordsman": 1, &"archer": 1}
	var world := BattleSetup.open_field(db, 500 + rng_seed, left, ENEMY, 900.0)
	world.morale = BattleMorale.new()
	var mine: Array[SimSquad] = []
	for squad in world.squads:
		if squad.team == 0 and squad.def.id == subject:
			mine.append(squad)
	meter.squads += mine.size()
	var ids: Dictionary[int, bool] = {}
	var seen: Dictionary[int, int] = {}
	var targeted: Dictionary[int, bool] = {}
	var routed: Dictionary[int, bool] = {}
	var steps: Dictionary[int, Vector2] = {}
	for squad in mine:
		for unit in squad.members:
			ids[unit.id] = true
	while world.tick < SimWorld.TICK_RATE * SECONDS and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		_events(world, ids, meter)
		_steps(world, ids, steps, meter)
		if world.tick % SAMPLE != 0:
			continue
		for squad in mine:
			if not squad.is_alive():
				continue
			meter.squad_minutes += float(SAMPLE) / SimWorld.TICK_RATE / 60.0
			if squad.routed:
				routed[squad.id] = true
				continue
			_sample(world, squad, meter, seen, targeted)
	meter.routs += routed.size()


func _events(world: SimWorld, ids: Dictionary[int, bool], meter: Meter) -> void:
	for event in world.events:
		var mine := ids.has(event.source_id)
		match event.type:
			SimEvent.Type.CHARGE:
				meter.charges += int(mine)
			SimEvent.Type.BRACED:
				meter.braces += int(mine)
			SimEvent.Type.FIRE:
				meter.shots += int(mine)
			SimEvent.Type.HIT:
				if mine:
					meter.dealt += event.amount
				elif ids.has(event.target_id):
					meter.taken += event.amount


func _steps(
	world: SimWorld, ids: Dictionary[int, bool], steps: Dictionary[int, Vector2], meter: Meter
) -> void:
	for unit in world.units:
		if not ids.has(unit.id) or unit.withdrawing or unit.state == SimUnit.State.ROUTING:
			continue
		var full := unit.def.speed / float(SimWorld.TICK_RATE)
		var step := unit.pos - unit.prev_pos
		if step.length() <= full * 0.15:
			steps.erase(unit.id)
			continue
		meter.moving += 1
		var before: Vector2 = steps.get(unit.id, Vector2.ZERO)
		if before != Vector2.ZERO and step.dot(before) < 0.0:
			meter.reversals += 1
		steps[unit.id] = step


func _sample(
	world: SimWorld,
	squad: SimSquad,
	meter: Meter,
	seen: Dictionary[int, int],
	targeted: Dictionary[int, bool]
) -> void:
	meter.scatter_sum += squad.cohesion_error()
	meter.scatter_n += 1
	var sight := squad.def.sight_range + squad.width()  # the reach SquadAI looks within
	var best := 0.0
	var any_in_sight := false
	var near_ally := false
	for other in world.squads:
		if other == squad or not other.is_alive():
			continue
		var distance := other.anchor.distance_to(squad.anchor)
		if other.team == squad.team:
			near_ally = near_ally or (distance <= 220.0 and not other.routed)
			continue
		if distance > sight or other.routed:
			continue
		any_in_sight = true
		best = maxf(best, _value(squad, other))
	meter.allies += int(near_ally)
	meter.allies_n += 1
	if any_in_sight and not seen.has(squad.id):
		seen[squad.id] = world.tick
	var target := world.get_squad(squad.target_squad_id)
	if any_in_sight:
		meter.stale_n += 1
		if target == null or not target.is_alive() or target.routed:
			meter.stale += int(squad.target_squad_id != -1)
	if target != null and target.is_alive() and not targeted.has(squad.id):
		targeted[squad.id] = true
		var since: int = seen.get(squad.id, world.tick)  # a target before "in sight": no delay
		meter.react_sum += float(world.tick - since) / SimWorld.TICK_RATE
		meter.react_n += 1
	if target != null and target.is_alive() and best > 0.0 and _fights(squad):
		meter.target_sum += minf(1.0, _value(squad, target) / best)
		meter.target_n += 1


## Squads whose job is to wound (healers, banners and drums are judged by the other columns).
func _fights(squad: SimSquad) -> bool:
	var def := squad.def
	return not (def.has_tag(&"healer") or def.has_tag(&"banner") or def.has_tag(&"drum"))


func _value(squad: SimSquad, enemy: SimSquad) -> float:
	var value := float(CombatRules.compute_damage(squad.def, enemy.def)) / enemy.def.max_hp
	if squad.def.has_tag(&"cavalry") and not squad.def.is_ranged() and enemy.def.can_brace():
		value /= 3.0
	return value


func _print(id: StringName, meter: Meter) -> void:
	var minutes := maxf(0.01, meter.squad_minutes)
	print(
		(
			"| %s | %s | %s | %d%% | %.0f | %.1f%% | %d%% | %.1f | %.1f | %.1f | %.2f | %.2f |"
			% [
				id,
				"%.2f" % (meter.target_sum / meter.target_n) if meter.target_n > 0 else "-",
				"%.1f" % (meter.react_sum / meter.react_n) if meter.react_n > 0 else "-",
				roundi(100.0 * meter.stale / maxi(1, meter.stale_n)),
				meter.scatter_sum / maxi(1, meter.scatter_n),
				100.0 * meter.reversals / maxi(1, meter.moving),
				roundi(100.0 * meter.allies / maxi(1, meter.allies_n)),
				meter.charges / minutes,
				meter.braces / minutes,
				meter.shots / minutes,
				float(meter.dealt) / maxi(1, meter.taken),
				float(meter.routs) / maxi(1, meter.squads),
			]
		)
	)
