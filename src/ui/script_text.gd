class_name ScriptText
extends RefCounted
## What the player reads and sees of a battle the author has written (ScriptedBattle): the
## order to lead everyone out, the time left, who got away, and the place on the field.

const ZONE := Color("8fe39a")


## The goal's line above the field; empty outside such a battle and before the order comes.
static func goal(world: SimWorld) -> String:
	var script := _script(world)
	if script == null or not script.timed():
		return ""
	var seconds := script.seconds_left(world)
	if script.goal == ScriptedBattle.Goal.ROUT:
		return (
			UiText.t("Beat the whole gang before it gets away · %d:%02d left")
			% [seconds / 60, seconds % 60]
		)
	if script.goal == ScriptedBattle.Goal.CONVOY:
		return (
			UiText.t("Bring the caravan through the open gate · %d:%02d left\n%s")
			% [seconds / 60, seconds % 60, _convoy(world, script)]
		)
	return (
		UiText.t("Lead everyone to the fork in the west · %d:%02d left\nAway %d of %d, at least %d")
		% [seconds / 60, seconds % 60, script.away, script.people, script.needed()]
	)


## What the caravan is doing: it moves only beside a squad of ours and away from the enemy.
static func _convoy(world: SimWorld, script: ScriptedBattle) -> String:
	if script.plunder_ticks > 0:
		var left := maxi(0, script.patience_ticks - script.plunder_ticks)
		return (
			UiText.t("The caravan is being plundered: %d s")
			% ceili(left / float(SimWorld.TICK_RATE))
		)
	var task := world.opening
	if task != null and task.blocked:
		return UiText.t("Drive the enemy away from the caravan")
	if task != null and task.escorted:
		return UiText.t("The caravan is on its way")
	return UiText.t("The caravan waits for an escort")


## The sides the written columns come from, for the preparations; empty without them.
static func sides(world: SimWorld) -> String:
	var script := _script(world)
	var names := PackedStringArray()
	if script != null:
		for march in script.marches:
			var name := UiText.t(ScriptedBattle.SIDES[march[1] as int])
			if name not in names:
				names.append(name)
	return ", ".join(names)


## Where to lead the people; Vector2.INF when nobody has to leave.
static func exit(world: SimWorld) -> Vector2:
	var script := _script(world)
	return script.exit_point if script != null and script.open else Vector2.INF


## The committed load follows immutable native resident-company ordinals; a
## disappeared company never shifts the next commodity onto another squad.
## This is live selection data only, never evidence of delivery.
static func cargo_companies(world: SimWorld, team: int = 0) -> Dictionary[int, Dictionary]:
	var result: Dictionary[int, Dictionary] = {}
	var script := _script(world)
	if (
		team != 0
		or world.attacker_controlled
		or script == null
		or not script.open
		or script.goal != ScriptedBattle.Goal.STAND
		or script.outcome != ScriptedBattle.Outcome.OPEN
	):
		return result
	var ordinal := 0
	for kind: String in StoryOperationCargo.COMMODITIES:
		var amount := DataConvert.to_int(script.cargo.get(kind, 0))
		if amount <= 0:
			continue
		if ordinal >= script.resident_company_ids.size():
			break
		var id := script.resident_company_ids[ordinal]
		ordinal += 1
		var squad := world.get_squad(id)
		if (
			squad != null
			and squad.team == team
			and squad.def.id == ScriptedBattle.RESIDENT
			and Selection.can_pick(squad)
			and not result.has(id)
		):
			result[id] = {"kind": kind, "load": amount}
	return result


## The written columns' gold, shown with the enemy's purse once a doctrine tells it.
static func gold(world: SimWorld) -> int:
	var script := _script(world)
	return script.gold if script != null else 0


## The circle of safety on the field, with its name over it.
static func draw(canvas: Node2D, world: SimWorld) -> void:
	var point := exit(world)
	if point == Vector2.INF:
		return
	var radius := _script(world).exit_radius
	RangeRings.ring(canvas, point, radius, ZONE)
	RangeRings.ring(canvas, point, radius * 0.94, ZONE)
	var font := ThemeDB.fallback_font
	var text := UiText.t("The fork: everyone here")
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
	var at := BattleSpace.project(point) - Vector2(width * 0.5, radius * BattleSpace.DEPTH + 14.0)
	canvas.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 6, Color.BLACK)
	canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, ZONE)


static func _script(world: SimWorld) -> ScriptedBattle:
	return world.siege.scripted if world.siege != null else null
