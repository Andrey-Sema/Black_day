class_name StrategicRetinueText
extends RefCounted
## The stable squad identity, authored unit tier, and strategic recovery dates.
## These helpers only format the snapshot/facade readback.


static func squad(row: Dictionary, db: GameDB = null) -> String:
	var kind := StringName(str(row.get("kind", "")))
	var title := UiText.unit(kind)
	var options := row.get("options", {}) as Dictionary
	var label := str(row.get("name", options.get("name", "")))
	if not label.is_empty():
		title = "%s · %s" % [label, title]
	var tier := DataConvert.to_int(row.get("tier", 0))
	if tier == 0 and db != null and db.has_unit(kind):
		tier = db.get_unit(kind).tier
	var text := (
		TranslationServer.translate("%s #%d · tier %d · XP %d")
		% [title, row["id"], tier, row.get("xp", 0)]
	)
	var wounds := row.get("wounded", []) as Array
	text += (
		"\n"
		+ TranslationServer.translate("%d fit / %d wounded") % [row.get("fit", 0), wounds.size()]
	)
	if not wounds.is_empty():
		var dates := PackedStringArray()
		for day: Variant in wounds:
			dates.append(str(DataConvert.to_int(day)))
		text += "\n" + TranslationServer.translate("Recovery days: %s") % ", ".join(dates)
	if DataConvert.to_bool(row.get("training_locked", false)):
		text += "\n" + TranslationServer.translate("Unavailable during training")
	return text
