class_name Replay
extends RefCounted
## Seed + setup + ordered commands: enough to reproduce any battle exactly, which turns
## "it bugged once" into a file we can rerun and debug (tools/replay_run.gd).

## Version 9 (0.15.0): setup "talk" (battle chatter) and "awareness" (its effects); a replay
## without them plays without chatter, as it was recorded.
const VERSION: int = 10

## Game version that recorded the replay (set by the recorder outside the simulation).
## The simulation only reproduces exactly on the same build, so readers warn on a mismatch.
var build: String = ""
var setup_id: String = ""
var setup: Dictionary = {}  ## JSON-friendly battle setup, see BattleSetup.from_replay()
var rng_seed: int = 0
var commands: Array[SimCommand] = []


func record(cmd: SimCommand) -> void:
	commands.append(cmd)


func to_dict() -> Dictionary:
	var raw_commands: Array[Dictionary] = []
	for cmd in commands:
		var raw := cmd.to_dict()
		if cmd.queued_at >= 0:
			raw["at"] = cmd.queued_at
			raw["order"] = cmd.queued_order
		raw_commands.append(raw)
	return {
		"version": VERSION,
		"build": build,
		"setup_id": setup_id,
		"setup": setup,
		"seed": rng_seed,
		"commands": raw_commands,
	}


func to_json() -> String:
	return JSON.stringify(to_dict(), "  ")


## Returns null (and logs why) for malformed data.
static func from_dict(data: Dictionary) -> Replay:
	var version := DataConvert.to_int(data.get("version", 0))
	if version < 1 or version > VERSION:
		push_error("replay: unsupported version %s" % data.get("version"))
		return null
	var replay := Replay.new()
	replay.build = str(data.get("build", ""))
	replay.setup_id = str(data.get("setup_id", ""))
	var raw_setup: Variant = data.get("setup", {})
	replay.setup = raw_setup if raw_setup is Dictionary else {}
	replay.rng_seed = DataConvert.to_int(data.get("seed", 0))
	var raw_commands: Array = data.get("commands", [])
	for raw: Variant in raw_commands:
		var cmd := SimCommand.from_dict(raw as Dictionary) if raw is Dictionary else null
		if cmd == null:
			push_error("replay: skipped malformed command %s" % str(raw))
			continue
		var fields: Dictionary = raw
		cmd.queued_at = DataConvert.to_int(fields.get("at", -1), -1)
		cmd.queued_order = DataConvert.to_int(fields.get("order", -1), -1)
		replay.commands.append(cmd)
	return replay


static func from_json(text: String) -> Replay:
	var parsed: Variant = DataConvert.parse_json(text)
	if not parsed is Dictionary:
		push_error("replay: not a JSON object")
		return null
	return from_dict(parsed as Dictionary)
