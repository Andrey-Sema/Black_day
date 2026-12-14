class_name PlayBillingBackend
extends BillingBackend
## Google Play Billing through the official Godot plugin (godot-google-play-billing 3.x,
## Play Billing Library 9; installed into addons/GodotGooglePlayBilling for a store build,
## docs/release/MONETIZATION.md). The plugin's BillingClient is found by name (PluginClass):
## without the plugin, or with one whose API differs, this backend is simply not available.

const CLIENT_CLASS: String = "BillingClient"
const NEEDED: PackedStringArray = [
	"start_connection",
	"query_product_details",
	"query_purchases",
	"purchase",
	"acknowledge_purchase",
	"consume_purchase",
]
const SIGNALS: PackedStringArray = [
	"connected",
	"disconnected",
	"connect_error",
	"query_product_details_response",
	"query_purchases_response",
	"on_purchase_updated",
	"acknowledge_purchase_response",
	"consume_purchase_response",
]

var _client: Object
var _purchased: int = 1
var _pending: int = 2
var _inapp: int = 0


## The backend, or null when the plugin is missing or not the expected version.
static func create() -> PlayBillingBackend:
	if OS.get_name() != "Android":
		return null
	var script := PluginClass.find(CLIENT_CLASS)
	if not PluginClass.has_functions(script, NEEDED):
		if script != null:
			Log.error("store", "the billing plugin's API is not the expected one (3.x)")
		return null
	var backend := PlayBillingBackend.new()
	if not backend.attach(script):
		Log.error("store", "the billing plugin lacks the expected signals (3.x)")
		return null
	return backend


func attach(script: GDScript) -> bool:
	_client = script.new()
	for wanted in SIGNALS:
		if not _client.has_signal(wanted):
			return false
	_purchased = PluginClass.enum_value(script, "PurchaseState", "PURCHASED", 1)
	_pending = PluginClass.enum_value(script, "PurchaseState", "PENDING", 2)
	_inapp = PluginClass.enum_value(script, "ProductType", "INAPP", 0)
	_client.connect("connected", connected.emit)
	_client.connect("disconnected", disconnected.emit)
	_client.connect("connect_error", _on_connect_error)
	_client.connect("query_product_details_response", _on_products)
	_client.connect("query_purchases_response", _on_purchases.bind(false))
	_client.connect("on_purchase_updated", _on_purchases.bind(true))
	_client.connect("acknowledge_purchase_response", _on_finished.bind(false))
	_client.connect("consume_purchase_response", _on_finished.bind(true))
	return true


func is_available() -> bool:
	return _client != null


func describe() -> String:
	return "Google Play Billing"


func start() -> void:
	_client.call("start_connection")


func set_account(account_hash: String) -> void:
	if _client.has_method("set_obfuscated_account_id"):
		_client.call("set_obfuscated_account_id", account_hash)


func query_products(ids: PackedStringArray) -> void:
	_client.call("query_product_details", ids, _inapp)


func query_purchases() -> void:
	_client.call("query_purchases", _inapp)


func launch(product_id: String) -> int:
	var started: Variant = _client.call("purchase", product_id)
	if started is Dictionary:
		return DataConvert.to_int((started as Dictionary).get("response_code"), CODE_ERROR)
	return CODE_ERROR


func acknowledge(token: String) -> void:
	_client.call("acknowledge_purchase", token)


func consume(token: String) -> void:
	_client.call("consume_purchase", token)


func _on_connect_error(code: Variant, message: Variant) -> void:
	connect_failed.emit(DataConvert.to_int(code, CODE_ERROR), str(message))


func _on_products(response: Variant) -> void:
	var data: Dictionary = response if response is Dictionary else {}
	var details: Variant = data.get("product_details", [])
	var list: Array = details if details is Array else []
	products_received.emit(_code(data), list)


func _on_purchases(response: Variant, from_flow: bool) -> void:
	var data: Dictionary = response if response is Dictionary else {}
	var parsed: Array = []
	var list: Variant = data.get("purchases", [])
	if list is Array:
		for item: Variant in list as Array:
			if item is Dictionary:
				parsed.append(PlayPurchase.parse(item as Dictionary, _purchased, _pending))
	purchases_received.emit(_code(data), parsed, from_flow)


func _on_finished(response: Variant, consumed: bool) -> void:
	var data: Dictionary = response if response is Dictionary else {}
	finished.emit(str(data.get("token", "")), _code(data), consumed)


static func _code(data: Dictionary) -> int:
	return DataConvert.to_int(data.get("response_code"), CODE_ERROR)
