extends "res://tools/profile_story_assault.gd"

const Scenario = preload("res://tools/profile_sim.gd")

func build_world(db: GameDB, label: String) -> SimWorld:
	var army := Scenario._army(db, 300)
	if label == "defense":
		return BattleSetup.from_replay(db, BattleSetup.commander_replay(23, AssaultDirector.Difficulty.VETERAN, 0))
	if label == "field":
		return BattleSetup.open_field(db, 1, army, army)
	if label == "valid":
		return preload("res://valid.gd")._siege(db, army)
	if label == "siege":
		return Scenario._siege(db, army)
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	_works = 18 if label == "stress" else 0
	if label == "stress":
		_stress(world, 1200)
	_add_works(world)
	_orders(world, world.siege.fortress.gate_index)
	return world

func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for label: String in ["field", "siege", "valid", "stress", "ridge", "defense"]:
		var a := build_world(db, label)
		var b := build_world(db, label)
		var cap := 1160 if label == "ridge" else (176 if label == "stress" else 200)
		if label == "defense":
			cap = 2000
		var warm := 980 if label == "ridge" else (36 if label == "stress" else 0)
		var mode := 2 if a.water != null or a.front != null else 1
		var meta := {"case":label,"units":a.units.size(),"water":a.water != null,"front":a.front != null,"ring":a.siege != null and a.siege.fortress.ring != null,"warm":warm,"cap":cap,"bypass":mode}
		assert(a.native != null and a.soldier_batch != null and b.soldier_batch != null)
		meta["initial_issues"] = Array(a.validate())
		var orig := a.soldier_batch
		var alt := b.soldier_batch
		var diverged := false
		var counts := {}
		for i in cap:
			if i == warm:
				counts.clear()
			SoldierBatch.audit = counts
			SoldierBatch.bypass = 0
			a.step()
			if label == "defense" and a.get_winner() != SimWorld.NO_WINNER:
				meta["stop"] = a.tick
				break
			if not diverged:
				SoldierBatch.audit = {}
				SoldierBatch.bypass = mode
				b.step()
				if a.checksum() != b.checksum():
					diverged = true
					meta["first_hash_diff"] = a.tick
					meta["ref_sum"] = a.checksum()
					meta["forced_sum"] = b.checksum()
					meta["forced_rows"] = alt.stepped
					for unit in a.units:
						var other := b.get_unit(unit.id)
						if other == null:
							meta["missing"] = unit.id
							break
						if unit.pos != other.pos or unit.target_id != other.target_id or unit.state != other.state or unit.hp != other.hp or unit.cooldown_ticks != other.cooldown_ticks:
							meta["id"] = unit.id
							meta["ref"] = [unit.pos.x, unit.pos.y, unit.target_id, unit.state, unit.hp, unit.cooldown_ticks]
							meta["forced"] = [other.pos.x, other.pos.y, other.target_id, other.state, other.hp, other.cooldown_ticks]
							break
		SoldierBatch.bypass = 0
		meta["default_batch_rows_total"] = orig.stepped
		meta["default_retired"] = a.soldier_batch == null
		meta["default_calls_in_window"] = counts
		meta["end_hash"] = a.checksum()
		meta["issues"] = Array(a.validate())
		print("AUDIT ", JSON.stringify(meta))
	quit()
