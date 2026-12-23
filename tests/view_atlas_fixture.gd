extends RefCounted
## Generated front and back view atlases for the soldier view tests: written to user://, never
## to assets/. Every cell has its own colour and is lopsided, so a wrong row, frame or a
## mirrored copy shows.

const DIR: String = "user://test_soldier_views/"
const ROOT: String = DIR + "unit_"

## Rows of the atlases install() writes.
static var rows: int = ArmySpriteCatalog.VIEW_ROWS


## Writes "unit_<kind><suffix>_atlas.png" and "_mask.png" and points the catalog at them.
static func install(files: Array[String]) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for stale in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + stale)
	for view_name in files:
		atlas(view_name.ends_with("_back")).save_png(ROOT + view_name + "_atlas.png")
		mask().save_png(ROOT + view_name + "_mask.png")
	ArmySpriteCatalog.set_view_root(ROOT)


static func remove() -> void:
	if DirAccess.dir_exists_absolute(DIR):
		for file in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR + file)
		DirAccess.remove_absolute(DIR)
	ArmySpriteCatalog.set_view_root("")


static func size() -> Vector2i:
	var cells := Vector2i(SliceRig.FRAMES, rows)
	return Vector2i(ArmySpriteCatalog.CELL) * cells


static func atlas(back: bool) -> Image:
	var image := Image.create_empty(size().x, size().y, false, Image.FORMAT_RGBA8)
	var cell := Vector2i(ArmySpriteCatalog.CELL)
	for row in rows:
		for frame in SliceRig.FRAMES:
			var color := Color8(40 + 30 * row, 40 + 30 * frame, 200 if back else 90)
			var at := Vector2i(frame, row) * cell
			image.fill_rect(Rect2i(at + Vector2i(40, 60), Vector2i(30, 61)), color)
	return image


static func mask() -> Image:
	var image := Image.create_empty(size().x, size().y, false, Image.FORMAT_RGBA8)
	var cell := Vector2i(ArmySpriteCatalog.CELL)
	for row in rows:
		for frame in SliceRig.FRAMES:
			var at := Vector2i(frame, row) * cell
			image.fill_rect(Rect2i(at + Vector2i(40, 80), Vector2i(30, 20)), Color(1, 0, 0, 1))
	return image
