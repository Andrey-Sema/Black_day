extends TestCase
## UI-only preparation layout and numeric display, not a mock native result.
var _panel: StrategicRetinuePanel


func after_each() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
		_panel = null
	await frames(3)


func _choice(panel: StrategicRetinuePanel, id: int, role: int) -> void:
	var control := panel._choices[id]
	control.select(role)
	control.item_selected.emit(role)


func test_preparation_panel_has_bounded_selection_and_explicit_risk_on_phone() -> void:
	_panel = StrategicRetinuePanel.new()
	tree.root.add_child(_panel)
	var rows: Array[Dictionary] = []
	for i in 10:
		rows.append(
			{
				"id": i + 1,
				"kind": "militia",
				"name": "",
				"tier": 1,
				"fit": 5 if i < 9 else 0,
				"wounded": [] if i < 9 else [3, 5],
				"xp": i,
				"training_locked": i == 8
			}
		)
	var offer := {
		"enabled": true,
		"can_prepare": true,
		"roster": rows,
		"deploy_limit": 5,
		"reserve_limit": 3,
		"gold_cap": 100,
		"gold_available": 80,
		"powder_cap": 10,
		"powder_carried": 6,
		"powder_site": 2,
		"pending_plan": {},
		"defaults":
		{
			"deployed": [1, 2, 3, 4, 5],
			"reserve": [6, 7, 8],
			"gold": 70,
			"powder": 6,
			"source": "carried"
		}
	}
	var submitted: Array[Array] = []
	_panel.requested.connect(
		func(
			deploy: PackedInt32Array,
			reserve: PackedInt32Array,
			gold: int,
			powder: int,
			source: String
		) -> void:
			submitted.append([deploy, reserve, gold, powder, source])
	)
	_panel.offer(offer)
	for extent: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(704, 344)]:
		_panel.position = Vector2(20, 16)
		_panel.size = extent
		await frames(4)
		assert_true(Rect2(_panel.position, extent).encloses(_panel._confirm.get_global_rect()))
		assert_true(Rect2(_panel.position, extent).encloses(_panel._back.get_global_rect()))
	assert_true(_panel._choices[9].is_item_disabled(StrategicRetinuePanel.DEPLOY))
	assert_true(_panel._choices[10].is_item_disabled(StrategicRetinuePanel.DEPLOY))
	assert_false(_panel._confirm.disabled)
	_choice(_panel, 6, StrategicRetinuePanel.DEPLOY)
	assert_true(_panel._confirm.disabled, "six deployed squads are not accepted")
	_choice(_panel, 1, StrategicRetinuePanel.UNASSIGNED)
	assert_false(_panel._confirm.disabled)
	_panel._source.select(1)
	_panel._source.item_selected.emit(1)
	assert_eq(_panel._powder.max_value, 2.0)
	assert_eq(_panel._powder.value, 2.0, "changing source never risks a larger stock")
	_panel._gold.value = 61
	_panel._powder.value = 1
	assert_true(_panel._risk.text.contains("61"))
	assert_true(_panel._limits.text.contains("5 / 5"))
	# Native touch-to-mouse path at the narrow layout, not a direct method call.
	var center := tree.root.get_final_transform() * _panel._confirm.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = center
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await frames(2)
	assert_eq(submitted.size(), 1)
	assert_eq(
		submitted[0], [PackedInt32Array([2, 3, 4, 5, 6]), PackedInt32Array([7, 8]), 61, 1, "site"]
	)
