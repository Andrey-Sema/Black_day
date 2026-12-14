class_name BillingBackend
extends RefCounted
## The store PurchaseService talks to. This base class is the store that is not there (a
## desktop build, a phone without the billing plugin): it is never available and does nothing.
## PlayBillingBackend talks to Google Play; tests use a fake from tests/. There is no fake store
## in the game itself, so no build can be talked into "buying" for free.
## Results arrive as signals, on the main thread, in any order and possibly more than once.

signal connected
signal disconnected
signal connect_failed(code: int, message: String)
## [param details]: one Dictionary per product, as the plugin gives it.
signal products_received(code: int, details: Array)
## [param purchases]: PlayPurchase objects. [param from_flow] is true for the answer to a
## purchase flow, false for a query of what the player owns.
signal purchases_received(code: int, purchases: Array, from_flow: bool)
## The answer to acknowledge() or consume() of the purchase with [param token].
signal finished(token: String, code: int, consumed: bool)

## Google Play Billing response codes (BillingClient.BillingResponseCode).
const CODE_OK: int = 0
const CODE_USER_CANCELED: int = 1
const CODE_SERVICE_UNAVAILABLE: int = 2
const CODE_BILLING_UNAVAILABLE: int = 3
const CODE_ITEM_UNAVAILABLE: int = 4
const CODE_DEVELOPER_ERROR: int = 5
const CODE_ERROR: int = 6
const CODE_ITEM_ALREADY_OWNED: int = 7
const CODE_ITEM_NOT_OWNED: int = 8
const CODE_NETWORK_ERROR: int = 12
const CODE_SERVICE_DISCONNECTED: int = -1


func is_available() -> bool:
	return false


## A short name for the log.
func describe() -> String:
	return "no store"


func start() -> void:
	pass


## The hashed account id Google Play uses against fraud (never the install id itself).
func set_account(_account_hash: String) -> void:
	pass


func query_products(_ids: PackedStringArray) -> void:
	pass


func query_purchases() -> void:
	pass


## Opens the purchase sheet; the answer is the response code of starting it.
func launch(_product_id: String) -> int:
	return CODE_BILLING_UNAVAILABLE


func acknowledge(_token: String) -> void:
	pass


func consume(_token: String) -> void:
	pass


## A readable name of a response code for the log.
static func code_name(code: int) -> String:
	var names := {
		CODE_OK: "OK",
		CODE_USER_CANCELED: "USER_CANCELED",
		CODE_SERVICE_UNAVAILABLE: "SERVICE_UNAVAILABLE",
		CODE_BILLING_UNAVAILABLE: "BILLING_UNAVAILABLE",
		CODE_ITEM_UNAVAILABLE: "ITEM_UNAVAILABLE",
		CODE_DEVELOPER_ERROR: "DEVELOPER_ERROR",
		CODE_ERROR: "ERROR",
		CODE_ITEM_ALREADY_OWNED: "ITEM_ALREADY_OWNED",
		CODE_ITEM_NOT_OWNED: "ITEM_NOT_OWNED",
		CODE_NETWORK_ERROR: "NETWORK_ERROR",
		CODE_SERVICE_DISCONNECTED: "SERVICE_DISCONNECTED",
	}
	return "%s (%d)" % [names.get(code, "CODE"), code]
