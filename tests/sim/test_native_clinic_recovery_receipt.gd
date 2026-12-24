# gdlint: disable=max-returns
extends TestCase
## A valid old recovery queue is the fixture. Combat, the receipt, settlement, the
## mandatory raid, and the first playable morning use the production APIs.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const GEN := 13042
const REFUSAL := "No free wall positions for this squad."


func test_two_wounded_rosters_return_after_native_terminal_receipt() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var state := StoryProfile.new().prepare(db, "raven_keep")
	assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.build(db, "infirmary"), "")
	for _guard in 4:  # the stock garrison lets the enemy into the court, to the clinic
		assert_eq(state.hire(db, &"swordsman"), "")
	assert_eq(state.hire(db, &"archer"), "")
	assert_eq(state.hire(db, &"archer"), "")
	var a := DataConvert.to_int(state.roster[-2]["id"])
	var b := DataConvert.to_int(state.roster[-1]["id"])
	state.roster[-2]["fit"] = 2
	state.roster[-1]["fit"] = 3
	state.roster[-2]["wounded"] = [2, 2, 2]
	state.roster[-1]["wounded"] = [2, 2, 2]
	var saved := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(saved != null, "the ordinary checkpoint decoder admits the wounded fixture")
	if saved == null:
		return
	state = saved
	var preview := _world(state, db)
	var wall := preview.siege.fortress
	var empty: Dictionary[int, int] = {}
	var home := -1
	for part: SiegeSegment in wall.ring.pieces.slice(0, wall.ring.side_pieces / 2):
		if RangedWallSlots.plan(wall, part.index, 8, empty, false).size() == 8:
			if RangedWallSlots.plan(wall, part.index, 16, empty).size() == 16:
				home = part.index
				break
	assert_true(home >= 0, "north-west post must offer 8 on its frontage, 16 with its neighbors")
	if home < 0:
		return
	var point := wall.center(wall.segment(home))
	assert_eq(CampaignDeployment.post(state, db, [a], point, home), "")
	assert_eq(CampaignDeployment.post(state, db, [b], point, home), "")
	var before_a := CampaignDeployment.seats_of(_row(state, a))
	var before_b := CampaignDeployment.seats_of(_row(state, b))
	assert_eq(before_a.size(), 2)
	assert_eq(before_b.size(), 3)
	if before_a.size() != 2 or before_b.size() != 3:
		return
	assert_true(CampaignBattle.begin(state, false), "opening the first defense")
	var trial := Day.new()
	var ready := trial.begin(state, db, GEN)
	assert_true(ready, "real C++ admission with a clinic and two depleted wall squads")
	if not ready:
		return
	var separate := _world(state, db)
	var played := false
	var receipt: Dictionary = {}
	for tick in range(1, separate.siege.assault_end + 1):
		if not trial.session.step():
			break
		if tick % 32 and tick != separate.siege.assault_end:
			continue
		# Receipt is unavailable until authoritative terminal time, so it cannot be forged
		# by merely reassembling the owner's diagnostic frame.
		receipt = trial.session._native.call(&"receipt", GEN, tick)
		if not receipt.is_empty():
			played = true
			break
	if not played:
		receipt = trial.session._native.call(&"receipt", GEN, trial.session._tick)
	assert_eq(receipt.get("winner", -1), 0, "day ended with a real native defense victory")
	if receipt.get("winner", -1) != 0:
		return
	var issued := _receipt_seats(receipt)
	_assert_receipt_post(separate, a, before_a, issued)
	_assert_receipt_post(separate, b, before_b, issued)
	assert_true(trial.settle(state, GEN), "commit the genuine native receipt")
	assert_false(trial.settle(state, GEN), "the same receipt is not consumed twice")
	assert_eq(CampaignDeployment.seats_of(_row(state, a)), before_a)
	assert_eq(CampaignDeployment.seats_of(_row(state, b)), before_b)
	assert_eq(_wounds(state, a), PackedInt32Array([2, 2, 2]))
	assert_eq(_wounds(state, b), PackedInt32Array([2, 2, 2]))
	assert_true(state.working("infirmary"), "the player's clinic survives the assault")
	if state.phase != CampaignState.Phase.NIGHT:
		return
	if CampaignBattle.raid_due(state):
		assert_true(CampaignBattle.begin(state, true))
		var raid := _world(state, db)
		for tick in raid.siege.assault_end + 1:
			raid.step()
			if raid.get_winner() >= 0:
				break
		assert_eq(raid.get_winner(), 0, "the actual mandatory raid must end before morning")
		assert_true(CampaignBattle.settle(state, raid))
	assert_true(state.advance(), "normal campaign advance performs dawn recovery")
	assert_eq(state.day, 2)
	assert_eq(_row(state, a).get("fit"), 5)
	assert_eq(_row(state, b).get("fit"), 6)
	assert_eq(_row(state, a).get("wounded"), [])
	assert_eq(_row(state, b).get("wounded"), [])
	var again := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(again != null, "dawn save remains legal")
	if again == null:
		return
	var morning := _world(again, db)
	var held := before_a.duplicate()
	held.append_array(before_b)
	var pair := _primary_pair(held)
	_assert_dawn(morning, a, b, before_a, before_b, pair)
	var blocked := _world(again, db)
	for module in blocked.siege.fortress.ring.pieces:
		if module.index in pair:
			continue
		if blocked.siege.fortress.same_run(blocked.siege.fortress.segment(home), module):
			module.hp = 0
	again.fort = CampaignFort.snapshot(blocked.siege)
	var fallback := _world(again, db)
	var first := _squad(fallback, a)
	var second := _squad(fallback, b)
	assert_true(first != null and second != null)
	if first == null or second == null:
		return
	assert_eq(first.members.size(), 5)
	assert_eq(second.members.size(), 6)
	assert_true(first.wall_section >= 0)
	assert_eq(second.wall_section, -1)
	for member in second.members:
		assert_eq(member.z, 0.0)
		assert_false(member.rampart_slot.is_finite())
	assert_true(REFUSAL in fallback.siege.warning_log)
	assert_empty(fallback.validate())


func _world(state: CampaignState, db: GameDB) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func _row(state: CampaignState, id: int) -> Dictionary:
	for row in state.roster:
		if DataConvert.to_int(row.get("id")) == id:
			return row
	return {}


func _wounds(state: CampaignState, id: int) -> PackedInt32Array:
	var days := PackedInt32Array()
	var wounded: Array = _row(state, id).get("wounded", [])
	for left: Variant in wounded:
		days.append(DataConvert.to_int(left))
	return days


func _squad(world: SimWorld, id: int) -> SimSquad:
	return world.get_squad(DataConvert.to_int(world.supplies.deployment.get(id, -1)))


func _receipt_seats(receipt: Dictionary) -> Dictionary[int, int]:
	var found: Dictionary[int, int] = {}
	var raw := receipt.get("shared_post_seats", PackedInt64Array()) as PackedInt64Array
	for i in range(0, raw.size(), 2):
		assert_false(found.has(raw[i]))
		found[raw[i]] = raw[i + 1]
	return found


func _assert_receipt_post(
	world: SimWorld, id: int, seats: PackedInt32Array, found: Dictionary[int, int]
) -> void:
	var squad := _squad(world, id)
	assert_true(squad != null)
	if squad == null:
		return
	assert_eq(squad.members.size(), seats.size())
	for i in mini(squad.members.size(), seats.size()):
		assert_eq(found.get(squad.members[i].id), seats[i])


func _primary_pair(seats: PackedInt32Array) -> PackedInt32Array:
	var modules := PackedInt32Array()
	for seat in seats:
		var module := RangedWallSlots.module_of(seat)
		if module not in modules:
			modules.append(module)
	assert_eq(modules.size(), 2)
	return modules


func _assert_dawn(
	world: SimWorld,
	a: int,
	b: int,
	before_a: PackedInt32Array,
	before_b: PackedInt32Array,
	pair: PackedInt32Array
) -> void:
	var wall := world.siege.fortress
	var first := _squad(world, a)
	var second := _squad(world, b)
	assert_true(first != null and second != null)
	if first == null or second == null:
		return
	assert_eq(first.members.size(), 5)
	assert_eq(second.members.size(), 6)
	var unique: Dictionary[Vector2, bool] = {}
	var primary := 0
	for squad: SimSquad in [first, second]:
		var before := before_a if squad == first else before_b
		for i in squad.members.size():
			var member: SimUnit = squad.members[i]
			var actual := member.rampart_slot
			assert_true(actual.is_finite() and not unique.has(actual))
			unique[actual] = true
			if i < before.size():
				assert_eq(actual, RangedWallSlots.position(wall, before[i]))
			for module in pair:
				for local in WallPlaces.MODULE_POSITIONS:
					var seat := module * WallPlaces.MODULE_POSITIONS + local
					primary += int(actual == RangedWallSlots.position(wall, seat))
	assert_eq(unique.size(), 11)
	assert_eq(primary, 8)
	assert_empty(world.validate())
