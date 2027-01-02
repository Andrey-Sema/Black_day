extends SceneTree
## One signed fixture; actual ReinforcePanel signal → public command boundary.
## Read-only offer census plus one user-visible refusal and one ordinary paid hire.
const Orders = preload("res://src/core/siege_live_orders.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
var replies: Array[Dictionary] = []
var active_runner: SimRunner
var active_replay: Replay


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(2)
		return
	var fixture := JSON.parse_string(FileAccess.get_file_as_string(args[0])) as Dictionary
	var signed := str(fixture.get("signed_preparation", ""))
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(signed, db, false, true)
	if (
		state == null
		or not state.verified
		or not state.audit().is_empty()
		or not CampaignBattle.begin(state, true)
	):
		print("PROBE_FAILED invalid signed raid")
		quit(1)
		return
	active_replay = CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, active_replay)
	active_runner = SimRunner.new(w, false)
	if not active_runner.begin_defense(state, 2900033):
		print("PROBE_FAILED ", SiegeRefusal.text())
		quit(1)
		return
	var p := ReinforcePanel.new()
	p.requested.connect(_requested)
	p.refresh(w, state)
	var owner := active_runner.live.owner
	var offered := Raid.offers(w)
	var entries: Array[Dictionary] = []
	for kind: StringName in p._buttons:
		var button: Button = p._buttons[kind]
		var quote: int = p._prices[kind]
		var cmd := RaidHireCommand.create(w.tick + 1, kind, quote)
		var packet := Orders.encode(w, owner, cmd)
		entries.append(
			{
				"kind": String(kind),
				"price": quote,
				"disabled": button.disabled,
				"ui_blocker": str(button.get_meta("blocker", "")),
				"local": cmd.validate(w),
				"owner_quote": owner._quotes.get(kind, -1),
				"encoded": Array(packet),
				"takes": Orders.takes(w, owner, cmd)
			}
		)
	print(
		"OFFER_CENSUS ",
		JSON.stringify(
			{
				"source_sha": signed.sha256_text(),
				"abi": SiegeSession.VERSION,
				"visible": p.visible,
				"room": w.supplies.raid_room,
				"gold": w.supplies.starting_gold,
				"owner_offers": Array(offered),
				"rows": entries
			}
		)
	)
	var medic: Button = p._buttons.get(&"medic")
	var control: Button = p._buttons.get(&"sapper")
	if medic == null or medic.disabled or control == null or control.disabled:
		p.free()
		quit(1)
		return
	var spent_before := w.supplies.raid_spent()
	var gold_before := state.gold
	var tick_before := w.tick
	var hires_before := w.supplies.raid_squads.size()
	medic.pressed.emit()
	print(
		"MEDIC_AFTER_REFUSAL ",
		JSON.stringify(
			{
				"spent_before": spent_before,
				"spent_after": w.supplies.raid_spent(),
				"state_gold_before": gold_before,
				"state_gold_after": state.gold,
				"tick_before": tick_before,
				"tick_after": w.tick,
				"hires_before": hires_before,
				"hires_after": w.supplies.raid_squads.size(),
				"pending": w._pending.size(),
				"replies": replies
			}
		)
	)
	control.pressed.emit()
	var debit_quote: int = p._prices[&"sapper"]
	p.free()
	active_runner.start(80)
	active_runner.collect()
	var replay := Verify.verify(state, active_replay, w, 2900034)
	var result := {
		"control_quote": debit_quote,
		"spent": w.supplies.raid_spent(),
		"hires": Array(w.supplies.raid_squads),
		"kinds": Array(w.supplies.raid_kinds),
		"tick": w.tick,
		"native_ticks": w.cpp_ticks,
		"stopped": active_runner.live.stopped,
		"dropped": active_runner.live.dropped,
		"replay": replay,
		"audit": Array(w.validate()),
		"replies": replies
	}
	print("CONTROL_RESULT ", JSON.stringify(result))
	quit(
		(
			0
			if (
				replies.size() == 2
				and replies[0]["accepted"] == false
				and replies[1]["accepted"] == true
				and w.supplies.raid_spent() == debit_quote
				and w.supplies.raid_squads.size() == 1
				and replay.is_empty()
				and w.cpp_ticks == 80
			)
			else 1
		)
	)


func _requested(kind: StringName, price: int) -> void:
	var cmd := RaidHireCommand.create(active_runner.world.tick + 1, kind, price)
	var ok := active_runner.queue_command(cmd)
	if ok:
		active_replay.record(cmd)
	replies.append(
		{"kind": String(kind), "price": price, "accepted": ok, "reason": active_runner.refusal}
	)
