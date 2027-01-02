class_name UiText
extends RefCounted

const UNKNOWN_PURSE: String = "?????"

## Templates with placeholders of the current locale, longest first: [RegEx, template].
static var _templates: Array[Array] = []
static var _templates_locale: String = ""
## Formatted texts already translated (the panels ask every frame).
static var _formatted: Dictionary[String, String] = {}


## Translates [param key]. A text the simulation already formatted ("Hired 2 squads, as
## yesterday.") has no entry of its own: it is matched against the templates ("Hired %d
## squads, as yesterday.") and the translated template is filled with the same values.
static func t(key: String) -> String:
	var direct := str(TranslationServer.translate(StringName(key)))
	if direct != key or key.is_empty() or TranslationServer.get_locale().begins_with("en"):
		return direct
	_load_templates()
	if _formatted.has(key):
		return _formatted[key]
	_formatted[key] = key  # a value that matches its own template stays as it is
	var result := key
	for entry in _templates:
		var found := (entry[0] as RegEx).search(key)
		if found != null:
			result = _fill(str(entry[1]), found)
			break
	_formatted[key] = result
	return result


static func _fill(template: String, found: RegExMatch) -> String:
	var values: Array = []
	var kinds := _placeholders(template)
	for i in kinds.size():
		var value := found.get_string(i + 1)
		if kinds[i] in ["d", "i"]:
			values.append(value.to_int())
		elif kinds[i] == "f":
			values.append(value.to_float())
		else:
			values.append(t(value))
	var translated := str(TranslationServer.translate(StringName(template)))
	var own := _placeholders(translated)
	if own.size() != values.size() or translated.count("%") != own.size() or own != kinds:
		return template % values
	return translated % values


## The conversion letters of [param template]'s placeholders, in order ("%d of %s" -> d, s).
static func _placeholders(template: String) -> PackedStringArray:
	var kinds := PackedStringArray()
	var pattern := RegEx.create_from_string("%[-+ 0#]*[0-9]*(?:\\.[0-9]+)?([dsfi%])")
	for found in pattern.search_all(template):
		if found.get_string(1) != "%":
			kinds.append(found.get_string(1))
	return kinds


static func _load_templates() -> void:
	var locale := TranslationServer.get_locale()
	if locale == _templates_locale:
		return
	_templates_locale = locale
	_templates.clear()
	_formatted.clear()
	var translation := TranslationServer.get_translation_object(locale)
	if translation == null:
		return
	var keys: Array[String] = []
	for key in translation.get_message_list():
		var kinds := _placeholders(key)
		# Every % must start a placeholder, and there must be words to recognise it by.
		var words := RegEx.create_from_string("[A-Za-z]{2,}").search(key) != null
		if not kinds.is_empty() and key.count("%") == kinds.size() and words:
			keys.append(key)
	keys.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	for key in keys:
		var pattern := _pattern(key)
		if pattern != null:
			_templates.append([pattern, key])


## A regular expression that matches [param template] filled with any values.
static func _pattern(template: String) -> RegEx:
	var placeholder := RegEx.create_from_string("%[-+ 0#]*[0-9]*(?:\\.[0-9]+)?([dsfi%])")
	var source := "^"
	var at := 0
	for found in placeholder.search_all(template):
		source += _escape(template.substr(at, found.get_start() - at))
		match found.get_string(1):
			"d", "i":
				source += "([-+]?\\d+)"
			"f":
				source += "([-+]?[\\d.]+)"
			"s":
				source += "(.+?)"
			_:
				source += "%"
		at = found.get_end()
	source += _escape(template.substr(at)) + "$"
	var result := RegEx.create_from_string(source)
	return result if result.is_valid() else null


static func _escape(text: String) -> String:
	var escaped := ""
	for character in text:
		escaped += ("\\" + character) if "\\.^$|?*+()[]{}".contains(character) else character
	return escaped


static func unit(id: StringName) -> String:
	var key := "unit." + String(id)
	var result := t(key)
	var fallback := "General" if id == &"captain" else String(id).capitalize()
	return fallback if result == key else result


static func roster_row(db: GameDB, row: Dictionary) -> String:
	var kind := unit(StringName(str(row["kind"])))
	if row.has("name"):
		var grade := HeroProgress.level(DataConvert.to_int(row.get("xp")), db.rules.progress)
		kind = "%s · %s · V%d" % [row["name"], kind, mini(3, grade - 1)]
	var fit := DataConvert.to_int(row["fit"])
	var wounded: Array = row["wounded"]
	var label := t("%s · %d fit, %d wounded") % [kind, fit, wounded.size()]
	if str(row["kind"]) == "captain" and fit == 0 and not wounded.is_empty():
		label = t("%s · resting until dawn") % kind
	var def := db.get_unit(StringName(str(row["kind"])))
	if def.has_tag(&"hero"):
		var rank := HeroProgress.level(DataConvert.to_int(row.get("xp")), db.rules.progress)
		label += (
			" · L%d %s" % [rank, t(HeroProgress.GEAR_NAMES[DataConvert.to_int(row.get("gear"))])]
		)
	if row.has(Settlement.DRILL):
		label += " · " + t(str(row[Settlement.DRILL]).capitalize())
	return label


## One line about a unit for hire buttons: tier, health, damage, reach, speed, squad size.
static func unit_summary(def: UnitDef) -> String:
	return (
		t("Tier %d · %d HP · damage %d · reach %.0f · speed %.0f · %d soldiers")
		% [def.tier, def.max_hp, def.damage, def.attack_range, def.speed, def.squad_size]
	)


static func mission(id: String, fallback: String) -> String:
	var key := "mission." + id
	var result := t(key)
	return fallback if result == key else result


## [param gift] is gold already promised to the enemy but not in his purse yet (test mode).
static func wave(director: AssaultDirector, record: int = 0, gift: int = 0) -> String:
	if director.endless:
		if record > 0:
			return t("Endless siege · Wave %d · Record %d") % [director.waves, record]
		return t("Endless siege · Wave %d") % director.waves
	if director.raid:
		return t("Raid • one wave · %d enemy gold") % (director.budget + gift)
	if director.purse_hidden:
		return (
			t("Waves %d/%d · the enemy's gold: %s")
			% [director.waves, director.wave_count, UNKNOWN_PURSE]
		)
	return (
		t("Waves %d/%d · %d enemy gold available")
		% [director.waves, director.wave_count, director.budget - director.spent + gift]
	)


## Exact authored armies carry a verified paid-arrival ledger, not the director's
## nominal one-coin setup purse or the test mode's ordinary wave gifts.
static func battle_wave(world: SimWorld, gift: int = 0) -> String:
	var script := world.siege.scripted if world.siege != null else null
	if script == null or script.exact_plan.is_empty():
		return wave(world.commander, 0, gift + ScriptText.gold(world))
	if world.commander.purse_hidden:
		return t("Enemy army's gold: %s") % UNKNOWN_PURSE
	return (
		t("Enemy army: %d gold planned · %d gold spent on arrivals")
		% [script.gold, script.plan_paid]
	)


static func front_label(front: Battlefront) -> String:
	var goal := {
		"hold": t("Hold the keep"),
		"evacuate": t("Evacuate %d refugees") % front.front_rules.evacuate_required,
		"sortie": t("Destroy the siege camp"),
		"gates": t("Keep one of the two gates standing"),
		"boss": t("Defeat the enemy commander"),
		"well": t("Keep the enemy away from the well"),
		"commander": t("Slay the enemy commander: his army flees when he falls"),
	}
	var parts: PackedStringArray = [
		t(str(front.faction["name"])), t(front.weather.capitalize()), str(goal[front.objective])
	]
	var fortress := {"hill": "Castle on a hill", "river": "River fort", "double": "Double wall"}
	if fortress.has(front.layout):
		parts.append(t(str(fortress[front.layout])))
	var doctrine := FactionDoctrine.trait_name(front.faction_id)
	if not doctrine.is_empty():
		parts.append(t(doctrine))
	return " · ".join(parts)


## The part of the wall [param index] belongs to, as a title.
static func place(wall: SiegeFortress, index: int) -> String:
	var words := t(WallNames.of(wall, index))
	return words.left(1).to_upper() + words.substr(1)


## The latest siege notice, translated: the template and every text argument.
static func notice(siege: SiegeBattle) -> String:
	if siege.notices.is_empty():
		return ""
	return format_notice(siege.notices.back() as Array)


static func format_notice(entry: Array) -> String:
	var template := str(entry[0])
	var args: Array = entry[1]
	var shown: Array = []
	for value: Variant in args:
		shown.append(t(value as String) if value is String else value)
	return t(template) % shown if not shown.is_empty() else t(template)


## Why a battle ended, for the result banner ([param outcome] as in BattleResult).
static func outcome(world: SimWorld, result: int, campaign: bool) -> String:
	if result < 0 and world.player_captain_fell:
		return t("The General has fallen")
	if world.commander != null and world.commander.endless:
		return t("Waves held: %d") % maxi(0, world.commander.waves - 1)
	if campaign and world.assault_player != null:
		if result > 0:
			return t("Enemy keep taken. Open the map to march on.")
		if world.assault_player.director != null:
			return t(ExpeditionFront.LAST)
		return t("The assault failed. Retry from the morning or open the map.")
	if campaign and result > 0:
		return t("The keep held to the last day. Open the map to march on to the next battle.")
	if campaign:
		return t("The enemy broke into the keep. Retry the day from its morning or open the map.")
	if world.siege == null:
		return t("The enemy army is broken.") if result > 0 else t("Your army is broken.")
	if world.attacker_controlled:
		return t("The keep is taken.") if result > 0 else t("The assault failed.")
	if result > 0:
		return t("The assault is repelled.")
	return t("The enemy reached the keep.") if result < 0 else ""


static func campaign_stocks(state: CampaignState, powder: int) -> String:
	var reserved := int(not state.story_assault and state.building_count("castle") > 0)
	var stocks := (
		t("%d powder  ·  %d crystals  ·  %d/%d squads")
		% [powder, state.mana, state.roster.size() + reserved, state.squad_cap() + reserved]
	)
	return stocks if state.story_assault else stocks + "  ·  " + t("%d metal") % state.metal


static func campaign_gold(state: CampaignState, world: SimWorld, fighting: bool) -> int:
	if fighting and world.assault_player != null:
		return world.assault_player.gold_left()
	var extra := 0
	if fighting:
		extra = world.supplies.found_gold
		if world.siege != null and world.siege.castle_events != null:
			extra += world.siege.castle_events.corruption_gold
	return state.gold + extra


static func campaign_dawn_visible(state: CampaignState) -> bool:
	return (
		not state.story_assault
		and state.day < state.duration
		and state.phase != CampaignState.Phase.VICTORY
	)


static func campaign_dawn(state: CampaignState) -> String:
	var forecast := DawnForecast.line(state)
	return t(str(forecast[0])) % forecast[1]


## The campaign panel's wave line: the wave, the front's goal, the tenements' rent so far.
static func campaign_preview(
	state: CampaignState, world: SimWorld, fighting: bool, gift: int = 0
) -> String:
	var preview := _campaign_preview(state, world, fighting, gift)
	return preview if world.opening == null else preview + "\n" + opening_operation(world)


static func _campaign_preview(
	state: CampaignState, world: SimWorld, fighting: bool, gift: int
) -> String:
	if world.assault_player != null:
		var objective := t("Objective: take the enemy keep")
		if not fighting:
			if world.assault_player.director != null:
				return (
					objective
					+ "\n"
					+ (
						t("Keep %d/%d HP · %d assaults left")
						% [
							world.siege.keep.hp,
							world.siege.keep.max_hp,
							state.duration - state.day + 1
						]
					)
				)
			return objective + "\n" + t("Hire your army and set up the camp before starting.")
		var remaining := world.siege.assault_end - world.tick
		var seconds := maxi(0, ceili(float(remaining) / SimWorld.TICK_RATE))
		var keep := world.siege.keep
		return (
			objective
			+ "\n"
			+ (
				t("Enemy keep: %d/%d HP · %d:%02d left")
				% [keep.hp, keep.max_hp, seconds / 60, seconds % 60]
			)
		)
	var text := battle_wave(world, gift)
	if world.front != null:
		text += "\n" + front_label(world.front)
	if fighting and state.building_count("tenement") > 0:
		var rent := CampaignBattle.rent(state, world.supplies.kills, world.siege_tuning)
		text += "\n" + t("Projected rent: +%d gold") % rent
	if not fighting:
		var plan := SideText.plan(world)
		if not plan.is_empty():
			text += "\n" + plan
	return text


## The campaign panel's notice: [param said], or the day's summary, line by line translated.
static func campaign_notice(state: CampaignState, said: String) -> String:
	var shown := said if not said.is_empty() else state.summary
	if said == "Day saved." and not state.summary.is_empty():
		shown += "\n" + state.summary
	var lines: PackedStringArray = []
	for line in shown.split("\n"):
		lines.append(t(line))
	if state.phase == CampaignState.Phase.MORNING and SceneCalendar.quiet(state):
		lines.append(t("Days before the enemy returns: %d") % SceneCalendar.days_left(state))
	if SceneCalendar.warns_hunger(state):
		lines.append(
			(
				t("No working market: tomorrow the garrison goes hungry (-%d%%). Build one today.")
				% TownLife.rules_of(state).hunger_percent
			)
		)
	return "\n".join(lines)


## The button that ends the morning's preparations.
static func morning_step(state: CampaignState) -> String:
	if SceneCalendar.quiet(state):
		return "End the day"
	return "Launch the assault" if state.story_assault else "Start assault"


static func opening_operation(world: SimWorld) -> String:
	var task := world.opening
	match task.kind:
		"reserve":
			if task.complete:
				return UiText.t("Reserve secured")
			return UiText.t("Keep a squad in the reserve circle")
		"escort":
			if task.complete:
				return UiText.t("Convoy safe")
			if world.siege.scripted != null:
				return UiText.t("Bring the caravan through the open gate")
			if task.blocked:
				return UiText.t("Optional: clear enemies around the convoy")
			return UiText.t("Optional: escort the convoy through the open gate")
		"relief":
			if task.complete:
				return UiText.t("Enemy relief has arrived")
			var seconds := ceili(float(maxi(0, task.deadline - world.tick)) / SimWorld.TICK_RATE)
			return UiText.t("Enemy relief in %d s") % seconds
	return ""


## The line above the field: the sides, the pause, the winner, with [param debug] the numbers.
static func heading(
	title: String,
	world: SimWorld,
	ticker: FixedTicker,
	queued: int,
	tick_usec: int,
	debug: bool,
	fighting: bool = true
) -> String:
	var text := (
		t("BLACK DAY · %s   blue %d  vs  red %d")
		% [t(title), world.alive_count(0), world.alive_count(1)]
	)
	if ticker.paused and fighting:  # the preparations have no clock to stop
		text += (t("   [PAUSE]") if queued == 0 else t("   [PAUSE · %d orders ready]") % queued)
	var winner := world.get_winner()
	if winner != SimWorld.NO_WINNER:
		text += (
			t("   %s · restart [%s]")
			% [
				t("DRAW") if winner == SimWorld.DRAW else t("WINNER: team %d") % winner,
				InputConfig.shortcut(&"restart_battle")
			]
		)
	var goal := ScriptText.goal(world)
	if not goal.is_empty() and winner == SimWorld.NO_WINNER:
		text += "\n" + goal
	if debug:
		text += (
			"\ntick %d  x%.0f  sim %.2f ms/tick  fps %d  seed %d  squads %d  arrows %d"
			% [
				world.tick,
				ticker.time_scale,
				tick_usec / 1000.0,
				Engine.get_frames_per_second(),
				world.rng_seed,
				world.squads.size(),
				world.projectiles.active.size()
			]
		)
		text += "\n" + t(SimRoute.owner_label(world))
	return text
