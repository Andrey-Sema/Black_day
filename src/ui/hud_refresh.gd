class_name HudRefresh
extends Node
## Lets a HUD panel that the battle refreshes on every frame skip the frames on which nothing it
## shows can have changed. due() answers true when the panel's key (what it reads: the state,
## the world, the tick, its notice...) or the language differs from its last refresh, on the
## frame of a press or key (and the two after it: a press reaches the campaign on its own frame
## or on the next one), after forget(), and at the latest STALE_MSEC after its last refresh, a
## safety net for a change that reaches the panel by a way its key does not name.

const STALE_MSEC: int = 250
## Frames after an input event on which every panel refreshes.
const INPUT_FRAMES: int = 2

var _keys: Dictionary[StringName, Array] = {}
var _at: Dictionary[StringName, int] = {}
var _input_frame: int = -INPUT_FRAMES - 1


func _input(event: InputEvent) -> void:
	if not event is InputEventMouseMotion:
		_input_frame = Engine.get_process_frames()


## Whether [param panel] should refresh now for [param key]; remembers the key when it should.
func due(panel: StringName, key: Array) -> bool:
	var now := Time.get_ticks_msec()
	key.append(TranslationServer.get_locale())
	if (
		Engine.get_process_frames() - _input_frame > INPUT_FRAMES
		and _keys.has(panel)
		and _keys[panel] == key
		and now - _at[panel] < STALE_MSEC
	):
		return false
	_keys[panel] = key
	_at[panel] = now
	return true


## The next due() for [param panel] (every panel when empty) answers true.
func forget(panel: StringName = &"") -> void:
	if panel.is_empty():
		_keys.clear()
	else:
		_keys.erase(panel)


## During assaults the simulation changes on ticks. Keep purchases and truce prices live.
func update_siege(
	panel: SiegePanel, world: SimWorld, squads: Array[SimSquad], preparation: CampaignState = null
) -> void:
	var siege := world.siege
	if siege == null:
		return
	if preparation != null or siege.phase != SiegeBattle.Phase.ASSAULT:
		forget(&"siege")
	elif not due(
		&"siege", [panel, world, siege, world.tick, squads.duplicate(), panel.refresh_key()]
	):
		return
	var gold := preparation.gold if preparation != null else -1
	panel.update_scenario(world, squads, preparation != null, gold, preparation)
