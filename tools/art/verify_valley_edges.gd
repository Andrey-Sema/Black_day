extends SceneTree
## GL Compatibility regression check for wind moving the painted map outside the field. The
## countryside's props and life (herds, smoke) move on purpose and are hidden here.
## godot --path . --rendering-method gl_compatibility -s tools/art/verify_valley_edges.gd

const FRAME := Vector2i(672, 576)


func _initialize() -> void:
	_verify.call_deferred()


func _verify() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var field := BattleSpace.PROJECTION * siege.fortress.bounds
	var viewport := SubViewport.new()
	viewport.size = FRAME
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var ground := StonewatchGround.new()
	viewport.add_child(ground)
	var failed := false
	var half := FRAME.y / 2
	for south: bool in [false, true]:
		var y := field.end.y if south else field.position.y
		var origin := Vector2(field.get_center().x, y - half)
		var view := Rect2(origin, Vector2(FRAME))
		viewport.canvas_transform = Transform2D(0.0, -origin)
		ground.render(view, siege, 520.0, "")
		ground._dressing.hide()
		ground._country.hide()
		var first := await _frame(viewport)
		ground.render(view, siege, 557.0, "")
		var second := await _frame(viewport)
		var top := Rect2i(4, 4, FRAME.x - 8, half - 12)
		var bottom := Rect2i(4, half + 8, FRAME.x - 8, half - 12)
		var outside := bottom if south else top
		var inside := top if south else bottom
		var fixed := _same_region(first, second, outside)
		var moving := not _same_region(first, second, inside)
		if not fixed or not moving:
			failed = true
			push_error(
				(
					"Wind regression: south=%s, static outskirts=%s, live meadow=%s"
					% [south, fixed, moving]
				)
			)
	print("Valley wind: fixed outskirts and live meadow" if not failed else "Valley wind failed")
	quit(1 if failed else 0)


func _frame(viewport: SubViewport) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _same_region(first: Image, second: Image, area: Rect2i) -> bool:
	return first.get_region(area).get_data() == second.get_region(area).get_data()
