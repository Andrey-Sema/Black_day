extends TestCase
## Adverse native boundary fixture. The actual signed campaign, rules, roster
## and physical map are created normally; only the recruitment decoder's
## permissible courtyard is deliberately limited to its own existing keep
## exclusion. This is a test-only raw packet, not an authored gameplay map.
const SOURCE := "res://tests/sim/fixtures/raven_keep_d2_night_one_kit.json"
const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const Keep = preload("res://src/sim/siege/siege_session_keep.gd")
const Castle = preload("res://src/sim/siege/siege_session_castle.gd")
const Written = preload("res://src/sim/siege/siege_session_script.gd")
const Escort = preload("res://src/sim/siege/siege_session_escort.gd")
const Sides = preload("res://src/sim/siege/siege_session_sides.gd")
const Orders = preload("res://src/core/siege_live_orders.gd")
const GEN := 610170
const PRICE := 164


func test_accepted_raid_hire_with_no_muster_ground_refuses_without_cost_or_core_failure() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.get_unit(&"sapper").cost_gold = 205
	db.rules.town.armory_kit_percent = 20
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(SOURCE), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	assert_empty(state.audit())
	assert_true(CampaignBattle.begin(state, true))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(w != null and w.siege != null and w.siege.fortress.ring != null)
	if w == null or w.siege == null:
		return
	assert_eq(w.supplies.raid_price(&"sapper"), PRICE)
	var owner := _blocked_owner(w)
	if owner == null:
		return
	var raw := owner._native
	var quote: int = owner._quotes.get(&"sapper", -1)
	assert_true(quote >= 0)
	var packet := PackedInt64Array([Orders.QUOTED_RAID_HIRE, quote, PRICE, 0])
	var pre: Dictionary = raw.call(&"display_state", GEN)
	assert_true(DataConvert.to_bool(raw.call(&"accepts", GEN, 1, packet)))
	assert_true(owner.step(packet), SiegeRefusal.native())
	assert_eq(owner._tick, 1)
	var post: Dictionary = raw.call(&"display_state", GEN)
	assert_eq(post.get("raid_hires_v1"), PackedInt64Array([1, 0, 0, 0]))
	# The normal director adds an enemy wave at t1. No friendly body joined.
	assert_eq(
		_friendly(pre.roster as PackedFloat64Array), _friendly(post.roster as PackedFloat64Array)
	)
	var event_batch: Dictionary = raw.call(&"display_events", GEN)
	var rows: PackedInt64Array = event_batch.get("rows", PackedInt64Array())
	var noticed := false
	for at in range(0, rows.size(), 21):
		if (
			rows[at + 2] == 1
			and rows[at + 3] == SiegeDisplayEvent.RAID_HIRE_REFUSED
			and rows[at + 4] == 8
		):  # RAID_NO_GROUND
			noticed = true
	assert_true(noticed, "explicit expected no-ground disposition")
	assert_true(
		DataConvert.to_bool(raw.call(&"accepts", GEN, 2, packet)), "same kit, room and gold remain"
	)
	print("Raid no-ground disposition: native t1, no friendly join/debit/kit, explicit notice")


static func _friendly(rows: PackedFloat64Array) -> int:
	var count := 0
	for at in range(0, rows.size(), 4):
		count += int(rows[at + 1] == 0.0)
	return count


# gdlint: disable=max-returns
func _blocked_owner(source: SimWorld) -> SiegeSession:
	var kernel := SiegeSession._open()
	var works := SiegeSession.Defense.configuration(source, true)
	var templates := SiegeSession.Ring.fresh(source.db, source.rng_seed, source.army_balance, works)
	if kernel == null or works.is_empty() or templates == null:
		fail("actual raw raid launch: " + SiegeRefusal.text())
		return null
	templates.attacker_controlled = false
	templates.siege_tuning = source.siege_tuning
	templates.castle_balance = source.castle_balance
	templates.siege.tower_rate = source.siege.tower_rate
	var captured := SiegeSession.Roster.capture(source, templates)
	if captured.is_empty():
		fail(SiegeRefusal.text())
		return null
	var extra := Director.roster(source, templates, captured.roster as Array)
	if extra.is_empty():
		fail(SiegeRefusal.text())
		return null
	captured["wave_templates"] = extra
	var owner := SiegeSession._launch(
		kernel, templates, GEN, source.siege.assault_end, works, captured, source
	)
	if owner == null:
		fail(SiegeRefusal.text())
		return null
	var ring := source.siege.fortress.ring
	var original := ring.yard
	var clear := CampaignDeployment.muster_clearance(source)
	# Constraint only the hire packet, then restore the original GDScript geometry.
	ring.yard = clear.grow(-2)
	var configured := Raid.configure(owner, source, templates, captured.roster as Array)
	ring.yard = original
	if (
		not configured
		or not Keep.configure(kernel, GEN, source, owner._types)
		or not Castle.configure(owner, source, templates, captured.roster as Array)
		or not Escort.configure(kernel, GEN, source)
		or not Written.configure(owner, source, templates, captured.roster as Array)
		or not Sides.configure(kernel, GEN, source)
		or not SiegeSession.Defense.Town.configure_work(kernel, GEN, source)
		or not Raid.configure_specialist(owner, source, templates)
	):
		fail("raw no-ground quote setup: " + SiegeRefusal.native())
		return null
	var factors := SiegeSession.Care.raid_matchups(
		templates,
		owner._types,
		owner._quotes,
		source.siege.scripted != null,
		owner._raid_specialists
	)
	if (
		factors.is_empty()
		or not DataConvert.to_bool(kernel.call(&"raid_matchups", GEN, factors))
		or not DataConvert.to_bool(kernel.call(&"display_open", GEN))
	):
		fail("raw no-ground display: " + SiegeRefusal.native())
		return null
	return owner
