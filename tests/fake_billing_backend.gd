class_name FakeBillingBackend
extends BillingBackend
## A Google Play stand-in for tests: records what the service asks and lets the test answer
## through the backend's signals. Never shipped (tests/ is not exported).

var starts: int = 0
var account: String = ""
var product_queries: Array[PackedStringArray] = []
var purchase_queries: int = 0
var launched: PackedStringArray = []
var acknowledged: PackedStringArray = []
var consumed: PackedStringArray = []
var launch_code: int = CODE_OK


func is_available() -> bool:
	return true


func describe() -> String:
	return "fake store"


func start() -> void:
	starts += 1


func set_account(account_hash: String) -> void:
	account = account_hash


func query_products(ids: PackedStringArray) -> void:
	product_queries.append(ids)


func query_purchases() -> void:
	purchase_queries += 1


func launch(product_id: String) -> int:
	launched.append(product_id)
	return launch_code


func acknowledge(token: String) -> void:
	acknowledged.append(token)


func consume(token: String) -> void:
	consumed.append(token)


## Play's answer to a product query listing [param ids].
func list_products(ids: PackedStringArray) -> void:
	var details: Array = []
	for id in ids:
		details.append({"product_id": id, "formatted_price": "1,00 €"})
	products_received.emit(CODE_OK, details)
