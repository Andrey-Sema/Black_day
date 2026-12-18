extends SceneTree
## Parse only: does not start a battle or assert native compatibility.


func _initialize() -> void:
	_validate.call_deferred()


func _validate() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Pass an isolated draft catalog path after --.")
		quit(2)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var catalog := StoryCatalog.parse(FileAccess.get_file_as_string(args[0]), db)
	if not catalog.errors.is_empty():
		for line: String in catalog.errors:
			push_error(line)
		quit(1)
		return
	var assault_count := 0
	for id: String in catalog.order:
		if catalog.is_assault(id):
			assault_count += 1
	print(
		(
			"NATIVE_CATALOG_DRAFT_VALID parsed=%d defense=%d assault=%d; no battles run"
			% [catalog.order.size(), catalog.order.size() - assault_count, assault_count]
		)
	)
	quit(0)
