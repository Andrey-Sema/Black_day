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
