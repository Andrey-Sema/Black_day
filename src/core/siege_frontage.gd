extends RefCounted
## Optional in an older display stream; exact current and queued file counts.


static func apply(w: SimWorld, p: Variant) -> bool:
	if not p is PackedFloat64Array:
		return false
	var rows: PackedFloat64Array = p
	if rows.size() % 3:
		return false
	for i in range(0, rows.size(), 3):
		var s := w.get_squad(int(rows[i]))
		var place := int(rows[i + 1])
		var files := int(rows[i + 2])
		if (
			s == null
			or place < 0
			or files < 1
			or files > SiegeSession.MAX_UNITS
			or place > s.order_queue.size()
		):
			return false
		if place == 0:
			s.front_files = files
			s.refresh_formation()
		else:
			s.order_queue[place - 1].front_files = files
	return true


static func record(w: SimWorld, out: PackedInt64Array) -> void:
	var rows := PackedInt64Array()
	for s in w.squads:
		if s.front_files > 0:
			rows.append_array(PackedInt64Array([s.id, 0, s.front_files]))
		for i in s.order_queue.size():
			var files := s.order_queue[i].front_files
			if files > 0:
				rows.append_array(PackedInt64Array([s.id, i + 1, files]))
	if not rows.is_empty():
		out.append_array(PackedInt64Array([0x46524f4e, rows.size() / 3]))
		out.append_array(rows)
