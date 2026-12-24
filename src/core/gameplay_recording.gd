class_name GameplayRecording
extends RefCounted
## A foreground game-session recorder. The player's opt-in selects one story day; no log,
## device identity, global input, frames or profile wrapper are collected or transmitted.

const VERSION := 1
const FLAG := "--record-gameplay="
const FOLDER := "user://gameplay-recordings"
const MAX_ITEMS := 4096
const Proof := preload("res://src/core/siege_proof.gd")
const PHASE := CampaignState.Phase

var _story: String
var _day: int
var _state: CampaignState
var _payload: Dictionary = {}
var _prep: Array[Dictionary] = []
var _orders: Array[Dictionary] = []
var _truncated := false


static func from_arguments(arguments: PackedStringArray) -> GameplayRecording:
	var found := ""
	var selected := false
	for item: String in arguments:
		if item.begins_with(FLAG):
			if selected:
				return null
			selected = true
			found = item.trim_prefix(FLAG)
	var parts := found.split(":")
	if parts.size() != 2 or parts[0].is_empty() or not parts[1].is_valid_int():
		return null
	if not parts[0].is_valid_identifier() or parts[1].to_int() < 1:
		return null
	var out := GameplayRecording.new()
	out._story = parts[0]
	out._day = parts[1].to_int()
	return out


func tracks(state: CampaignState) -> bool:
	return _state != null and _state == state and state.day == _day


func arm(state: CampaignState) -> bool:
	if (
		_state != null
		or state == null
		or state.story_id != _story
		or state.day != _day
		or state.phase != PHASE.MORNING
		or state.story_assault
	):
		return false
	_state = state
	_payload = {
		"build": str(ProjectSettings.get_setting("application/config/version", "dev")),
		"commit": BuildIdentity.commit(),
		"story": _story,
		"day": _day,
		# CampaignCodec encodes only this active campaign state, never the profile wrapper.
		"start_morning": CampaignCodec.encode(state),
	}
	_prep.clear()
	_orders.clear()
	_truncated = false
	return true


func snapshot_preparation(state: CampaignState) -> Dictionary:
	if not tracks(state) or state.phase != PHASE.MORNING:
		return {}
	return {
		"ledger_count": state.ledger.entries.size(),
		"gold": state.gold,
		"powder": state.powder,
		"mana": state.mana,
		"metal": state.metal,
		"state_digest": CampaignCodec.encode(state).sha256_text(),
	}


func prepared(state: CampaignState, action: String, argument: Variant, before: Dictionary) -> void:
	if before.is_empty() or not tracks(state) or action in ["load", "retry"]:
		return
	if _prep.size() >= MAX_ITEMS:
		_truncated = true
		return
	var old_count := DataConvert.to_int(before["ledger_count"])
	var end := state.ledger.entries.size()
	var after := CampaignCodec.encode(state)
	var after_digest := after.sha256_text()
	(
		_prep
		. append(
			{
				"action": action,
				"argument": argument,
				"state_changed": before["state_digest"] != after_digest,
				"gold_delta": state.gold - DataConvert.to_int(before["gold"]),
				"powder_delta": state.powder - DataConvert.to_int(before["powder"]),
				"mana_delta": state.mana - DataConvert.to_int(before["mana"]),
				"metal_delta": state.metal - DataConvert.to_int(before["metal"]),
				"ledger": state.ledger.entries.slice(old_count, end).duplicate(true),
			}
		)
	)
	if action == "advance" and state.phase == PHASE.ASSAULT:
		_payload["start_battle"] = after


func order(state: CampaignState, command: SimCommand, status: String, why: String = "") -> void:
	if not tracks(state) or state.phase != PHASE.ASSAULT or not _payload.has("start_battle"):
		return
	if _orders.size() >= MAX_ITEMS:
		_truncated = true
		return
	var row := {"queued_at": command.queued_at, "status": status, "command": command.to_dict()}
	if status == "rejected" and not why.is_empty():
		row["reason"] = why
	_orders.append(row)


## Finish only after the runner has joined. A terminal hash uses the authoritative owner, not
## a display-world checksum. Queue admission is never reported as command execution.
func finish(state: CampaignState, world: SimWorld, battle_replay: Replay, reason: String) -> String:
	if not tracks(state):
		return ""
	var payload := _payload
	_payload = {}
	_state = null
	payload["preparation"] = _prep.duplicate(true)
	payload["orders"] = _orders.duplicate(true)
	payload["finish"] = reason
	var in_battle := state.phase == PHASE.ASSAULT and payload.has("start_battle")
	if in_battle:
		payload["tick"] = world.tick
		payload["native_ticks"] = world.cpp_ticks
		payload["winner"] = world.get_winner()
		payload["owner"] = (
			"c++" if world.cpp_ticks > 0 else "unknown" if world.tick == 0 else "gdscript"
		)
		payload["owner_abi"] = SiegeSession.VERSION if world.cpp_ticks > 0 else null
		payload["native_failed"] = world.cpp_failed
		payload["checksum"] = Proof.claim(world)
		if battle_replay.commands.size() <= MAX_ITEMS:
			payload["replay"] = battle_replay.to_dict()
		else:
			_truncated = true
	payload["truncated"] = _truncated
	return write_local(payload)


static func read_signed(text: String) -> Dictionary:
	var parsed: Variant = DataConvert.parse_json(text)
	if not parsed is Dictionary:
		return {}
	var package: Dictionary = parsed
	if DataConvert.to_int(package.get("version")) != VERSION:
		return {}
	var raw: Variant = package.get("recording")
	if not raw is Dictionary or not Seal.verify(JSON.stringify(raw), package.get("signature")):
		return {}
	return raw as Dictionary


static func write_local(payload: Dictionary) -> String:
	if DirAccess.make_dir_recursive_absolute(FOLDER) != OK:
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var serial := Time.get_ticks_usec()
	var path := FOLDER.path_join("gameplay_%s_%d.json" % [stamp, serial])
	var canonical: Dictionary = DataConvert.parse_json(JSON.stringify(payload)) as Dictionary
	var canonical_text := JSON.stringify(canonical)
	var temporary := path + ".part"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return ""
	# Windows inherits the current user's application-data ACL. Tighten POSIX files while
	# the temporary file is still empty, and fail closed if private mode cannot be set.
	if OS.get_name() in ["Linux", "macOS"]:
		var mode := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER
		if FileAccess.set_unix_permissions(temporary, mode) != OK:
			file.close()
			DirAccess.remove_absolute(temporary)
			return ""
	(
		file
		. store_string(
			(
				JSON
				. stringify(
					{
						"version": VERSION,
						"signature": Seal.signature_of(canonical_text),
						"recording": canonical,
					},
					"  "
				)
			)
		)
	)
	var status := file.get_error()
	file.close()
	if status != OK or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return ""
	return path
