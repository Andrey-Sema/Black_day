class_name PurchaseService
extends RefCounted
## In-game purchases on Google Play, from the purchase sheet to the item in the player's vault.
## Reliability:
## - The connection to Play is retried with growing pauses (RETRY_SECONDS), forever.
## - Every start, reconnect and return to the app asks Play what the player owns, so a
##   purchase interrupted by a crash, a lost network or a killed app is finished later.
## - A purchase is granted once (RewardVault claim keyed on its token), and only then
##   consumed (consumables) or acknowledged (the rest). Play refunds a purchase that is not
##   acknowledged within three days, so nothing is acknowledged before the player has it, and
##   a failed acknowledgement is retried until it goes through.
## Protection:
## - Pending purchases (cash, slow cards) give nothing until they are paid.
## - Every purchase passes PurchaseVerifier (Google's signature, package, product, account),
##   then the optional [member server_check]. What it gives comes from the catalog, never from
##   the store's answer.
## - While IntegrityGuard sees a cheat tool, purchases are neither granted nor refused: they
##   wait (unacknowledged) for a clean session.
## Logging: channel "store"; purchases appear by PlayPurchase.tag(), never by token or order id.

signal state_changed(state: State)
signal products_changed
signal granted(product_id: String, grant: Dictionary)
signal pending(product_id: String)
signal failed(product_id: String, reason: String)
signal cancelled(product_id: String)

enum State { OFF, CONNECTING, READY, WAITING }
enum Buy { STARTED, NOT_READY, UNKNOWN_PRODUCT, NOT_LISTED, BUSY, OWNED, UNTRUSTED, FAILED }

## Pauses before reconnecting, one after another; the last repeats.
const RETRY_SECONDS: PackedFloat32Array = [2.0, 5.0, 15.0, 60.0, 300.0]
## Unfinished work (a failed acknowledgement, a failed product query) is retried after this.
const REQUERY_SECONDS: float = 30.0
## A purchase sheet with no answer for this long no longer blocks the next purchase.
const FLOW_TIMEOUT_SECONDS: float = 600.0
## More of one consumable in one purchase is refused (Play's multi-quantity is off by default).
const MAX_QUANTITY: int = 10

var state: State = State.OFF
var backend: BillingBackend
var catalog: MonetizationCatalog
var vault: RewardVault
var verifier: PurchaseVerifier
## Optional second opinion, e.g. a server asking the Play Developer API:
## func(purchase: PlayPurchase, done: Callable) that later calls done.call(valid: bool,
## reason: String). Unset: the device check decides.
var server_check: Callable
## func() -> bool: false while a cheat tool is seen (IntegrityGuard.is_clean).
var integrity_ok: Callable
## func() -> float: seconds, monotonic (tests drive it by hand).
var clock: Callable
## func() -> int: unix time for the claim records.
var wall_clock: Callable

var _details: Dictionary[String, Dictionary] = {}
var _attempt: int = 0
var _retry_at: float = -1.0
var _requery_at: float = -1.0
var _flow_product: String = ""
var _flow_until: float = 0.0
var _checking: Dictionary[String, bool] = {}


func _init(
	p_backend: BillingBackend,
	p_catalog: MonetizationCatalog,
	p_vault: RewardVault,
	p_verifier: PurchaseVerifier
) -> void:
	backend = p_backend
	catalog = p_catalog
	vault = p_vault
	verifier = p_verifier
	integrity_ok = func() -> bool: return true
	clock = func() -> float: return Time.get_ticks_msec() / 1000.0
	wall_clock = func() -> int: return int(Time.get_unix_time_from_system())
	backend.connected.connect(_on_connected)
	backend.disconnected.connect(_on_disconnected)
	backend.connect_failed.connect(_on_connect_failed)
	backend.products_received.connect(_on_products)
	backend.purchases_received.connect(_on_purchases)
	backend.finished.connect(_on_finished)


func start() -> void:
	if not backend.is_available():
		Log.info("store", "purchases off: %s" % backend.describe())
		return
	if not verifier.is_configured():
		Log.warn("store", "no Play licensing key: purchases will be refused (MONETIZATION.md)")
	Log.info("store", "connecting to %s" % backend.describe())
	_set_state(State.CONNECTING)
	backend.start()


## Called every frame by the owner: reconnects, retries, expires a stuck purchase sheet.
func poll() -> void:
	var now := _now()
	if state == State.WAITING and now >= _retry_at:
		Log.info("store", "reconnecting (attempt %d)" % (_attempt + 1))
		_set_state(State.CONNECTING)
		backend.start()
	if state == State.READY and _requery_at >= 0.0 and now >= _requery_at:
		_requery_at = -1.0
		_refresh()
	if not _flow_product.is_empty() and now >= _flow_until:
		Log.warn("store", "no answer to the purchase of %s: sheet released" % _flow_product)
		_flow_product = ""


## The app came back to the front: Play may have finished purchases meanwhile.
func on_resume() -> void:
	if state == State.READY:
		backend.query_purchases()


func is_ready() -> bool:
	return state == State.READY


## The store's description of [param product_id] (price text and so on), {} until Play sent it.
func details(product_id: String) -> Dictionary:
	return _details[product_id].duplicate() if _details.has(product_id) else {}


## Opens the purchase sheet for [param product_id]. The result arrives as a signal.
func buy(product_id: String) -> Buy:
	var result := _buy_problem(product_id)
	if result != Buy.STARTED:
		Log.info("store", "purchase of %s not started: %s" % [product_id, Buy.keys()[result]])
		return result
	var code := backend.launch(product_id)
	if code != BillingBackend.CODE_OK:
		Log.warn("store", "sheet for %s: %s" % [product_id, BillingBackend.code_name(code)])
		return Buy.FAILED
	Log.info("store", "purchase sheet opened for %s" % product_id)
	_flow_product = product_id
	_flow_until = _now() + FLOW_TIMEOUT_SECONDS
	return Buy.STARTED


func _buy_problem(product_id: String) -> Buy:
	if state != State.READY:
		return Buy.NOT_READY
	if catalog.product(product_id).is_empty():
		return Buy.UNKNOWN_PRODUCT
	if not _details.has(product_id):
		return Buy.NOT_LISTED
	if not _flow_product.is_empty():
		return Buy.BUSY
	if _already_owned(product_id):
		return Buy.OWNED
	return Buy.STARTED if _clean() else Buy.UNTRUSTED


## A non-consumable that grants an item the player already has (ownership is kept by item).
func _already_owned(product_id: String) -> bool:
	if catalog.is_consumable(product_id):
		return false
	var grant: Variant = catalog.product(product_id).get("grant")
	if not grant is Dictionary:
		return false
	var item: Dictionary = grant
	return str(item.get("kind", "")) == "item" and vault.owns(str(item.get("id", "")))


func _on_connected() -> void:
	Log.info("store", "connected")
	_attempt = 0
	_set_state(State.READY)
	backend.set_account(verifier.account)
	_refresh()


func _refresh() -> void:
	var ids := catalog.product_ids()
	if not ids.is_empty():
		backend.query_products(ids)
	backend.query_purchases()


func _on_disconnected() -> void:
	Log.warn("store", "disconnected")
	_schedule_retry()


func _on_connect_failed(code: int, message: String) -> void:
	Log.warn("store", "connection failed: %s %s" % [BillingBackend.code_name(code), message])
	_schedule_retry()


func _schedule_retry() -> void:
	var pause := RETRY_SECONDS[mini(_attempt, RETRY_SECONDS.size() - 1)]
	_attempt += 1
	_retry_at = _now() + pause
	_flow_product = ""
	_set_state(State.WAITING)


func _on_products(code: int, list: Array) -> void:
	if code != BillingBackend.CODE_OK:
		Log.warn("store", "product query: %s" % BillingBackend.code_name(code))
		_requery_at = _now() + REQUERY_SECONDS
		return
	for item: Variant in list:
		if not item is Dictionary:
			continue
		var data: Dictionary = item
		var id := str(data.get("product_id", ""))
		if not catalog.product(id).is_empty():
			_details[id] = data.duplicate(true)
	var missing := PackedStringArray()
	for wanted in catalog.product_ids():
		if not _details.has(wanted):
			missing.append(wanted)
	if not missing.is_empty():
		Log.warn("store", "not listed in Play Console: %s" % ", ".join(missing))
	products_changed.emit()


func _on_purchases(code: int, purchases: Array, from_flow: bool) -> void:
	var product := _flow_product if from_flow else ""
	if from_flow:
		_flow_product = ""
	if code == BillingBackend.CODE_OK:
		for item: Variant in purchases:
			if item is PlayPurchase:
				_take(item as PlayPurchase)
	elif code == BillingBackend.CODE_USER_CANCELED:
		Log.info("store", "purchase of %s cancelled by the player" % product)
		cancelled.emit(product)
	elif code == BillingBackend.CODE_ITEM_ALREADY_OWNED:
		Log.info("store", "%s is already owned: asking Play for it" % product)
		backend.query_purchases()
	else:
		Log.warn("store", "purchases (%s): %s" % [product, BillingBackend.code_name(code)])
		if from_flow:
			failed.emit(product, BillingBackend.code_name(code))
		_requery_at = _now() + REQUERY_SECONDS


## One purchase reported by Play: grant it once, then settle it with Play.
func _take(purchase: PlayPurchase) -> void:
	var product := catalog.product(purchase.product_id())
	if purchase.token.is_empty() or product.is_empty():
		Log.warn("store", "a purchase of something not sold here (%s): ignored" % purchase.tag())
		return
	if purchase.state == PlayPurchase.State.PENDING:
		Log.info("store", "%s is pending payment" % purchase.tag())
		pending.emit(purchase.product_id())
		return
	if purchase.state != PlayPurchase.State.PURCHASED:
		Log.warn("store", "%s is in an unknown state: ignored" % purchase.tag())
		return
	if vault.has_claim(purchase.key()):
		_settle(purchase)
	elif not _checking.has(purchase.key()):
		_verify(purchase, product)


## Checks a new purchase on the device, then (when set) on the server, then grants it.
func _verify(purchase: PlayPurchase, product: Dictionary) -> void:
	if not _clean():
		Log.warn("store", "%s waits: a cheat tool is active" % purchase.tag())
		return
	if verifier.check(purchase, product) != PurchaseVerifier.Verdict.VALID:
		Log.warn("store", "%s refused: %s" % [purchase.tag(), verifier.reason])
		failed.emit(purchase.product_id(), "verification")
		return
	if not server_check.is_valid():
		_grant(purchase)
		return
	_checking[purchase.key()] = true
	server_check.call(purchase, _on_server_verdict.bind(purchase))


func _on_server_verdict(valid: bool, reason: String, purchase: PlayPurchase) -> void:
	_checking.erase(purchase.key())
	if not valid:
		Log.warn("store", "%s refused by the server: %s" % [purchase.tag(), reason])
		failed.emit(purchase.product_id(), "server")
		return
	_grant(purchase)


func _grant(purchase: PlayPurchase) -> void:
	var id := purchase.product_id()
	var planned: Dictionary = catalog.product(id)["grant"]
	var grant := planned.duplicate()
	if catalog.is_consumable(id):
		if purchase.quantity < 1 or purchase.quantity > MAX_QUANTITY:
			Log.warn("store", "%s: quantity %d refused" % [purchase.tag(), purchase.quantity])
			failed.emit(id, "quantity")
			return
		grant["amount"] = DataConvert.to_int(grant["amount"]) * purchase.quantity
	var result := vault.claim(purchase.key(), "purchase", id, grant, _unix())
	if result == RewardVault.Claim.GRANTED:
		Log.info("store", "%s granted %s" % [purchase.tag(), JSON.stringify(grant)])
		granted.emit(id, grant)
		_settle(purchase)
	elif result == RewardVault.Claim.DUPLICATE:
		_settle(purchase)
	elif result == RewardVault.Claim.WRITE_FAILED:
		Log.error("store", "%s: the vault could not be saved, will retry" % purchase.tag())
		_requery_at = _now() + REQUERY_SECONDS
	else:
		Log.warn("store", "%s: the grant was refused by the vault" % purchase.tag())
		failed.emit(id, "grant")


## Consumes (so it can be bought again) or acknowledges a granted purchase.
func _settle(purchase: PlayPurchase) -> void:
	if catalog.is_consumable(purchase.product_id()):
		backend.consume(purchase.token)
	elif not purchase.acknowledged:
		backend.acknowledge(purchase.token)


func _on_finished(token: String, code: int, consumed: bool) -> void:
	var what := "consumed" if consumed else "acknowledged"
	var tag := token.sha256_text().left(10)
	if code == BillingBackend.CODE_OK:
		Log.info("store", "purchase #%s %s" % [tag, what])
		return
	Log.warn("store", "purchase #%s not %s: %s" % [tag, what, BillingBackend.code_name(code)])
	_requery_at = _now() + REQUERY_SECONDS


func _clean() -> bool:
	return DataConvert.to_bool(integrity_ok.call(), false) and not vault.tampered()


func _set_state(next: State) -> void:
	if next != state:
		state = next
		state_changed.emit(next)


func _now() -> float:
	return DataConvert.to_float(clock.call())


func _unix() -> int:
	return DataConvert.to_int(wall_clock.call())
