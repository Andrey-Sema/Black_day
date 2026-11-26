class_name UiText
extends RefCounted


static func t(key: String) -> String:
	return str(TranslationServer.translate(StringName(key)))


static func unit(id: StringName) -> String:
	var key := "unit." + String(id)
	var result := t(key)
	return String(id).capitalize() if result == key else result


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


static func wave(director: AssaultDirector, record: int = 0) -> String:
	if director.endless:
		if record > 0:
			return t("Endless siege · Wave %d · Record %d") % [director.waves, record]
		return t("Endless siege · Wave %d") % director.waves
	if director.raid:
		return t("Raid • one wave · %d enemy gold") % director.budget
	return (
		t("Waves %d/%d · %d enemy gold available")
		% [director.waves, director.wave_count, director.budget - director.spent]
	)


static func front_label(front: Battlefront) -> String:
	var goal := {
		"hold": t("Hold the keep"),
		"evacuate": t("Evacuate %d refugees") % front.front_rules.evacuate_required,
		"sortie": t("Destroy the siege camp"),
		"gates": t("Keep one of the two gates standing"),
		"boss": t("Defeat the enemy commander"),
	}
	var parts: PackedStringArray = [
		t(str(front.faction["name"])), t(front.weather.capitalize()), str(goal[front.objective])
	]
	var doctrine := FactionDoctrine.trait_name(front.faction_id)
	if not doctrine.is_empty():
		parts.append(t(doctrine))
	return " · ".join(parts)


## The latest siege notice, translated: the template and every text argument.
static func notice(siege: SiegeBattle) -> String:
	if siege.notices.is_empty():
		return ""
	var entry: Array = siege.notices.back()
	var template := str(entry[0])
	var args: Array = entry[1]
	var shown: Array = []
	for value: Variant in args:
		shown.append(t(value as String) if value is String else value)
	return t(template) % shown if not shown.is_empty() else t(template)


## Why a battle ended, for the result banner ([param outcome] as in BattleResult).
static func outcome(world: SimWorld, result: int, campaign: bool) -> String:
	if world.commander != null and world.commander.endless:
		return t("Waves held: %d") % maxi(0, world.commander.waves - 1)
	if campaign:
		return t("The enemy broke into the keep. Retry the day from its morning or open the map.")
	if world.siege == null:
		return t("The enemy army is broken.") if result > 0 else t("Your army is broken.")
	if world.attacker_controlled:
		return t("The keep is taken.") if result > 0 else t("The assault failed.")
	if result > 0:
		return t("The assault is repelled.")
	return t("The enemy reached the keep.") if result < 0 else ""
