class_name StallText
extends RefCounted
## Words for the market stall's offers (TownLife) on the keep page: tile titles and card rows.


static func title(offer: Dictionary) -> String:
	var target := str(offer["target"])
	match str(offer["kind"]):
		"mana":
			return _t("Reserved crystals")
		"voucher":
			return (
				TranslationServer.translate("Voucher: %s")
				% TranslationServer.translate(target.capitalize())
			)
		"book":
			return (
				TranslationServer.translate("Book: %s")
				% TranslationServer.translate(target.capitalize())
			)
	return (
		_t("Reserved powder") if DataConvert.to_bool(offer.get("reserved")) else _t("Cheap powder")
	)


## Card rows of stall offer [param index] of [param state]: what it gives.
static func rows(state: CampaignState, db: GameDB, index: int) -> Array:
	if state == null or db == null or index < 0 or index >= state.stall.size():
		return []
	var offer := state.stall[index]
	var town := db.rules.town
	match str(offer["kind"]):
		"voucher":
			return [
				[
					_t("Cheaper"),
					(
						"%d%%"
						% (100 - TownLife.reduced_price(100 - DataConvert.to_int(offer["percent"])))
					)
				]
			]
		"book":
			var stats: Array = offer["stats"]
			var names := PackedStringArray()
			for stat: Variant in stats:
				names.append(_t(str(stat).capitalize()))
			return [
				[_t("Qualities"), " + ".join(names)], [_t("Bonus"), "+%d%%" % town.book_percent]
			]
		"powder":
			return [[_t("Shipment"), str(TownLife.powder_lot_size(state, offer))]]
		"mana":
			return [[_t("Shipment"), str(db.rules.doctrine.market_pack)]]
	return []


static func caption(state: CampaignState, offer: Dictionary) -> String:
	match str(offer.get("kind")):
		"voucher":
			var old := DataConvert.to_int(offer.get("percent"))
			var total := 100 - TownLife.reduced_price(100 - old)
			return _t("Next building: −%d%%") % total
		"book":
			var names := PackedStringArray()
			for stat: Variant in offer.get("stats", []) as Array:
				names.append(_t(str(stat).capitalize()))
			return " + ".join(names)
		"mana":
			return _t("+%d crystals · unlock doctrine ranks") % state.doctrine_rules.market_pack
		_:
			return _t("One shipment: +%d powder") % TownLife.powder_lot_size(state, offer)


static func _t(text: String) -> String:
	return TranslationServer.translate(text)
