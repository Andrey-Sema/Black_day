class_name DataConvert
extends RefCounted
## Safe conversions from untyped Variant (JSON, Dictionaries) to typed values.
## JSON numbers arrive as float; these helpers keep strict typing without unsafe casts.


static func to_int(value: Variant, fallback: int = 0) -> int:
	if value is int or value is float:
		var number: float = value
		return roundi(number)
	return fallback


static func to_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int or value is float:
		var number: float = value
		return number
	return fallback


## True only for a real boolean true. Comparing an arbitrary Variant with `== true` is a
## runtime error in GDScript when the value is a string or a number (corrupted files).
static func to_bool(value: Variant, fallback: bool = false) -> bool:
	if value is bool:
		var flag: bool = value
		return flag
	return fallback


## Parses JSON quietly: returns null for malformed text instead of logging an engine error
## (JSON.parse_string logs one for every corrupted save, replay or settings file).
static func parse_json(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data
