class_name SiegeRefusal
extends RefCounted
## Why the C++ owner did not take a battle. The admission is a long chain of checks; each one
## that says no leaves a word here and the report shows the last of them, not just "refused".
## Notes only: nothing reads them to decide.

const SHOWN: int = 4

static var _trail := PackedStringArray()


static func clear() -> void:
	_trail.clear()


## [param bad] itself, noted when it is true: `if hit(a, "a") or hit(b, "b"): return false`.
static func hit(bad: bool, why: String) -> bool:
	if bad:
		_trail.append(why)
	return bad


## Always false: `return SiegeRefusal.no("why")`.
static func no(why: String) -> bool:
	_trail.append(why)
	return false


## Whether this admission has a reason more specific than a generic launch refusal.
static func noted() -> bool:
	return not _trail.is_empty()


## The last notes, the innermost first, with the owner's own.
static func text() -> String:
	var from := maxi(0, _trail.size() - SHOWN)
	return " < ".join(_trail.slice(from)) if not _trail.is_empty() else "no reason noted"


## The native owner can optionally capture notes from this thread for one synchronous call.
## Older libraries of the same packet version already have the stage name but not these notes.
static func capture_native() -> int:
	if (
		not ClassDB.class_exists(&"NativeSiegeSession")
		or not ClassDB.class_has_method(&"NativeSiegeSession", &"admission_trace_begin")
		or not ClassDB.class_has_method(&"NativeSiegeSession", &"admission_trace_end")
	):
		return 0
	var ticket: int = ClassDB.class_call_static(&"NativeSiegeSession", &"admission_trace_begin")
	return ticket


## Always finish a started capture, even after success; the caller reports it only on refusal.
static func finish_native(ticket: int) -> String:
	if ticket == 0:
		return ""
	return str(ClassDB.class_call_static(&"NativeSiegeSession", &"admission_trace_end", ticket))


## Last process-wide native notes (native/src file:line). Useful just after a failed command
## or tick. They cannot prove which admission failed: the new attempt might not call C++ at all.
static func native() -> String:
	if not ClassDB.class_exists(&"NativeSiegeSession"):
		return ""
	return str(ClassDB.class_call_static(&"NativeSiegeSession", &"last_refusal"))
