extends Node
## Stores unlocks locally and synchronizes them when the optional Steam singleton is present.
## The local file is signed (Seal): an edited or unsigned file is ignored, so writing ids into
## it cannot unlock achievements here or on Steam. Unverified campaigns (edited saves, failed
## economy audits) earn nothing.

const VERSION: int = 2

const PATH: String = "user://achievements.json"
const CATALOG: String = "res://data/achievements.json"
const TRIALS: Dictionary[String, int] = {
	"TRIAL_ARCHERS": CampaignState.Trial.ARCHERS_ONLY,
	"TRIAL_GATE": CampaignState.Trial.IRON_GATE,
	"TRIAL_WALLS": CampaignState.Trial.BARE_WALLS,
	"TRIAL_LEAN": CampaignState.Trial.LEAN_YEARS,
	"TRIAL_IRONMAN": CampaignState.Trial.IRONMAN,
}

## Hidden achievements of self-aware soldiers, by the battle chatter stat that earns them.
const TALK_AWARDS: Dictionary[String, String] = {
	"aware_first": "AWARE_FIRST",
	"aware_rally": "AWARE_RALLY",
	"immortal_fell": "AWARE_IMMORTAL",
	"vets_question": "AWARE_VETERANS",
}

var definitions: Dictionary = {}
var unlocked: PackedStringArray = []
var _sent: PackedStringArray = []
var _steam: Object
var _save_path: String = PATH
var _sync_after: float = 0.0


func _init(save_path: String = PATH) -> void:
	_save_path = save_path


func _ready() -> void:
	set_process(false)
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if catalog is Dictionary:
		definitions = catalog
	if FileAccess.file_exists(_save_path):
		var saved: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(_save_path))
		if saved is Dictionary:
			_read(saved as Dictionary)
	var steam_launch := OS.has_feature("steam") or OS.get_environment("SteamAppId").to_int() > 0
	if steam_launch and Engine.has_singleton("Steam"):
		_steam = Engine.get_singleton("Steam")
		if _steam.has_method("steamInitEx"):
			var info: Variant = _steam.call("steamInitEx")
			if (
				info is Dictionary
				and DataConvert.to_int((info as Dictionary).get("status", -1)) == 0
			):
				set_process(true)
				return
		_steam = null


func _process(delta: float) -> void:
	if _steam.has_method("run_callbacks"):
		_steam.call("run_callbacks")
	_sync_after -= delta
	if _sync_after <= 0.0:
		_sync_after = 5.0
		_sync()


func _read(saved: Dictionary) -> void:
	if DataConvert.to_int(saved.get("version")) != VERSION or not saved.get("unlocked") is Array:
		return
	var ids: Array = saved["unlocked"]
	if not Seal.verify(JSON.stringify(ids), saved.get("signature")):
		return
	for id: Variant in ids:
		if definitions.has(str(id)) and not unlocked.has(str(id)):
			unlocked.append(str(id))


func award(id: String) -> bool:
	if not definitions.has(id) or unlocked.has(id):
		return false
	var next := unlocked.duplicate()
	next.append(id)
	var ids := Array(next)
	var signature := Seal.signature_of(JSON.stringify(ids))
	var error := CampaignFile.write_checkpoint(
		JSON.stringify({"version": VERSION, "unlocked": ids, "signature": signature}), _save_path
	)
	if error != OK:
		return false
	unlocked = next
	_sync()
	return true


## Awards battle achievements; [param trusted] is false for unverified campaigns.
func record_battle(world: SimWorld, replay: Replay, trusted: bool = true) -> void:
	if not trusted:
		return
	var winner := world.get_winner()
	if world.attacker_controlled and winner == 1:
		award("BREACHER")
	if world.commander != null and world.commander.endless and world.commander.waves >= 10:
		award("ENDLESS_10")
	if winner == 0 and replay.setup.has("campaign"):
		award("FIRST_DEFENSE")
	if world.talk != null:
		for stat: String in TALK_AWARDS:
			if world.talk.stats.has(stat):
				award(TALK_AWARDS[stat])


func record_mission(profile: StoryProfile, catalog: StoryCatalog) -> void:
	if profile.completed.is_empty() or not profile.verified:
		return
	var id := profile.completed[-1]
	var act := DataConvert.to_int(catalog.nodes[id]["act"])
	for next in catalog.next_after(id):
		if DataConvert.to_int(catalog.nodes[next]["act"]) == act:
			return
	award("ACT_%d" % act)


## Achievements for a won standalone campaign under challenge rules (verified ones only).
func record_campaign(state: CampaignState) -> void:
	if not state.verified or state.phase != CampaignState.Phase.VICTORY:
		return
	var count := 0
	for trial: String in TRIALS:
		if state.has_trial(TRIALS[trial] as CampaignState.Trial):
			award(trial)
			count += 1
	if count >= 3:
		award("TRIAL_THREE")


func _sync() -> void:
	if (
		_steam == null
		or not _steam.has_method("setAchievement")
		or not _steam.has_method("storeStats")
	):
		return
	var pending := PackedStringArray()
	for id in unlocked:
		if id not in _sent and DataConvert.to_bool(_steam.call("setAchievement", id)):
			pending.append(id)
	if not pending.is_empty() and DataConvert.to_bool(_steam.call("storeStats")):
		_sent.append_array(pending)


func listing() -> String:
	var lines := PackedStringArray()
	for key: String in definitions:
		var item: Dictionary = definitions[key]
		if DataConvert.to_bool(item.get("hidden")) and key not in unlocked:
			lines.append("○  ???\n    %s" % tr("A hidden achievement."))
			continue
		lines.append(
			(
				"%s  %s\n    %s"
				% [
					"✓" if key in unlocked else "○",
					tr(str(item["name"])),
					tr(str(item["description"]))
				]
			)
		)
	return "\n\n".join(lines)
