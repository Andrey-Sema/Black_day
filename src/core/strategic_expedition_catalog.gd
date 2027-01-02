class_name StrategicExpeditionCatalog
extends RefCounted
## Known production expeditions only. Listing is read-only and never invokes a
## recovery, profile creation, or battle admission. Open rechecks the chosen row.

const BASE := "strategic_route"
const EXPANDED := "strategic_route_expanded"
const BASE_PREFIX := "exp_base_"
const EXPANDED_PREFIX := "exp_more_"
const SLOT := "manual"
const PAGE_SIZE := 12


static func mode_of(run: String) -> int:
	if run == BASE:
		return 0
	if run == EXPANDED:
		return 1
	var more := run.begins_with(EXPANDED_PREFIX)
	if not more and not run.begins_with(BASE_PREFIX):
		return -1
	var suffix := run.trim_prefix(EXPANDED_PREFIX if more else BASE_PREFIX)
	if suffix.length() != 12:
		return -1
	for character: String in suffix:
		if character not in "0123456789abcdef":
			return -1
	return int(more)


static func profile_path(run: String) -> String:
	return StoryFlow.STRATEGIC_DIRECTORY % run if mode_of(run) >= 0 else ""


static func occupied(run: String) -> bool:
	if mode_of(run) < 0:
		return true
	for path: String in [
		profile_path(run),
		StoryFlow.strategic_battle_path(run),
		StoryCampaignCheckpoint.DIRECTORY.path_join(run),
	]:
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			return true
	return (
		SaveJournal.has_record(profile_path(run))
		or SaveJournal.has_record(StoryFlow.strategic_battle_path(run))
	)


## IDs are independent of the tactical seed and are allocated only on a new
## expedition action; neither a previous user save nor its generations are erased.
static func allocate(expanded: bool) -> String:
	var crypto := Crypto.new()
	for attempt in 8:
		var suffix := crypto.generate_random_bytes(6).hex_encode()
		var run := (EXPANDED_PREFIX if expanded else BASE_PREFIX) + suffix
		if mode_of(run) >= 0 and not occupied(run):
			var paths := PackedStringArray(
				[profile_path(run), StoryFlow.strategic_battle_path(run)]
			)
			if SaveJournal.new_mark_capacity(paths):
				return run
			return ""
	return ""


static func ids() -> PackedStringArray:
	var known := {}
	if DirAccess.dir_exists_absolute(StoryCampaignCheckpoint.DIRECTORY):
		for run: String in DirAccess.get_directories_at(StoryCampaignCheckpoint.DIRECTORY):
			if mode_of(run) >= 0:
				known[run] = true
	for filename: String in DirAccess.get_files_at("user://"):
		for prefix: String in ["strategic-prologue-profile-", "strategic-prologue-battle-"]:
			if filename.begins_with(prefix) and filename.ends_with(".json"):
				var run := filename.trim_prefix(prefix).trim_suffix(".json")
				if mode_of(run) >= 0:
					known[run] = true
	var result := PackedStringArray(known.keys())
	result.sort()
	return result


## Only the requested page is decoded. No implicit load of hundreds of checkpoints.
static func page(db: GameDB, index: int = 0) -> Dictionary:
	var runs := ids()
	var pages := maxi(1, ceili(float(runs.size()) / PAGE_SIZE))
	var current := clampi(index, 0, pages - 1)
	var rows: Array[Dictionary] = []
	var chapters: Dictionary[int, StrategicChapter] = {}
	for i in range(current * PAGE_SIZE, mini((current + 1) * PAGE_SIZE, runs.size())):
		var run := runs[i]
		var mode := mode_of(run)
		# A prologue-only row needs no road policy. Still verify its profile
		# and current journal. checked_row loads the chapter if a road appears
		# after this read of the independent slot's presence.
		if (
			not chapters.has(mode)
			and FileAccess.file_exists(StoryCampaignCheckpoint.slot_path(run, SLOT))
		):
			chapters[mode] = StrategicChapter.load_default(db, mode == 1)
		rows.append(checked_row(db, run, chapters.get(mode) as StrategicChapter))
	return {"rows": rows, "page": current, "pages": pages}


static func checked_row(db: GameDB, run: String, chapter: StrategicChapter = null) -> Dictionary:
	var mode := mode_of(run)
	if mode == -1 or db == null:
		return {}
	var row := {
		"run": run, "expanded": mode == 1, "valid": false, "stage": "Save could not be verified"
	}
	# A damaged road slot must not be hidden behind the earlier prologue checkpoint.
	if FileAccess.file_exists(StoryCampaignCheckpoint.slot_path(run, SLOT)):
		var source := chapter if chapter != null else StrategicChapter.load_default(db, mode == 1)
		var saved := StrategicCampaign.read_snapshot(source, run, SLOT)
		if saved != null and not saved.evacuation_record().is_empty():
			row["valid"] = true
			row["day"] = saved.turn.day()
			if saved.pending_defeat != null:
				row["stage"] = "Defeat decision pending"
			elif saved.pending_request() != null:
				row["stage"] = "Battle checkpoint recorded"
			elif str(saved.turn.position(source.army).get("node", "")) == source.goal:
				row["stage"] = "Destination reached"
			else:
				row["stage"] = "On the road"
		return row
	var path := profile_path(run)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 512 * 1024:
		return row
	var content := file.get_as_text()
	var profile := StoryCodec.decode(content, db)
	if (
		profile == null
		or profile.name != run
		or not profile.strategic_prologue
		or not SaveJournal.is_latest(path, content)
		or (
			not profile.prologue_done.is_empty()
			and StoryOperationPrologue.is_mission(profile.prologue_done[-1])
			and profile.strategic_receipt.is_empty()
		)
	):
		return row
	row["valid"] = true
	row["stage"] = "Prologue"
	if not profile.strategic_receipt.is_empty():
		row["stage"] = "Final disposition recorded"
	elif profile.battle != null:
		row["day"] = profile.battle.day
	return row
