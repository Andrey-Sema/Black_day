class_name UiSounds
extends Node
## Interface sounds: a soft click for every button of the HUD (buttons added later included)
## hammer knocks when fortifications are ordered and wings when a click startles the birds of
## the countryside. Silent in headless runs.

const CLICK := preload("res://assets/audio/ui_click.ogg")
const BUILD := preload("res://assets/audio/ui_build.ogg")
const FLUTTER := preload("res://assets/audio/flutter.ogg")

var audible: bool = true
var clicks: int = 0
var _root: Node
var _player := AudioStreamPlayer.new()
var _work := AudioStreamPlayer.new()


func _ready() -> void:
	audible = DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
	_player.volume_db = -20.0
	_work.volume_db = -8.0
	_player.bus = GameOptions.EFFECTS_BUS
	_work.bus = GameOptions.EFFECTS_BUS
	add_child(_player)
	add_child(_work)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	for player: AudioStreamPlayer in [_player, _work]:
		player.stop()
		player.stream = null


## Clicks for every button under [param root], now and later.
func watch(root: Node) -> void:
	_root = root
	for node in root.find_children("*", "BaseButton", true, false):
		_hook(node)
	get_tree().node_added.connect(_on_node_added)


func click() -> void:
	clicks += 1
	_play(_player, CLICK)


func build() -> void:
	_play(_work, BUILD)


func flutter() -> void:
	_play(_work, FLUTTER)


func _on_node_added(node: Node) -> void:
	if node is BaseButton and _root != null and _root.is_ancestor_of(node):
		_hook(node)


func _hook(node: Node) -> void:
	var button := node as BaseButton
	if not button.pressed.is_connected(click):
		button.pressed.connect(click)


func _play(player: AudioStreamPlayer, sound: AudioStream) -> void:
	if not audible:
		return
	player.stream = sound
	player.play()
