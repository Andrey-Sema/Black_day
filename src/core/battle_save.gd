class_name BattleSave
extends RefCounted
## A battle saved in the middle. The simulation is deterministic, so the save is the battle's
## replay (setup, seed, orders) and the tick it reached: loading plays the replay again up to
## that tick and compares the world's checksum with the one saved. A campaign battle also keeps
## the campaign state it started from. The file is signed (Seal) and only loads on the build
## that wrote it, because another build may play the same orders differently.

const Proof = preload("res://src/core/siege_proof.gd")
const PATH: String = "user://battle-save.json"
## Size cap for the file: a long battle with thousands of orders stays far below it.
const MAX_BYTES: int = 4 * 1024 * 1024

var replay: Replay
var tick: int = 0
var checksum: String = ""
var scenario: int = 0
## The profile that owns a campaign battle; empty in standalone and legacy saves.
var profile_name: String = ""
## Encoded CampaignState (CampaignCodec) for campaign battles, else "".
var campaign: String = ""
## The morning preparations a campaign battle can be restarted from (CampaignFlow.retry).
var retry: String = ""
var group_layout := SquadGroupLayout.new()
## False for a save the journal does not know as the last one written (SaveJournal): a copy
## put back after it was used. Its campaign loads unverified.
var latest: bool = true


## Campaign slots cannot be overwritten by playing another mode or opening another profile.
static func story_path(profile: String) -> String:
	return "user://battle-save-story-%s.json" % profile


static func exists(path: String = PATH) -> bool:
	return FileAccess.file_exists(path)


## The save is used up: a copy of it put back later is not the latest any more.
static func remove(path: String = PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SaveJournal.forget(path)


## Saves the battle of [param world] (built from [param source]) at its current tick.
static func write(
	world: SimWorld,
	source: Replay,
	battle_scenario: int,
	state_text: String,
	retry_text: String,
	path: String = PATH,
	profile: String = "",
	layout: Dictionary = {}
) -> Error:
	var claim := Proof.claim(world)
	if claim.is_empty():
		return ERR_INVALID_DATA
	var data := {
		"build": BugReport.build_version(),
		"replay": source.to_dict(),
		"tick": world.tick,
		"checksum": claim,
		"scenario": battle_scenario,
		"profile": profile,
		"campaign": state_text,
		"retry": retry_text,
		"group_layout": layout,
	}
	var payload := JSON.stringify(data)
	var text := JSON.stringify({"payload": payload, "seal": Seal.signature_of(payload)})
	return SaveJournal.write(path, text)


## The saved battle, or null for a missing, edited, foreign-build or broken file.
static func read(path: String = PATH) -> BattleSave:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return null
	var text := file.get_as_text()
	var outer: Variant = DataConvert.parse_json(text)
	if not outer is Dictionary:
		return null
	var payload := str((outer as Dictionary).get("payload", ""))
	if not Seal.verify(payload, (outer as Dictionary).get("seal")):
		return null
	var data: Variant = DataConvert.parse_json(payload)
	if not data is Dictionary:
		return null
	var save := _read_fields(data as Dictionary)
	if save != null:
		save.latest = SaveJournal.is_latest(path, text)
	return save


static func _read_fields(fields: Dictionary) -> BattleSave:
	if str(fields.get("build", "")) != BugReport.build_version():
		return null
	var stored: Variant = fields.get("replay")
	var saved_tick := SquadCommand.read_int(fields.get("tick"))
	var saved_scenario := SquadCommand.read_int(fields.get("scenario"))
	var saved_checksum: Variant = fields.get("checksum")
	if (
		not stored is Dictionary
		or saved_tick < 0
		or saved_scenario not in range(6)
		or not saved_checksum is String
		or str(saved_checksum).is_empty()
	):
		return null
	var save := BattleSave.new()
	save.replay = Replay.from_dict(stored as Dictionary, true)
	if save.replay == null or not save.replay.journal_valid(saved_tick):
		return null
	save.tick = saved_tick
	save.checksum = str(saved_checksum)
	save.scenario = saved_scenario
	save.profile_name = str(fields.get("profile", ""))
	save.campaign = str(fields.get("campaign", ""))
	save.retry = str(fields.get("retry", ""))
	save.group_layout = SquadGroupLayout.read(fields.get("group_layout"))
	return save


## Plays the saved orders on [param world] (fresh from the same replay) up to the saved tick.
## True when the world matches the one saved.
## Each order goes in at the tick the battle took it (BattleWitness.feed): truce hires of the
## endless siege pass their checks only during a truce.
func fast_forward(world: SimWorld, observe: Callable = Callable()) -> bool:
	if world.tick != 0 or not replay.journal_valid(tick):
		return false
	var orders := BattleWitness.taken_orders(replay)
	var next := 0
	while true:
		while next < orders.size() and orders[next].queued_at <= world.tick:
			var order := orders[next]
			# Queueing mutates the command; preserve the recorded journal for a retry.
			var copy := SimCommand.from_dict(order.to_dict())
			if order.queued_at != world.tick or copy == null or not world.queue_command(copy):
				return false
			next += 1
		if world.tick >= tick or world.get_winner() != SimWorld.NO_WINNER:
			break
		world.step()
		if observe.is_valid():
			observe.call(world, world.events)
	return next == orders.size() and world.tick == tick and Proof.matches(world, checksum)
