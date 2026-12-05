class_name CampaignTowerAim
extends RefCounted
## Sector towers between campaign battles (0.21.0): the player turns their field of fire in the
## morning or at night for free; the turn is saved with the tower ("aim", degrees) and kept when
## the keep is rebuilt as before.


## Turns a restored sector tower back to where it pointed (a save row's "aim", degrees).
static func restore(siege: SiegeBattle, tower: SiegeTower, row: Dictionary) -> void:
	var aim := DataConvert.to_int(row.get("aim"), 0)
	if aim != 0:
		tower.turn(aim, roundi(siege.catalog.number("tower_aim_limit")))


## Turns the sector of the tower at wall [param site] or field point [param at] to
## [param side] (SiegeCommand.AIM_LEFT or AIM_RIGHT), free. Returns a notice ("" when done).
static func turn(
	state: CampaignState, db: GameDB, side: StringName, site: int, at: Vector2
) -> String:
	if not state.can_manage():
		return "Fortification work is available in the morning and at night."
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, saved))
	CampaignFort.restore(siege, saved)
	var tower: SiegeTower = (
		siege.works.tower_at(at, 0.0) if at.is_finite() else siege.towers.get(site)
	)
	if tower == null or tower.hp <= 0:
		return "Choose a tower."
	if not tower.sector():
		return "This tower shoots all round."
	var command := SiegeCommand.create(0, SiegeCommand.Action.AIM_TOWER, -1, [], side)
	if not command.turn_tower(siege.catalog, tower):
		return "The tower cannot turn further."
	CampaignFort.store(state, siege)
	return ""


## Turns a rebuilt tower as the plan had it (the turns are free).
static func rebuild(
	state: CampaignState, db: GameDB, row: Dictionary, site: int, at: Vector2 = Vector2.INF
) -> void:
	var step := roundi(db.siege.number("tower_aim_step"))
	var wanted := DataConvert.to_int(row.get("aim"), 0)
	var side := SiegeCommand.AIM_RIGHT if wanted > 0 else SiegeCommand.AIM_LEFT
	for i in absi(wanted) / maxi(1, step):
		if not turn(state, db, side, site, at).is_empty():
			return


## Turns the planned field towers of [param works] as the plan had them.
static func rebuild_field(state: CampaignState, db: GameDB, works: Dictionary) -> void:
	for row: Variant in works.get("towers", []) as Array:
		if row is Dictionary:
			var place := Vector2(
				DataConvert.to_float((row as Dictionary).get("x"), INF),
				DataConvert.to_float((row as Dictionary).get("y"), INF)
			)
			if place.is_finite():
				rebuild(state, db, row as Dictionary, -1, place)


## Adds the aim of [param tower] to its save [param row] (only when turned); returns the row.
static func save(tower: SiegeTower, row: Dictionary) -> Dictionary:
	if tower.aim != 0:
		row["aim"] = tower.aim
	return row
