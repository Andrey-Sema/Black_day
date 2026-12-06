class_name CampaignArchers
extends RefCounted
## Default posts only. Saved or manual assignments were already mounted before this pass.


static func deploy(world: SimWorld, posts: Dictionary[int, int]) -> void:
	var siege := world.siege
	var wall := siege.fortress
	var cover_west := wall.west_field and not world.commander.raid
	var deployed := 0
	for id in posts:
		var squad := world.get_squad(id)
		var east := wall.segments[posts[id]]
		var guard_west := cover_west and deployed % 3 == 1
		var placed := false
		if guard_west:
			var rear := wall.ring.rear_section_at(east.center())
			if rear != null:
				var modules := WallPlaces.plan(world, squad, rear.index)
				if not modules.is_empty():
					placed = siege.mount(world, squad, wall.segment(modules[0]), 0, modules)
		if not placed:
			place(world, squad, east.index)
		deployed += 1


static func place(
	world: SimWorld, squad: SimSquad, preferred: int, reserved: Dictionary = {}
) -> void:
	var siege := world.siege
	for offset in siege.fortress.segments.size():
		var index := (preferred + offset) % siege.fortress.segments.size()
		var section := siege.fortress.segments[index]
		if section.hp > 0 and not reserved.has(index) and siege.mount(world, squad, section):
			return
