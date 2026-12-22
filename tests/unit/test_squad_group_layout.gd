extends TestCase
## UI grouping is bounded and is decoded without treating individual squads as a limit.


func test_ten_controls_and_more_than_ten_squads() -> void:
	var layout := SquadGroupLayout.new()
	var ids := PackedInt32Array()
	for id in range(1, 19):
		ids.append(id)
	layout.remember(ids)
	assert_eq(layout.order.size(), 18)
	for slot in range(1, 11):
		layout.move(slot, slot)
	assert_eq(layout.groups.size(), 10)
	assert_false(layout.combine(17, 18))
	assert_true(layout.combine(17, 1))
	assert_eq(layout.members(1), PackedInt32Array([1, 17]))
	layout.move(17, 2)
	assert_eq(layout.members(1), PackedInt32Array([1]))
	assert_eq(layout.members(2), PackedInt32Array([2, 17]))
	assert_eq(SquadGroupLayout.read(layout.to_dict()).to_dict(), layout.to_dict())


func test_campaign_projection_preserves_absent_roster_squad_and_filters_battle_ids() -> void:
	var saved := SquadGroupLayout.new()
	saved.set_group(8, PackedInt32Array([10, 20]))
	saved.remember(PackedInt32Array([10, 20]))
	var deployment: Dictionary[int, int] = {10: 1, 30: 4}
	var live := saved.translated(deployment)
	assert_eq(live.members(8), PackedInt32Array([1]))
	live.move(1, 0)
	live.move(4, 8)
	live.move(78, 8)  # one-off troop without a campaign roster ID
	saved.absorb_live(live, deployment)
	assert_eq(saved.members(8), PackedInt32Array([20, 30]))
	var next_dawn: Dictionary[int, int] = {20: 7, 30: 9}
	assert_eq(saved.translated(next_dawn).members(8), PackedInt32Array([7, 9]))


func test_signed_story_profile_roundtrips_formation_metadata() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.group_layout.set_group(10, PackedInt32Array([4, 12, 99]))
	profile.group_layout.remember(PackedInt32Array([12, 99, 4]))
	var copy := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(copy != null)
	if copy != null:
		assert_eq(copy.group_layout.to_dict(), profile.group_layout.to_dict())
