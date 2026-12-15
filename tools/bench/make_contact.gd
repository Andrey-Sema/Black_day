extends SceneTree
## Rebuild from campaign + normal player commands. Never load a player's profile.
const DIR := "res://tools/bench/"
const GATE := SiegeCommand.Action


func _initialize() -> void:
	var db := GameDB.load_default(20)
	if not _make(db, true) or not _make(db, false):
		printerr("Could not create contact fixtures")
		quit(1)
		return
	quit()


func _make(db: GameDB, attack: bool) -> bool:
	var id := "ridge_pass" if attack else "raven_keep"
	var name := id + "_contact"
	var txt := FileAccess.get_file_as_string(DIR + "scenarios/" + id + "_day1.json")
	var data: Dictionary = DataConvert.parse_json(txt)
	data.name = name
	data.battle.skip_to_tick = 1000 if attack else 300
	data.battle.skip_speed = 1
	var a := StoryProfile.new()
	if attack:
		a.name = "bench"
		a.completed.append(db.story.start)
		a.prepare(db, id)
		a.battle.seed_value = 71
		data.save = "../saves/" + name + ".json"
		if not _write(DIR + "saves/" + name + ".json", StoryCodec.encode(a)):
			return false
	var save_path := (DIR + "scenarios/").path_join(str(data.save)).simplify_path()
	a = StoryCodec.decode(FileAccess.get_file_as_string(save_path), db)
	if a == null or not CampaignBattle.begin(a.battle, false):
		return false
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(a.battle, db))
	var orders := attack_orders(w) if attack else gate_orders(w)
	if orders.size() != (16 if attack else 8):
		return false
	data.journal = {"seed": w.rng_seed, "orders": orders}
	print(name, " ", JSON.stringify(data.journal))
	return _write(DIR + "scenarios/" + name + ".json", JSON.stringify(data, "  "))


static func attack_orders(w: SimWorld) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for machine in w.siege.machines:
		var section := w.siege.fortress.gate_index
		if machine.profile.mode == &"access":
			section -= w.siege.fortress.lane_stride
		var cmd := AssaultPlayerCommand.order_engine(1, machine.id, section)
		if cmd.validate(w).is_empty():
			out.append(cmd.to_dict())
	for squad in w.allied_squads(1):
		var ids := PackedInt32Array([squad.id])
		out.append(AttackMoveCommand.create(1, ids, w.siege.keep.point).to_dict())
	return out


static func gate_orders(w: SimWorld) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var fort := w.siege.fortress
	for gate in fort.gates:
		if fort.west_section(gate.index):
			var ops := {
				2: GATE.OPEN_GATE, 7: GATE.LOWER_GRATE, 13: GATE.RAISE_GRATE, 18: GATE.CLOSE_GATE
			}
			for tick: int in ops:
				var action: SiegeCommand.Action = ops[tick]
				out.append(SiegeCommand.create(tick, action, fort.gate_index).to_dict())
				out.append(SiegeCommand.create(tick + 1, action, gate.index).to_dict())
			break
	return out


func _write(path: String, value: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(value + "\n")
	file.close()
	return true
