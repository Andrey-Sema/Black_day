class_name Replay
extends RefCounted
## Seed + setup id + ordered commands. Enough to reproduce any battle exactly, which turns
## "it bugged once" into a file we can rerun and debug.

const VERSION: int = 1

var setup_id: String = ""
var rng_seed: int = 0
var commands: Array[SimCommand] = []


func record(cmd: SimCommand) -> void:
	commands.append(cmd)


func to_json() -> String:
	var raw_commands: Array[Dictionary] = []
	for cmd in commands:
		raw_commands.append(cmd.to_dict())
	return JSON.stringify(
		{"version": VERSION, "setup_id": setup_id, "seed": rng_seed, "commands": raw_commands}, "  "
	)


static func from_json(text: String) -> Replay:
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("replay: not a JSON object")
		return null
	var data: Dictionary = parsed
	if DataConvert.to_int(data.get("version", 0)) != VERSION:
		push_error("replay: unsupported version %s" % data.get("version"))
		return null
	var replay := Replay.new()
	replay.setup_id = str(data.get("setup_id", ""))
	replay.rng_seed = DataConvert.to_int(data.get("seed", 0))
	var raw_commands: Array = data.get("commands", [])
	for raw: Variant in raw_commands:
		if raw is Dictionary:
			var cmd := SimCommand.from_dict(raw as Dictionary)
			if cmd != null:
				replay.commands.append(cmd)
	return replay
