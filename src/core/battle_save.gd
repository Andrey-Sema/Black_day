class_name BattleSave
extends RefCounted
## A battle saved in the middle. The simulation is deterministic, so the save is the battle's
## replay (setup, seed, orders) and the tick it reached: loading plays the replay again up to
## that tick and compares the world's checksum with the one saved. A campaign battle also keeps
## the campaign state it started from. The file is signed (Seal) and only loads on the build
## that wrote it, because another build may play the same orders differently.

const PATH: String = "user://battle-save.json"
## Size cap for the file: a long battle with thousands of orders stays far below it.
const MAX_BYTES: int = 4 * 1024 * 1024

var replay: Replay
var tick: int = 0
var checksum: String = ""
var scenario: int = 0
## Encoded CampaignState (CampaignCodec) for campaign battles, else "".
var campaign: String = ""
## The morning preparations a campaign battle can be restarted from (CampaignFlow.retry).
var retry: String = ""


static func exists(path: String = PATH) -> bool:
	return FileAccess.file_exists(path)


static func remove(path: String = PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Saves the battle of [param world] (built from [param source]) at its current tick.
static func write(
	world: SimWorld,
	source: Replay,
	battle_scenario: int,
	state_text: String,
	retry_text: String,
	path: String = PATH
) -> Error:
	var data := {
		"build": BugReport.build_version(),
		"replay": source.to_dict(),
		"tick": world.tick,
		"checksum": str(world.checksum()),
		"scenario": battle_scenario,
		"campaign": state_text,
		"retry": retry_text,
	}
	var payload := JSON.stringify(data)
	var text := JSON.stringify({"payload": payload, "seal": Seal.signature_of(payload)})
	return CampaignFile.write_checkpoint(text, path)


## The saved battle, or null for a missing, edited, foreign-build or broken file.
static func read(path: String = PATH) -> BattleSave:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return null
	var outer: Variant = DataConvert.parse_json(file.get_as_text())
	if not outer is Dictionary:
		return null
	var payload := str((outer as Dictionary).get("payload", ""))
	if not Seal.verify(payload, (outer as Dictionary).get("seal")):
		return null
	var data: Variant = DataConvert.parse_json(payload)
	if not data is Dictionary:
		return null
	var fields: Dictionary = data
	if str(fields.get("build", "")) != BugReport.build_version():
		return null
	var stored: Variant = fields.get("replay")
	if not stored is Dictionary:
		return null
	var save := BattleSave.new()
	save.replay = Replay.from_dict(stored as Dictionary)
	save.tick = maxi(0, DataConvert.to_int(fields.get("tick")))
	save.checksum = str(fields.get("checksum", ""))
	save.scenario = clampi(DataConvert.to_int(fields.get("scenario")), 0, 5)
	save.campaign = str(fields.get("campaign", ""))
	save.retry = str(fields.get("retry", ""))
	return save if save.replay != null else null


## Plays the saved orders on [param world] (fresh from the same replay) up to the saved tick.
## True when the world matches the one saved.
func fast_forward(world: SimWorld) -> bool:
	for command in replay.commands:
		world.queue_command(command)
	while world.tick < tick and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
	return world.tick == tick and str(world.checksum()) == checksum
