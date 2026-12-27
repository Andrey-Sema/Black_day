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


## A diagnostic replay may skip a bad historical command. A saved battle may not.
static func from_dict(data: Dictionary, strict := false) -> Replay:
	var version := DataConvert.to_int(data.get("version", 0))
	if version < 1 or version > VERSION:
		if not strict:
			push_error("replay: unsupported version %s" % data.get("version"))
		return null
	if strict and not _strict_header(data, version):
		return null
	var replay := Replay.new()
	replay.build = str(data.get("build", ""))
	replay.setup_id = str(data.get("setup_id", ""))
	var raw_setup: Variant = data.get("setup", {})
	replay.setup = raw_setup if raw_setup is Dictionary else {}
	replay.rng_seed = DataConvert.to_int(data.get("seed", 0))
	if not _read_commands(replay, data.get("commands", []), strict):
		return null
	return replay


static func _strict_header(data: Dictionary, version: int) -> bool:
	var number := DataConvert.to_float(data.get("seed"), INF)
	return (
		SquadCommand.read_int(data.get("version")) == version
		and data.get("setup") is Dictionary
		and data.get("commands") is Array
		and is_finite(number)
		and number == floorf(number)
		and number >= -9223372036854775808.0
		and number < 9223372036854775808.0
	)


static func _read_commands(replay: Replay, raw_commands: Variant, strict: bool) -> bool:
	if not raw_commands is Array:
		return false
	for raw: Variant in raw_commands:
		var cmd := SimCommand.from_dict(raw as Dictionary) if raw is Dictionary else null
		if cmd == null:
			if strict:
				return false
			push_error("replay: skipped malformed command %s" % str(raw))
			continue
		var fields: Dictionary = raw
		if strict:
			if not _read_stamp(cmd, fields):
				return false
		else:
			cmd.queued_at = DataConvert.to_int(fields.get("at", -1), -1)
			cmd.queued_order = DataConvert.to_int(fields.get("order", -1), -1)
		replay.commands.append(cmd)
	return true


static func _read_stamp(cmd: SimCommand, fields: Dictionary) -> bool:
	if cmd.tick < 0 or SquadCommand.read_int(fields.get("tick")) != cmd.tick:
		return false
	# The runner can record input before the background job hands it to the world.
	# Such input has neither stamp and was never accepted by the simulation.
	if not fields.has("at") and not fields.has("order"):
		return true
	if not fields.has("at") or not fields.has("order"):
		return false
	var at := SquadCommand.read_int(fields["at"], -2)
	var order := SquadCommand.read_int(fields["order"], -2)
	if at == -1 and order == -1:
		return true
	if at < 0 or order < 0 or cmd.tick <= at:
		return false
	cmd.queued_at = at
	cmd.queued_order = order
	return true


## The accepted orders must form one chronological journal up to the saved tick.
## Record insertion can differ from acceptance order (deferred background input). A
## gap in the sequence is not itself invalid; replaying its state must still succeed.
func journal_valid(through: int) -> bool:
	var positions: Dictionary[int, int] = {}
	for cmd in commands:
		if cmd.queued_at == -1 and cmd.queued_order == -1:
			continue
		if (
			cmd.queued_at < 0
			or cmd.queued_at > through
			or cmd.queued_order < 0
			or cmd.tick <= cmd.queued_at
			or positions.has(cmd.queued_order)
		):
			return false
		positions[cmd.queued_order] = cmd.queued_at
	var sorted := positions.keys()
	sorted.sort()
	var last := 0
	for order: int in sorted:
		if positions[order] < last:
			return false
		last = positions[order]
	return true


static func from_json(text: String) -> Replay:
	var parsed: Variant = DataConvert.parse_json(text)
	if not parsed is Dictionary:
		push_error("replay: not a JSON object")
		return null
	return from_dict(parsed as Dictionary)
