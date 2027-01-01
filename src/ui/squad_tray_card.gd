extends RefCounted
## Card presentation only. Cargo pinning changes the tray view, not the live
## SquadGroupLayout's order or membership. Both commodities use existing art.


static func visual_order(
	order: PackedInt32Array, cargo: Dictionary[int, Dictionary]
) -> PackedInt32Array:
	if cargo.is_empty():
		return order
	var result := PackedInt32Array()
	for id: int in cargo:
		if id in order:
			result.append(id)
	for id: int in order:
		if not cargo.has(id):
			result.append(id)
	return result


static func single(
	button: Button, squad: SimSquad, slot: int, chosen: bool, cargo: Dictionary
) -> void:
	var mode := _status(squad)
	var count := squad.members.size()
	var hp := 0
	var total := 0
	for soldier: SimUnit in squad.members:
		hp += soldier.hp
		total += soldier.max_hp
	var health := roundi(hp * 100.0 / maxi(1, total))
	var badge := str(slot) + " · " if slot > 0 else ""
	var label := "%s%d\n%s" % [badge, count, mode]
	var hint := (
		_t("%s · %s\n%d fighters · %d%% health · %d morale\n%s")
		% [
			UiText.unit(squad.def.id),
			_t(SquadPreset.ROLES[SquadPreset.role(squad.def)]),
			count,
			health,
			squad.resolve,
			mode
		]
	)
	if not cargo.is_empty():
		var gold := str(cargo["kind"]) == "gold"
		var caption := (
			(_t("Gold convoy: %d") if gold else _t("Powder convoy: %d"))
			% DataConvert.to_int(cargo["load"])
		)
		label = caption + "\n" + badge + "%d · %s" % [count, mode]
		hint = caption + "\n" + hint
		var art := StrategicMapLook.icon("treasury" if gold else "powder")
		var icon := art if art != null else UiIcons.unit(squad.def)
		if button.icon != icon:
			button.icon = icon
		if not button.has_meta(&"cargo_card"):
			button.set_meta(&"cargo_card", true)
		if button.accessibility_name != hint:
			button.accessibility_name = hint
	elif button.has_meta(&"cargo_card"):
		button.icon = UiIcons.unit(squad.def)
		button.remove_meta(&"cargo_card")
		button.accessibility_name = ""
	if button.text != label:
		button.text = label
	if button.tooltip_text != hint:
		button.tooltip_text = hint
	button.set_pressed_no_signal(chosen)
	button.self_modulate = Color("ffb3a0") if health < 40 or squad.routed else Color.WHITE


static func _status(squad: SimSquad) -> String:
	if squad.routed:
		return _t("Routed")
	if squad.wall_section >= 0:
		return _t("On wall")
	match squad.order:
		SimSquad.Order.MOVE:
			return _t("Moving")
		SimSquad.Order.ATTACK, SimSquad.Order.ATTACK_MOVE:
			return _t("Attacking")
		SimSquad.Order.RETREAT:
			return _t("Retreating")
	return _t("Fighting") if squad.mode == SimSquad.Mode.ENGAGE else _t("Holding")


static func _t(key: String) -> String:
	return str(TranslationServer.translate(key))
