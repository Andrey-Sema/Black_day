class_name WallPassageIndex
extends RefCounted
## Indices only (no references back into the wall). Sorted by section id to preserve
## the original tie-break. Updated only when a section's passability actually changes.

var indices := PackedInt32Array()


func change(section: int, open: bool) -> void:
	var slot := indices.bsearch(section)
	var exists := slot < indices.size() and indices[slot] == section
	if open and not exists:
		indices.insert(slot, section)
	elif not open and exists:
		indices.remove_at(slot)
