class_name BattleOrders
extends RefCounted
## Translates the selected squads and armed UI action into replayable orders.

const ARRANGEMENTS: Dictionary[StringName, FormationPlan.Arrangement] = {
	&"formation_line": FormationPlan.Arrangement.LINE,
	&"formation_column": FormationPlan.Arrangement.COLUMN,
	&"formation_wedge": FormationPlan.Arrangement.WEDGE,
	&"formation_square": FormationPlan.Arrangement.SQUARE,
}
const FORMATIONS: Dictionary[StringName, FormationDef.Kind] = {
	&"formation_tight": FormationDef.Kind.TIGHT,
	&"formation_loose": FormationDef.Kind.LOOSE,
	&"formation_turtle": FormationDef.Kind.TURTLE,
}
const STANCES: Dictionary[StringName, SimSquad.Stance] = {
	&"stance_aggressive": SimSquad.Stance.AGGRESSIVE,
	&"stance_defensive": SimSquad.Stance.DEFENSIVE,
	&"stance_hold": SimSquad.Stance.HOLD_GROUND,
}
const FIRE_MODES: Dictionary[StringName, SimSquad.FireMode] = {
	&"fire_at_will": SimSquad.FireMode.AT_WILL,
	&"fire_volley": SimSquad.FireMode.VOLLEY,
	&"fire_hold_fire": SimSquad.FireMode.HOLD_FIRE,
}
const POINTER_ACTIONS: Array[StringName] = [&"attack_move", &"set_rally_point", &"sortie"]

var arrangement: FormationPlan.Arrangement = FormationPlan.Arrangement.LINE
var rally: Vector2
var armed_action: StringName = &""
var _selected: PackedInt32Array = []


func reset(bounds: Rect2) -> void:
	arrangement = FormationPlan.Arrangement.LINE
	rally = Vector2(bounds.position.x + BattleSetup.FRONT_OFFSET * 0.5, bounds.get_center().y)
	armed_action = &""
	_selected.clear()


func sync_selection(ids: PackedInt32Array) -> void:
	if ids != _selected:
		_selected = ids
		arrangement = FormationPlan.Arrangement.LINE


func click(
	world: SimWorld, ids: PackedInt32Array, point: Vector2, enemy_id: int, queued: bool
) -> SimCommand:
	sync_selection(ids)
	var armed := armed_action
	armed_action = &""
	if armed == &"set_rally_point":
		rally = world.clamp_to_field(point)
		return null
	if ids.is_empty():
		return null
	if armed == &"sortie":
		return SortieCommand.from_rally(
			world.tick + 1, ids, rally, point, _usable_arrangement(world, ids), queued
		)
	if armed == &"attack_move":
		return AttackMoveCommand.create(
			world.tick + 1, ids, point, _usable_arrangement(world, ids), queued
		)
	if enemy_id > 0:
		return AttackCommand.create(world.tick + 1, ids, enemy_id, queued)
	return MoveCommand.create(world.tick + 1, ids, point, _usable_arrangement(world, ids), queued)


func action(
	world: SimWorld, ids: PackedInt32Array, requested: StringName, queued: bool
) -> SimCommand:
	sync_selection(ids)
	if requested in POINTER_ACTIONS:
		armed_action = &"" if armed_action == requested else requested
		return null
	if ids.is_empty():
		return null
	var cmd_tick := world.tick + 1
	var cmd: SimCommand
	if ARRANGEMENTS.has(requested):
		var squads := FormationPlan.collect(world, ids)
		var layout := ARRANGEMENTS[requested]
		if layout == FormationPlan.Arrangement.WEDGE and not FormationPlan.can_wedge(squads):
			return null
		arrangement = layout
		cmd = MoveCommand.create(
			cmd_tick, ids, FormationPlan.center_of(squads, queued), layout, queued
		)
	elif FORMATIONS.has(requested):
		var kind := FORMATIONS[requested]
		if (
			kind != FormationDef.Kind.TURTLE
			or FormationPlan.has_shields(FormationPlan.collect(world, ids))
		):
			cmd = SetFormationCommand.create(cmd_tick, ids, kind)
	elif STANCES.has(requested):
		cmd = SetStanceCommand.create(cmd_tick, ids, STANCES[requested])
	elif FIRE_MODES.has(requested):
		cmd = SetFireModeCommand.create(cmd_tick, ids, FIRE_MODES[requested])
	elif requested == &"retreat":
		cmd = RetreatCommand.create(cmd_tick, ids, rally, FormationPlan.Arrangement.LINE, queued)
	return cmd


func _usable_arrangement(world: SimWorld, ids: PackedInt32Array) -> FormationPlan.Arrangement:
	if (
		arrangement == FormationPlan.Arrangement.WEDGE
		and not FormationPlan.can_wedge(FormationPlan.collect(world, ids))
	):
		return FormationPlan.Arrangement.LINE
	return arrangement
