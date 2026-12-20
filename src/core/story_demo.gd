extends RefCounted
## The exported demo presents one act of the unchanged campaign graph.

const ACT: int = 1


static func includes(catalog: StoryCatalog, id: String) -> bool:
	var node: Dictionary = catalog.nodes.get(id, {})
	return DataConvert.to_int(node.get("act")) == ACT


static func completed(catalog: StoryCatalog, profile: StoryProfile) -> bool:
	for id: String in profile.completed:
		if not includes(catalog, id):
			continue
		var terminal := true
		for next: String in catalog.next_after(id):
			if includes(catalog, next):
				terminal = false
				break
		if terminal:
			return true
	return false


static func progress(catalog: StoryCatalog, profile: StoryProfile) -> Vector2i:
	var result := Vector2i.ZERO
	for id: String in catalog.order:
		if includes(catalog, id):
			result.y += 1
			result.x += int(id in profile.completed)
	return result
