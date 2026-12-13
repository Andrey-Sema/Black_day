extends Node
## Autoload "Monetization": starts the store code (MonetizationHub) as its child [member hub].
## The hub script is loaded only when the game runs with a window: headless runs (tests,
## record checks, tools) never load the purchase and ad code at all.
## Game code: [code]var store := Monetization.hub as MonetizationHub[/code] (null when off).

const HUB_PATH: String = "res://src/core/monetization/monetization_hub.gd"

var hub: Node = null


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var script := load(HUB_PATH) as GDScript
	if script == null:
		Log.error("store", "cannot load %s: purchases and ads stay off" % HUB_PATH)
		return
	hub = script.new() as Node
	hub.name = "Hub"
	add_child(hub)
