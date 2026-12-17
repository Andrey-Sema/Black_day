class_name RangedPostInput
extends RefCounted


## Double-click remains type selection everywhere except a friendly mounted shooter.
static func compact_at(battle: BattleSession, point: Vector2, alpha: float) -> bool:
	var world := battle.world
	if world.siege == null or not world.siege.shared_ranged_wall_slots or battle._story.open:
		return false
	var unit := Selection.unit_at(world.units, point, BattleSpace.PROJECTION, alpha, 0, true)
	if unit == null:
		return false
	var squad := world.get_squad(unit.squad_id)
	if squad == null or squad.wall_section < 0 or not RangedWallSlots.applies(world, squad):
		return false
	var ids := PackedInt32Array([squad.id])
	battle.selection.select_ids(ids)
	battle._hud.wall_popup.hide()
	if battle.scenario == 0 and battle._campaign.state.can_manage():
		var wall := world.siege.fortress
		var post := wall.center(wall.segment(squad.wall_section))
		battle._campaign.post(world, ids, post, squad.wall_section, true)
	else:
		battle._submit(
			SiegeCommand.create(
				world.tick + 1, SiegeCommand.Action.COMPACT_RANGED_POST, -1, ids
			)
		)
	return true
