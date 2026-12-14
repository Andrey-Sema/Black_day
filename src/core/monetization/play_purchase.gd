class_name PlayPurchase
extends RefCounted
## One purchase as Google Play reports it, with typed fields. The token is the purchase's
## identity: the vault keys a grant on its SHA-256 ([method key]), and the log only ever shows
## [method tag], never the token or the order id.

enum State { UNKNOWN, PURCHASED, PENDING }

var token: String = ""
var order_id: String = ""
var package: String = ""
var product_ids: PackedStringArray = []
var state: State = State.UNKNOWN
var acknowledged: bool = false
var quantity: int = 1
## The signed purchase data (JSON text) and its signature (base64), checked by PurchaseVerifier.
var original_json: String = ""
var signature: String = ""


## Reads a purchase dictionary of the billing plugin; [param purchased] and [param pending]
## are the plugin's numbers for those states.
static func parse(data: Dictionary, purchased: int, pending: int) -> PlayPurchase:
	var purchase := PlayPurchase.new()
	purchase.token = str(data.get("purchase_token", ""))
	purchase.order_id = str(data.get("order_id", ""))
	purchase.package = str(data.get("package_name", ""))
	purchase.product_ids = _strings(data.get("product_ids"))
	var number := DataConvert.to_int(data.get("purchase_state"), -1)
	if number == purchased:
		purchase.state = State.PURCHASED
	elif number == pending:
		purchase.state = State.PENDING
	purchase.acknowledged = DataConvert.to_bool(data.get("is_acknowledged"))
	purchase.quantity = DataConvert.to_int(data.get("quantity"), 1)
	purchase.original_json = str(data.get("original_json", ""))
	purchase.signature = str(data.get("signature", ""))
	return purchase


## The claim key of this purchase in RewardVault.
func key() -> String:
	return token.sha256_text()


## The single product of the purchase; "" when there is none or several (not sold here).
func product_id() -> String:
	return product_ids[0] if product_ids.size() == 1 else ""


## A safe name for the log: the product and the start of the key, nothing to replay.
func tag() -> String:
	return "%s#%s" % [product_id() if not product_id().is_empty() else "?", key().left(10)]


static func _strings(value: Variant) -> PackedStringArray:
	var result := PackedStringArray()
	if value is PackedStringArray:
		result = value
	elif value is Array:
		for item: Variant in value as Array:
			result.append(str(item))
	return result
