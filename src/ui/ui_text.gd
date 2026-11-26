class_name UiText
extends RefCounted


static func t(key: String) -> String:
	return str(TranslationServer.translate(StringName(key)))


static func unit(id: StringName) -> String:
	var key := "unit." + String(id)
	var result := t(key)
	return String(id).capitalize() if result == key else result


static func mission(id: String, fallback: String) -> String:
	var key := "mission." + id
	var result := t(key)
	return fallback if result == key else result


static func wave(director: AssaultDirector) -> String:
	if director.endless:
		return t("Endless siege · Wave %d") % director.waves
	if director.raid:
		return t("Raid • one wave · %d enemy gold") % director.budget
	return (
		t("Waves %d/%d · %d enemy gold available")
		% [director.waves, director.wave_count, director.budget - director.spent]
	)


static func front_label(front: Battlefront) -> String:
	var goal := {
		"hold": "Hold the keep",
		"evacuate": "Evacuate 5 refugees",
		"sortie": "Destroy the siege camp",
		"gates": "Keep one of the two gates standing",
		"boss": "Defeat the enemy commander",
	}
	return " · ".join(
		[
			t(str(front.faction["name"])),
			t(front.weather.capitalize()),
			t(str(goal[front.objective]))
		]
	)
