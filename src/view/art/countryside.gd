class_name Countryside
extends Node2D
## The scenery around a siege field: kit props laid out by CountrysideLayout, drawn once per
## layout (they do not move), with a CountryLife child for everything that does. The crop
## parcels and the woods themselves are painted by the ground shader from the same plan.

var plan: CountrysideLayout.Plan
var life := CountryLife.new()
var _key: String = ""


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(life)


## Lays out the countryside of [param scene_id] round [param wall] once; returns whether it
## changed (the ground shader then takes the new parcels). [param moat] is the river or hill
## of the fortress layout (FrontArt.moat_for).
func set_scene(
	wall: SiegeFortress, terrain: String, scene_id: String, moat := Vector4.ZERO
) -> bool:
	var key := "%s|%s|%s|%s|%s" % [scene_id, terrain, wall.bounds, wall.gate_index, moat]
	if key == _key and plan != null:
		return false
	_key = key
	plan = CountrysideLayout.compose(wall, terrain, CountryScene.named(scene_id), moat)
	life.take(plan)
	queue_redraw()
	return true


func clear() -> void:
	_key = ""
	plan = null
	life.take(null)
	queue_redraw()


func _draw() -> void:
	if plan == null:
		return
	for item in plan.details:
		var sheet := EnvironmentKit.sheet(item.sheet)
		if sheet != null:
			EnvironmentKit.stamp(self, sheet, item.cell, item.foot, item.size, item.tint)
	for item in plan.items:
		if item.life == "bob" or item.size <= 0.0:
			continue  # boats rock on the water in CountryLife
		var entry := EnvironmentKit.sheet(item.sheet)
		if entry != null:
			EnvironmentKit.stamp(self, entry, item.cell, item.foot, item.size, item.tint)
