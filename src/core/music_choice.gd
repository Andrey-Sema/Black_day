class_name MusicChoice
extends RefCounted
## What the player wants to hear: the game's own score or a list of theirs, in which order, the
## sequence of the siege and up to five playlists. Kept in GameOptions; the ids are those of
## MusicLibrary, which drops the unknown ones when a list is played.

enum Order { IN_ORDER, SHUFFLE, REPEAT_ONE }

const MAX_PLAYLISTS: int = 5
const MAX_TRACKS: int = 60
const MAX_NAME: int = 28
## Sources: the game's score, every piece, the siege's sequence; a playlist is "list:N".
const SCORE: String = "score"
const ALL: String = "all"
const BATTLE: String = "battle"
const LIST: String = "list:"

var source: String = SCORE
var order: Order = Order.IN_ORDER
## With a list of the player's own: the gate's alarm and the battle's end still have their music.
var cues: bool = false
## The siege's sequence; empty is the game's own.
var battle: PackedStringArray = []
var playlists: Array[Playlist] = []


class Playlist:
	extends RefCounted
	var name: String = ""
	var tracks: PackedStringArray = []


static func list_source(index: int) -> String:
	return LIST + str(index)


## The playlist [param from] stands for, -1 for any other source.
func list_index(from: String) -> int:
	if not from.begins_with(LIST):
		return -1
	var index := from.trim_prefix(LIST).to_int()
	return index if index >= 0 and index < playlists.size() else -1


## A new empty playlist; its index, or -1 when there are five already.
func add_playlist(name: String) -> int:
	if playlists.size() >= MAX_PLAYLISTS:
		return -1
	var list := Playlist.new()
	playlists.append(list)
	rename(playlists.size() - 1, name)
	return playlists.size() - 1


func rename(index: int, name: String) -> void:
	var clean := name.strip_edges().left(MAX_NAME)
	if not clean.is_empty():
		playlists[index].name = clean


## Removes a playlist; one that was playing gives way to the game's score.
## An index that names none (list_index of another source) removes nothing.
func remove_playlist(index: int) -> void:
	if index < 0 or index >= playlists.size():
		return
	var playing := list_index(source)
	playlists.remove_at(index)
	if playing == index:
		source = SCORE
	elif playing > index:
		source = list_source(playing - 1)


## The pieces of [param from] as the player keeps them.
func tracks_of(from: String, library: MusicLibrary) -> PackedStringArray:
	var index := list_index(from)
	if index >= 0:
		return library.known(Array(playlists[index].tracks))
	if from == ALL:
		return library.order
	if from == BATTLE:
		var own := library.known(Array(battle))
		return own if not own.is_empty() else library.scene(&"siege")
	return PackedStringArray()


func editable(from: String) -> bool:
	return from == BATTLE or list_index(from) >= 0


## Keeps [param tracks] as the new content of [param from] (the siege's sequence or a playlist).
func set_tracks(from: String, tracks: PackedStringArray) -> void:
	var kept := tracks.slice(0, MAX_TRACKS)
	var index := list_index(from)
	if index >= 0:
		playlists[index].tracks = kept
	elif from == BATTLE:
		battle = kept


func apply(data: Variant) -> void:
	var saved: Dictionary = data if data is Dictionary else {}
	playlists.clear()
	var lists: Variant = saved.get("playlists")
	for row: Variant in lists as Array if lists is Array else []:
		if not row is Dictionary or playlists.size() >= MAX_PLAYLISTS:
			continue
		var index := add_playlist(str((row as Dictionary).get("name", "")))
		if playlists[index].name.is_empty():
			playlists[index].name = str(index + 1)
		playlists[index].tracks = _ids((row as Dictionary).get("tracks"))
	battle = _ids(saved.get("battle"))
	order = clampi(DataConvert.to_int(saved.get("order")), 0, Order.REPEAT_ONE) as Order
	cues = DataConvert.to_bool(saved.get("cues"))
	var wanted := str(saved.get("source", SCORE))
	source = wanted if wanted in [ALL, BATTLE] or list_index(wanted) >= 0 else SCORE


func snapshot() -> Dictionary:
	var lists: Array[Dictionary] = []
	for list in playlists:
		lists.append({"name": list.name, "tracks": Array(list.tracks)})
	return {
		"source": source,
		"order": int(order),
		"cues": cues,
		"battle": Array(battle),
		"playlists": lists,
	}


static func _ids(value: Variant) -> PackedStringArray:
	var result := PackedStringArray()
	for id: Variant in value as Array if value is Array else []:
		if id is String and result.size() < MAX_TRACKS:
			result.append(str(id))
	return result
