extends SceneTree
## Writes src/view/art/army_cells.gd (ArmyCells.TABLE) from the soldiers' pictures.
##   godot --headless --path . -s res://tools/art/army_cells.gd

const FILE := "res://src/view/art/army_cells.gd"


func _initialize() -> void:
	var text := FileAccess.get_file_as_string(FILE)
	text = text.left(text.find("const TABLE")) + "const TABLE: Dictionary[StringName, Array] = {\n"
	for kind in kinds():
		text += '\t&"%s": %s,\n' % [kind, ArmySpriteCatalog.measure(kind)]
	var file := FileAccess.open(FILE, FileAccess.WRITE)
	file.store_string(text + "}\n")
	file.close()
	quit()


## Every painted type, look and officer.
static func kinds() -> Array[StringName]:
	var out: Array[StringName] = []
	out.append_array(ArmySpriteCatalog.KINDS.keys())
	out.append_array(ArmySpriteCatalog.LOOKS.keys())
	for officer in ArmySpriteCatalog.OFFICER_KINDS:
		var kind := StringName(ArmySpriteCatalog.OFFICER_PREFIX + officer)
		if ArmySpriteCatalog.painted(kind):
			out.append(kind)
	return out
