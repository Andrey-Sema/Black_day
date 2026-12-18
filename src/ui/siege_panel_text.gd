extends RefCounted
## Translated text for the siege panel; deliberately independent of tile invalidation.


static func format_heading(
	world: SimWorld, siege: SiegeBattle, gate: SiegeSegment, record: int
) -> String:
	var phase := siege.phase
	var gate_state: String = SiegeSegment.GateState.keys()[gate.gate_state()]
	var heading := gate_state.capitalize()
	if phase == SiegeBattle.Phase.NIGHT:
		heading = "Night repairs"
	elif phase == SiegeBattle.Phase.FINISHED:
		heading = "Keep defended" if siege.winner == 0 else "Keep lost"
	var deadline := siege.night_end if phase == SiegeBattle.Phase.NIGHT else siege.assault_end
	var time := (
		ceili(float(maxi(0, deadline - world.tick)) / SimWorld.TICK_RATE)
		if phase != SiegeBattle.Phase.FINISHED
		else 0
	)
	var text := (
		UiText.t("%s   ·   %ds   ·   %d threats")
		% [UiText.t(heading), time, siege.active_engine_count()]
	)
	if world.commander != null and world.commander.endless:
		text = UiText.wave(world.commander, record)
	text += "\n" + UiText.t("Castle %d/%d") % [siege.keep.hp, siege.keep.max_hp]
	if siege.keep.hold_left() > 0:
		text += "   ·   " + UiText.t("enemy at the castle: %d s") % siege.keep.hold_left()
	return text


static func format_section(section: SiegeSegment, tower: SiegeTower, trap: SiegeTrap) -> String:
	var wall_status: String = SiegeSegment.State.keys()[section.state()]
	var text := (
		"%s · %s · %d/%d HP"
		% [section_name(section), UiText.t(wall_status.capitalize()), section.hp, section.max_hp]
	)
	if section.captured:
		text += " · " + UiText.t("captured")
	text += (
		" · "
		+ (
			UiText.t("%s, level %d") % [UiText.t(tower.profile.title), tower.level]
			if tower != null and tower.hp > 0
			else UiText.t("no tower")
		)
	)
	text += (
		" · "
		+ (UiText.t(trap.profile.title) if trap != null and not trap.spent else UiText.t("no trap"))
	)
	return text


static func section_name(segment: SiegeSegment) -> String:
	return UiText.t("Gate %d" if segment.gate else "Section %d") % (segment.index + 1)
