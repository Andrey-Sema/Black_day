class_name VoiceCatalog
extends RefCounted
## Mumbled voices of battle chatter (data/voices.json, view only): how each talk profile sounds
## when its speech bubble is spoken as made-up syllables (Babble). Validated on load: unknown
## voices or talk profiles and numbers out of range are errors (the number is clamped).

const PATH: String = "res://data/voices.json"
## Field -> [min, max].
const LIMITS: Dictionary[String, Vector2] = {
	"pitch": Vector2(40.0, 500.0),
	"spread": Vector2(0.0, 0.3),
	"rate": Vector2(2.0, 12.0),
	"formant": Vector2(0.5, 1.6),
	"swing": Vector2(0.0, 0.3),
	"breath": Vector2(0.0, 1.0),
	"growl": Vector2(0.0, 1.0),
	"tremble": Vector2(0.0, 0.2),
	"echo": Vector2(0.0, 0.6),
	"volume": Vector2(-30.0, 0.0),
}


class Voice:
	extends RefCounted
	var id: StringName
	## Base pitch (Hz) and how far one squad strays from another (share of the pitch).
	var pitch: float = 125.0
	var spread: float = 0.1
	## Syllables a second.
	var rate: float = 7.0
	## Throat size: vowel formants are scaled by it (below 1 a bigger body).
	var formant: float = 1.0
	## Intonation step: the low and high syllables are this share below and above the pitch.
	var swing: float = 0.12
	var breath: float = 0.0
	var growl: float = 0.0
	var tremble: float = 0.0
	var echo: float = 0.0
	var volume: float = -11.0


var voices: Dictionary[StringName, Voice] = {}
var by_profile: Dictionary[StringName, StringName] = {}
var fallback: StringName = &""
var errors: PackedStringArray = []


static func load_default(talk: TalkCatalog) -> VoiceCatalog:
	return parse(FileAccess.get_file_as_string(PATH), talk)


static func parse(text: String, talk: TalkCatalog) -> VoiceCatalog:
	var catalog := VoiceCatalog.new()
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		catalog.errors.append("voices: expected a JSON object")
		return catalog
	var root: Dictionary = raw
	catalog._read_voices(root.get("voices"))
	catalog.fallback = StringName(str(root.get("default", "")))
	if not catalog.voices.has(catalog.fallback):
		catalog.errors.append("voices: default is not a voice")
	var profiles: Variant = root.get("profiles")
	if not profiles is Dictionary:
		catalog.errors.append("voices: missing profiles")
		return catalog
	for key: Variant in profiles as Dictionary:
		var profile := StringName(str(key))
		var voice := StringName(str((profiles as Dictionary)[key]))
		if talk != null and not talk.profiles.has(profile):
			catalog.errors.append("voices: %s is not a talk profile" % profile)
		if not catalog.voices.has(voice):
			catalog.errors.append(
				"voices: profile %s speaks with unknown voice %s" % [profile, voice]
			)
			continue
		catalog.by_profile[profile] = voice
	return catalog


## The voice of talk profile [param profile] (the default voice for a profile not listed).
func voice_for(profile: StringName) -> Voice:
	return voices.get(by_profile.get(profile, fallback))


func _read_voices(raw: Variant) -> void:
	if not raw is Dictionary or (raw as Dictionary).is_empty():
		errors.append("voices: missing voices")
		return
	for key: Variant in raw as Dictionary:
		var data: Variant = (raw as Dictionary)[key]
		if not data is Dictionary:
			errors.append("voices: voice %s must be an object" % key)
			continue
		var voice := Voice.new()
		voice.id = StringName(str(key))
		for field: String in LIMITS:
			var value: float = DataConvert.to_float(
				(data as Dictionary).get(field), DataConvert.to_float(voice.get(field))
			)
			var limit: Vector2 = LIMITS[field]
			if value < limit.x or value > limit.y:
				errors.append(
					"voices: %s.%s = %s is outside %s..%s" % [key, field, value, limit.x, limit.y]
				)
			voice.set(field, clampf(value, limit.x, limit.y))
		voices[voice.id] = voice
