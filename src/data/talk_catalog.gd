class_name TalkCatalog
extends RefCounted
## Battle chatter data (data/talk.json, 0.15.0): speech profiles (who speaks how), their lines
## by situation and tone, and multi-step conversations. Text is the English msgid; the Russian
## lives in data/i18n/ru.po. Validated on load: unknown situations, units or profiles, empty
## or duplicate lines and profiles with fewer than MIN_LINES lines are errors.

enum Tone { SERIOUS, HUMOR, META, AWARE }
enum Mood { ANY, LOW, HIGH }
## When a line fits (its "when" in talk.json): always, only while the squad advances (not
## holding a position, the wall or the keep), only while it holds, or only when what it
## speaks of happened on its left or right (BattleTalk.Note.side).
enum When { ANY, ADVANCING, HOLDING, LEFT, RIGHT }

const PATH: String = "res://data/talk.json"
## Situations a line can answer (BattleTalk raises them from the battle).
const SITUATIONS: Array[StringName] = [
	&"waiting",
	&"approach",
	&"outnumber",
	&"outnumbered",
	&"dread",
	&"success",
	&"failure",
	&"losses",
	&"ally_down",
	&"leader_down",
	&"wounded",
	&"breach",
	&"bombard",
	&"engines",
	&"big_kill",
	&"retreat",
	&"panic",
	&"rally",
	&"reinforce",
	&"surrounded",
	&"no_ammo",
	&"idle",
	&"order",
	&"maneuver",
	&"victory",
	&"defeat",
]
## Stages of self-awareness lines (profiles named aware_*).
const AWARE_SITUATIONS: Array[StringName] = [&"doubt", &"realize", &"brave", &"dread", &"calm"]
const MIN_LINES: int = 12
const MAX_TEXT: int = 110

const TONE_NAMES: Dictionary[String, Tone] = {
	"serious": Tone.SERIOUS, "humor": Tone.HUMOR, "meta": Tone.META, "aware": Tone.AWARE
}
const MOOD_NAMES: Dictionary[String, Mood] = {"low": Mood.LOW, "high": Mood.HIGH}
const WHEN_NAMES: Dictionary[String, When] = {
	"advancing": When.ADVANCING, "holding": When.HOLDING, "left": When.LEFT, "right": When.RIGHT
}
## How a profile takes an enemy's taunt: it frightens, it provokes (heart instead), or nothing.
const TAUNT_TAKES: Array[StringName] = [&"fear", &"provoked", &"immune"]
const EFFECTS: Array[StringName] = [&"", &"cheer", &"steady", &"fear", &"taunt"]


class Line:
	extends RefCounted
	var text: String
	var tone: Tone = Tone.SERIOUS
	var mood: Mood = Mood.ANY
	var when: When = When.ANY


class Profile:
	extends RefCounted
	var id: StringName
	## Share of a taunt's or a panic's shock this profile feels (militia more, veterans less).
	var susceptible: float = 1.0
	var takes_taunt: StringName = &"fear"
	## Officers, heroes and captains: their words in a crisis steady the squads around them.
	var authority: bool = false
	## Brutes, raiders, the undead and proud knights: seeing the enemy, they taunt him.
	var taunts: bool = false
	## Lines of a missing situation come from this profile.
	var fallback: StringName = &""
	## Profile of this profile's self-awareness lines.
	var aware: StringName = &""
	var lines: Dictionary[StringName, Array] = {}  ## situation -> Array[Line]


class Step:
	extends RefCounted
	## opener: the squad that began; reply / third: another squad that joins.
	var by: StringName = &"reply"
	## Who may join: an ally of the opener, an enemy, or anyone.
	var side: StringName = &"ally"
	var profiles: Array[StringName] = []
	var text: String
	var effect: StringName = &""


class Talk:
	extends RefCounted
	var id: StringName
	var situation: StringName
	var openers: Array[StringName] = []
	var steps: Array[Step] = []
	## Awareness talks start only from an aware squad.
	var aware: bool = false
	## A talk the stats remember (the hidden achievement of the veterans' talk).
	var mark: StringName = &""


var profiles: Dictionary[StringName, Profile] = {}
var unit_profile: Dictionary[StringName, StringName] = {}
var talks: Dictionary[StringName, Array] = {}  ## situation -> Array[Talk]
## Optional view-only replacement keyed by a canonical (unfiltered) line.
var rough: Dictionary[String, String] = {}
var veteran_profile: StringName = &""
var errors: PackedStringArray = []


static func load_default(db: GameDB) -> TalkCatalog:
	return parse(FileAccess.get_file_as_string(PATH), db)


static func parse(text: String, db: GameDB) -> TalkCatalog:
	var catalog := TalkCatalog.new()
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		catalog.errors.append("talk: expected a JSON object")
		return catalog
	var root: Dictionary = raw
	catalog._read_profiles(root, db)
	catalog._read_lines(root)
	catalog._read_talks(root)
	catalog._read_rough(root)
	catalog.veteran_profile = StringName(str(root.get("veteran_profile", "")))
	if not catalog.profiles.has(catalog.veteran_profile):
		catalog.errors.append("talk: veteran_profile is not a profile")
	catalog._check(db)
	return catalog


## The profile a squad of [param def] speaks with.
func profile_of(def: UnitDef) -> Profile:
	return profiles.get(unit_profile.get(def.id, &""))


## Lines of [param profile] for [param situation], falling back along the profile's fallback.
func lines_for(profile: Profile, situation: StringName) -> Array:
	var current := profile
	for hop in 3:
		if current == null:
			return []
		var found: Array = current.lines.get(situation, [])
		if not found.is_empty():
			return found
		current = profiles.get(current.fallback)
	return []


## Every line text in the catalog (for the translation check).
func all_texts() -> PackedStringArray:
	var texts := _base_texts()
	texts.append_array(PackedStringArray(rough.values()))
	return texts


func _base_texts() -> PackedStringArray:
	var texts: PackedStringArray = []
	for profile: Profile in profiles.values():
		for situation: StringName in profile.lines:
			for line: Line in profile.lines[situation]:
				texts.append(line.text)
	for situation: StringName in talks:
		for talk: Talk in talks[situation]:
			for step in talk.steps:
				texts.append(step.text)
	return texts


func _read_rough(root: Dictionary) -> void:
	if not root.has("rough"):
		return
	var raw: Variant = root["rough"]
	if not raw is Dictionary:
		errors.append("talk: rough alternatives must be an object")
		return
	var known: Dictionary[String, bool] = {}
	for text in _base_texts():
		known[text] = true
	var replacements: Dictionary[String, bool] = {}
	var alternatives: Dictionary = raw
	for key: Variant in alternatives:
		var line := str(key)
		var entry: Variant = alternatives[key]
		if not known.has(line):
			errors.append("talk: rough alternative has no base line: %s" % line)
			continue
		var alt := entry as String if entry is String else ""
		if (
			alt.strip_edges().is_empty()
			or alt.length() > MAX_TEXT
			or known.has(alt)
			or replacements.has(alt)
		):
			errors.append("talk: rough alternative is empty, too long or duplicated: %s" % line)
			continue
		replacements[alt] = true
		rough[line] = alt


func _read_profiles(root: Dictionary, db: GameDB) -> void:
	var raw: Variant = root.get("profiles")
	if not raw is Dictionary:
		errors.append("talk: missing profiles")
		return
	for key: Variant in raw as Dictionary:
		var row: Variant = (raw as Dictionary)[key]
		if not row is Dictionary:
			errors.append("talk: profile %s must be an object" % key)
			continue
		var data: Dictionary = row
		var profile := Profile.new()
		profile.id = StringName(str(key))
		profile.susceptible = clampf(DataConvert.to_float(data.get("susceptible", 1.0)), 0.0, 3.0)
		profile.takes_taunt = StringName(str(data.get("taunt", "fear")))
		if profile.takes_taunt not in TAUNT_TAKES:
			errors.append("talk: profile %s has an unknown taunt reaction" % key)
		profile.authority = DataConvert.to_bool(data.get("authority", false))
		profile.taunts = DataConvert.to_bool(data.get("taunts", false))
		profile.fallback = StringName(str(data.get("fallback", "")))
		profile.aware = StringName(str(data.get("aware", "")))
		profiles[profile.id] = profile
		var units: Variant = data.get("units", [])
		for unit: Variant in units as Array if units is Array else []:
			var id := StringName(str(unit))
			if not db.has_unit(id):
				errors.append("talk: profile %s names unknown unit %s" % [key, unit])
			elif unit_profile.has(id):
				errors.append("talk: unit %s has two profiles" % unit)
			else:
				unit_profile[id] = profile.id


func _read_lines(root: Dictionary) -> void:
	var raw: Variant = root.get("lines")
	if not raw is Dictionary:
		errors.append("talk: missing lines")
		return
	for key: Variant in raw as Dictionary:
		var profile: Profile = profiles.get(StringName(str(key)))
		if profile == null:
			errors.append("talk: lines for unknown profile %s" % key)
			continue
		var by_situation: Variant = (raw as Dictionary)[key]
		if not by_situation is Dictionary:
			errors.append("talk: lines of %s must be an object" % key)
			continue
		var aware := String(profile.id).begins_with("aware_")
		for situation_key: Variant in by_situation as Dictionary:
			var situation := StringName(str(situation_key))
			var known := AWARE_SITUATIONS if aware else SITUATIONS
			if situation not in known:
				errors.append("talk: %s has unknown situation %s" % [key, situation_key])
				continue
			var parsed: Array[Line] = []
			var list: Variant = (by_situation as Dictionary)[situation_key]
			for entry: Variant in list as Array if list is Array else []:
				var line := _line(entry, "%s.%s" % [key, situation_key])
				if line != null:
					parsed.append(line)
			profile.lines[situation] = parsed


func _line(entry: Variant, path: String) -> Line:
	var line := Line.new()
	if entry is String:
		line.text = entry
	elif entry is Dictionary:
		var data: Dictionary = entry
		line.text = str(data.get("t", ""))
		var tone := str(data.get("tone", "serious"))
		var mood := str(data.get("mood", ""))
		var when := str(data.get("when", ""))
		if not TONE_NAMES.has(tone) or (mood != "" and not MOOD_NAMES.has(mood)):
			errors.append("talk: %s has an unknown tone or mood" % path)
			return null
		if when != "" and not WHEN_NAMES.has(when):
			errors.append("talk: %s has an unknown when" % path)
			return null
		line.tone = TONE_NAMES[tone]
		line.mood = MOOD_NAMES.get(mood, Mood.ANY)
		line.when = WHEN_NAMES.get(when, When.ANY)
	if line.text.strip_edges().is_empty() or line.text.length() > MAX_TEXT:
		errors.append("talk: %s has an empty or too long line" % path)
		return null
	return line


func _read_talks(root: Dictionary) -> void:
	var raw: Variant = root.get("talks", [])
	for entry: Variant in raw as Array if raw is Array else []:
		if not entry is Dictionary:
			errors.append("talk: a conversation must be an object")
			continue
		var data: Dictionary = entry
		var talk := Talk.new()
		talk.id = StringName(str(data.get("id", "")))
		talk.situation = StringName(str(data.get("situation", "")))
		talk.aware = DataConvert.to_bool(data.get("aware", false))
		talk.mark = StringName(str(data.get("mark", "")))
		for opener: Variant in data.get("openers", []) as Array:
			talk.openers.append(StringName(str(opener)))
		for raw_step: Variant in data.get("steps", []) as Array:
			if not raw_step is Dictionary:
				continue
			var step_data: Dictionary = raw_step
			var step := Step.new()
			step.by = StringName(str(step_data.get("by", "reply")))
			step.side = StringName(str(step_data.get("side", "ally")))
			step.text = str(step_data.get("t", ""))
			step.effect = StringName(str(step_data.get("effect", "")))
			for profile: Variant in step_data.get("profiles", []) as Array:
				step.profiles.append(StringName(str(profile)))
			talk.steps.append(step)
		if _valid_talk(talk):
			if not talks.has(talk.situation):
				talks[talk.situation] = []
			talks[talk.situation].append(talk)


func _valid_talk(talk: Talk) -> bool:
	var problem := ""
	if talk.id == &"" or talk.situation not in SITUATIONS or talk.openers.is_empty():
		problem = "needs an id, a known situation and openers"
	elif talk.steps.size() < 2 or talk.steps[0].by != &"opener":
		problem = "needs two steps or more, the first by the opener"
	for profile in talk.openers:
		if not profiles.has(profile):
			problem = "unknown opener %s" % profile
	for step in talk.steps:
		if (
			step.by not in [&"opener", &"reply", &"third"]
			or step.side not in [&"ally", &"enemy", &"any"]
		):
			problem = "a step has an unknown speaker or side"
		if step.effect not in EFFECTS or step.text.is_empty() or step.text.length() > MAX_TEXT:
			problem = "a step has an unknown effect or a bad line"
		for profile in step.profiles:
			if not profiles.has(profile):
				problem = "a step names unknown profile %s" % profile
	if problem != "":
		errors.append("talk: conversation %s: %s" % [talk.id, problem])
	return problem == ""


func _check(db: GameDB) -> void:
	for id: StringName in db.units:
		if not unit_profile.has(id):
			errors.append("talk: unit %s has no speech profile" % id)
	for profile: Profile in profiles.values():
		if profile.fallback != &"" and not profiles.has(profile.fallback):
			errors.append("talk: %s falls back to unknown profile" % profile.id)
		if profile.aware != &"" and not profiles.has(profile.aware):
			errors.append("talk: %s has an unknown awareness profile" % profile.id)
		var count := 0
		var seen: Dictionary[String, bool] = {}
		for situation: StringName in profile.lines:
			for line: Line in profile.lines[situation]:
				count += 1
				if seen.has(line.text):
					errors.append("talk: %s repeats a line: %s" % [profile.id, line.text])
				seen[line.text] = true
		if count < MIN_LINES:
			errors.append(
				"talk: profile %s has %d lines (%d at least)" % [profile.id, count, MIN_LINES]
			)
