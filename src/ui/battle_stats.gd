class_name BattleStats
extends RefCounted
## Live battle statistics read from simulation events: who killed how many, losses on both
## sides, damage, and enemy engines destroyed. A kill goes to the squad of the soldier who
## last hit the victim; deaths with no soldier behind them (towers, traps, fire, blasts) go
## to "towers and traps". Read-only: it never changes the simulation.

const TOP: int = 5

var enemy_dead: int = 0
var own_dead: int = 0
var damage_dealt: int = 0
var damage_taken: int = 0
var crits_dealt: int = 0
var crits_taken: int = 0
var tower_kills: int = 0
var engines_destroyed: int = 0
var display_revision: int = 0
## Kills per player squad id, and that squad's unit type for naming.
var kills: Dictionary[int, int] = {}
var kinds: Dictionary[int, StringName] = {}
var _last_hitter: Dictionary[int, int] = {}
var _engines: Dictionary[int, bool] = {}


func reset() -> void:
	display_revision += 1
	enemy_dead = 0
	own_dead = 0
	damage_dealt = 0
	damage_taken = 0
	crits_dealt = 0
	crits_taken = 0
	tower_kills = 0
	engines_destroyed = 0
	kills.clear()
	kinds.clear()
	_last_hitter.clear()
	_engines.clear()


## Counts this frame's [param messages]; [param player] is the team the player commands.
func feed(world: SimWorld, messages: Array[SimEvent], player: int) -> void:
	var changed := false
	var engines_before := engines_destroyed
	for event in messages:
		match event.type:
			SimEvent.Type.HIT:
				changed = true
				if event.source_team == player:
					damage_dealt += event.amount
					crits_dealt += int(event.critical)
				elif event.source_team >= 0:
					damage_taken += event.amount
					crits_taken += int(event.critical)
				var shooter := world.get_unit(event.source_id)
				if shooter != null and shooter.team == player:
					_last_hitter[event.target_id] = shooter.squad_id
					kinds[shooter.squad_id] = shooter.def.id
				else:
					_last_hitter.erase(event.target_id)
			SimEvent.Type.DIED:
				changed = true
				_died(event, player)
	if world.siege != null:
		_count_engines(world.siege)
	if changed or engines_before != engines_destroyed:
		display_revision += 1


func _died(event: SimEvent, player: int) -> void:
	if event.source_team == player:
		own_dead += 1
		_last_hitter.erase(event.target_id)
		return
	enemy_dead += 1
	if _last_hitter.has(event.target_id):
		var squad: int = _last_hitter[event.target_id]
		kills[squad] = kills.get(squad, 0) + 1
		_last_hitter.erase(event.target_id)
	else:
		tower_kills += 1


func _count_engines(siege: SiegeBattle) -> void:
	for machine in siege.machines:
		if machine.active():
			_engines[machine.id] = true
		elif _engines.has(machine.id):
			_engines.erase(machine.id)
			if machine.state == SiegeMachine.State.DESTROYED:
				engines_destroyed += 1


## The player's squads with the most kills: [squad id, kills], best first.
func top_squads() -> Array[Vector2i]:
	var rows: Array[Vector2i] = []
	for squad: int in kills:
		rows.append(Vector2i(squad, kills[squad]))
	rows.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y or (a.y == b.y and a.x < b.x)
	)
	return rows.slice(0, TOP)


## Several lines for the side panel.
func describe() -> String:
	var text := (
		UiText.t("Enemies slain %d · our losses %d") % [enemy_dead, own_dead]
		+ "\n"
		+ UiText.t("Damage dealt %d · taken %d") % [damage_dealt, damage_taken]
		+ "\n"
		+ UiText.t("Critical hits: ours %d · theirs %d") % [crits_dealt, crits_taken]
		+ "\n"
		+ (
			UiText.t("Towers and traps: %d kills · engines destroyed %d")
			% [tower_kills, engines_destroyed]
		)
	)
	var rank := 1
	for row in top_squads():
		text += "\n%d. %s #%d — %d" % [rank, UiText.unit(_kind(row.x)), row.x, row.y]
		rank += 1
	return text


## One line for the result banner.
func summary() -> String:
	var best := top_squads()
	var line := UiText.t("Enemies slain %d · our losses %d") % [enemy_dead, own_dead]
	if not best.is_empty():
		line += (
			"\n"
			+ (UiText.t("Best squad: %s, %d kills") % [UiText.unit(_kind(best[0].x)), best[0].y])
		)
	return line


func _kind(squad: int) -> StringName:
	return kinds[squad] if kinds.has(squad) else &""
