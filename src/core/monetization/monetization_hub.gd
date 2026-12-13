class_name MonetizationHub
extends Node
## The one place the game asks for purchases and rewarded ads (child of the "Monetization"
## autoload, see monetization.gd).
## - Off unless there is something to sell or show: an empty data/monetization.json never
##   connects to Google Play or loads an ad SDK, so the game plays exactly as without it.
## - Off in headless runs (tests, record checks) and wherever the Android plugins are missing
##   (desktop, CI): the base backends simply report "not available".
## - A broken catalog switches both off with an error in the log rather than selling the
##   wrong thing.
## The game reads rewards from [member vault] (balance, owns, spend) and listens to the
## services' signals; the services never touch gameplay themselves. See MONETIZATION.md.

## The plugin adapters are loaded by path only when the catalog needs them: a static reference
## here would keep their scripts alive past exit in every headless run that loads the hub.
const PLAY_BILLING_PATH: String = "res://src/core/monetization/play_billing_backend.gd"
const ADMOB_PATH: String = "res://src/core/monetization/admob_backend.gd"

var catalog: MonetizationCatalog
var vault: RewardVault
var purchases: PurchaseService
var ads: RewardedAdService
## SHA-256 of the install id: the account id sent to Play and AdMob (no personal data).
var account: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		return
	var loaded := MonetizationCatalog.load_file()
	for problem: String in loaded.errors:
		Log.error("store", "monetization catalog: %s" % problem)
	if not loaded.errors.is_empty():
		return
	setup(loaded, RewardVault.open(), ReportBundle.install_id().sha256_text())
	if not vault.trusted:
		Integrity.report("rewards file: %s" % vault.problem)
	purchases.integrity_ok = Integrity.is_clean
	ads.integrity_ok = Integrity.is_clean
	start()


## Builds the services; the backends default to the Android plugins when they are installed.
func setup(
	p_catalog: MonetizationCatalog,
	p_vault: RewardVault,
	p_account: String,
	billing: BillingBackend = null,
	ad_network: AdBackend = null
) -> void:
	catalog = p_catalog
	vault = p_vault
	account = p_account
	if billing == null and not catalog.products.is_empty():
		billing = _adapter(PLAY_BILLING_PATH) as BillingBackend
	if billing == null:
		billing = BillingBackend.new()
	if ad_network == null and not catalog.placements.is_empty():
		ad_network = _adapter(ADMOB_PATH) as AdBackend
	if ad_network == null:
		ad_network = AdBackend.new()
	purchases = PurchaseService.new(
		billing, catalog, vault, PurchaseVerifier.from_settings(account)
	)
	ads = RewardedAdService.new(ad_network, catalog, vault)
	ads.account = account


func start() -> void:
	if catalog.is_empty():
		Log.info("store", "nothing to sell or show: purchases and ads stay off")
		return
	if not catalog.products.is_empty():
		purchases.start()
	ads.start()


func is_running() -> bool:
	return purchases != null


func _process(_delta: float) -> void:
	if purchases == null:
		return
	purchases.poll()
	ads.poll()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and purchases != null:
		purchases.on_resume()


## The adapter made by the static create() of the script at [param path]; null when there is
## no plugin (desktop, CI) or the script is missing.
static func _adapter(path: String) -> Object:
	var script := load(path) as GDScript
	if script == null:
		Log.error("store", "cannot load %s" % path)
		return null
	return script.call("create") as Object
