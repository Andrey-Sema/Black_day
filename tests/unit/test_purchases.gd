extends TestCase
## PurchaseService against a stand-in Google Play: a purchase is granted once, only when
## Google's signature and the signed data match, and only then consumed or acknowledged.
## The RSA key pair here plays the part of the app's Play licensing key.

const DIR: String = "user://monetization-test"
const PACKAGE: String = "com.blackday.siege"
const ACCOUNT: String = "account-hash"
const OK_CODE: int = BillingBackend.CODE_OK
const PRODUCTS: Array = [
	{
		"id": "gems.small",
		"type": "consumable",
		"grant": {"kind": "currency", "id": "gems", "amount": 100},
	},
	{"id": "banner_pack", "type": "non_consumable", "grant": {"kind": "item", "id": "banners"}},
]

var private_key: CryptoKey
var store: FakeBillingBackend
var service: PurchaseService
var vault: RewardVault
var probe: MonetizationProbe


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(file))
	private_key = Crypto.new().generate_rsa(1024)
	probe = MonetizationProbe.new()
	_build()


func _build(key: bool = true) -> void:
	var text := JSON.stringify({"version": 1, "products": PRODUCTS})
	var catalog := MonetizationCatalog.parse(text)
	assert_empty(catalog.errors)
	vault = RewardVault.open(DIR.path_join("rewards.json"), DIR.path_join("journal.json"))
	var verifier := PurchaseVerifier.new()
	verifier.package = PACKAGE
	verifier.account = ACCOUNT
	if key:
		verifier.set_key(private_key.save_to_string(true))
	store = FakeBillingBackend.new()
	service = PurchaseService.new(store, catalog, vault, verifier)
	service.clock = probe.time
	service.wall_clock = probe.unix_time
	service.integrity_ok = probe.is_clean
	service.granted.connect(probe.on_granted)
	service.failed.connect(probe.on_failed)
	service.cancelled.connect(probe.on_cancelled)


func _connect() -> void:
	service.start()
	store.connected.emit()
	store.list_products(PackedStringArray(["gems.small", "banner_pack"]))


func _sign(text: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA1)
	context.update(text.to_utf8_buffer())
	var signature := Crypto.new().sign(HashingContext.HASH_SHA1, context.finish(), private_key)
	return Marshalls.raw_to_base64(signature)


## A purchase as Play reports it; [param signed] overrides fields of the signed data only.
func _purchase(product: String, token: String, signed: Dictionary = {}) -> PlayPurchase:
	var purchase := PlayPurchase.new()
	purchase.token = token
	purchase.package = PACKAGE
	purchase.product_ids = PackedStringArray([product])
	purchase.state = PlayPurchase.State.PURCHASED
	var data := {
		"packageName": PACKAGE,
		"productId": product,
		"purchaseToken": token,
		"purchaseState": 0,
		"obfuscatedAccountId": ACCOUNT,
	}
	data.merge(signed, true)
	purchase.original_json = JSON.stringify(data)
	purchase.signature = _sign(purchase.original_json)
	return purchase


func _report(purchases: Array, from_flow: bool = false) -> void:
	store.purchases_received.emit(OK_CODE, purchases, from_flow)


func test_genuine_purchase_is_granted_once_then_consumed() -> void:
	_connect()
	assert_eq(store.account, ACCOUNT, "the hashed account goes with every purchase")
	assert_eq(store.purchase_queries, 1, "unfinished purchases are asked for on connect")
	assert_eq(service.buy("gems.small"), PurchaseService.Buy.STARTED)
	assert_eq(service.buy("gems.small"), PurchaseService.Buy.BUSY, "one sheet at a time")
	_report([_purchase("gems.small", "token-1")], true)
	assert_eq(vault.balance("gems"), 100)
	assert_eq(store.consumed, PackedStringArray(["token-1"]))
	_report([_purchase("gems.small", "token-1")])
	assert_eq(vault.balance("gems"), 100, "a purchase reported twice is granted once")
	assert_eq(probe.granted, ["gems.small"] as Array[String])
	assert_eq(store.consumed.size(), 2, "consuming is retried until Play forgets the purchase")


func test_non_consumable_is_acknowledged_and_owned() -> void:
	_connect()
	_report([_purchase("banner_pack", "token-2")])
	assert_true(vault.owns("banners"))
	assert_eq(store.acknowledged, PackedStringArray(["token-2"]))
	assert_eq(service.buy("banner_pack"), PurchaseService.Buy.OWNED)


func test_pending_purchase_gives_nothing_until_paid() -> void:
	_connect()
	var waiting := _purchase("gems.small", "token-3")
	waiting.state = PlayPurchase.State.PENDING
	_report([waiting])
	assert_eq(vault.balance("gems"), 0)
	assert_true(store.consumed.is_empty() and store.acknowledged.is_empty())
	_report([_purchase("gems.small", "token-3")])
	assert_eq(vault.balance("gems"), 100, "granted once the payment went through")


func test_forged_or_swapped_purchases_are_refused() -> void:
	_connect()
	var forged := _purchase("gems.small", "token-4")
	forged.signature = Marshalls.raw_to_base64("not a signature".to_utf8_buffer())
	var swapped := _purchase("gems.small", "token-5", {"productId": "banner_pack"})
	var stranger := _purchase("gems.small", "token-6", {"obfuscatedAccountId": "someone"})
	var other_app := _purchase("gems.small", "token-7", {"packageName": "com.other"})
	var unpaid := _purchase("gems.small", "token-8", {"purchaseState": 4})
	var copied := _purchase("gems.small", "token-9")
	copied.token = "token-10"
	_report([forged, swapped, stranger, other_app, unpaid, copied])
	assert_eq(vault.balance("gems"), 0)
	assert_eq(probe.refusals.size(), 6, str(probe.refusals))
	assert_true(store.consumed.is_empty(), "refused purchases are never consumed (Play refunds)")


func test_without_a_licensing_key_nothing_is_granted() -> void:
	_build(false)
	_connect()
	_report([_purchase("gems.small", "token-11")])
	assert_eq(vault.balance("gems"), 0)
	assert_true(store.consumed.is_empty())


func test_unfinished_purchase_is_finished_after_a_restart() -> void:
	_connect()
	_report([_purchase("banner_pack", "token-12")])
	_build()
	_connect()
	var again := _purchase("banner_pack", "token-12")
	again.acknowledged = false
	_report([again])
	assert_true(vault.owns("banners"))
	assert_eq(probe.granted.size(), 1, "the restart did not grant it again")
	assert_eq(store.acknowledged, PackedStringArray(["token-12"]), "but acknowledged it again")


func test_failed_acknowledgement_is_retried() -> void:
	_connect()
	_report([_purchase("banner_pack", "token-13")])
	var queries := store.purchase_queries
	store.finished.emit("token-13", BillingBackend.CODE_SERVICE_UNAVAILABLE, false)
	probe.now += PurchaseService.REQUERY_SECONDS + 1.0
	service.poll()
	assert_eq(store.purchase_queries, queries + 1, "Play is asked again for the purchase")


func test_reconnects_with_growing_pauses() -> void:
	service.start()
	assert_eq(store.starts, 1)
	store.connect_failed.emit(BillingBackend.CODE_SERVICE_UNAVAILABLE, "down")
	assert_eq(service.state, PurchaseService.State.WAITING)
	probe.now += 1.0
	service.poll()
	assert_eq(store.starts, 1, "waits before trying again")
	probe.now += 1.5
	service.poll()
	assert_eq(store.starts, 2)
	store.disconnected.emit()
	probe.now += 3.0
	service.poll()
	assert_eq(store.starts, 2, "the second pause is longer")
	probe.now += 3.0
	service.poll()
	assert_eq(store.starts, 3)
	store.connected.emit()
	assert_true(service.is_ready())


func test_cheat_tool_makes_purchases_wait() -> void:
	_connect()
	probe.clean = false
	assert_eq(service.buy("gems.small"), PurchaseService.Buy.UNTRUSTED)
	_report([_purchase("gems.small", "token-14")])
	assert_eq(vault.balance("gems"), 0, "not granted while a cheat tool runs")
	assert_true(store.consumed.is_empty(), "and not consumed, so it is not lost either")
	probe.clean = true
	_report([_purchase("gems.small", "token-14")])
	assert_eq(vault.balance("gems"), 100)


func test_server_check_decides_last() -> void:
	_connect()
	var pending_checks: Array[Callable] = []
	service.server_check = func(_bought: PlayPurchase, done: Callable) -> void:
		pending_checks.append(done)
	_report([_purchase("gems.small", "token-15"), _purchase("gems.small", "token-16")])
	assert_eq(pending_checks.size(), 2)
	assert_eq(vault.balance("gems"), 0, "nothing before the server answers")
	pending_checks[0].call(false, "unknown token")
	pending_checks[1].call(true, "")
	assert_eq(vault.balance("gems"), 100)
	assert_eq(probe.refusals, ["gems.small:server"] as Array[String])


func test_cancel_and_quantity() -> void:
	_connect()
	service.buy("gems.small")
	store.purchases_received.emit(BillingBackend.CODE_USER_CANCELED, [], true)
	assert_eq(probe.cancelled, ["gems.small"] as Array[String])
	assert_eq(service.buy("gems.small"), PurchaseService.Buy.STARTED, "the sheet is free again")
	var three := _purchase("gems.small", "token-17")
	three.quantity = 3
	var too_many := _purchase("gems.small", "token-18")
	too_many.quantity = PurchaseService.MAX_QUANTITY + 1
	_report([three, too_many], true)
	assert_eq(vault.balance("gems"), 300)


func test_buy_needs_a_connection_and_a_listed_product() -> void:
	assert_eq(service.buy("gems.small"), PurchaseService.Buy.NOT_READY)
	service.start()
	store.connected.emit()
	assert_eq(service.buy("gems.small"), PurchaseService.Buy.NOT_LISTED)
	assert_eq(service.buy("gems.large"), PurchaseService.Buy.UNKNOWN_PRODUCT)
	store.launch_code = BillingBackend.CODE_BILLING_UNAVAILABLE
	store.list_products(PackedStringArray(["gems.small"]))
	assert_eq(service.buy("gems.small"), PurchaseService.Buy.FAILED)
