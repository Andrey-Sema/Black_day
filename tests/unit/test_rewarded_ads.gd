extends TestCase
## RewardedAdService against a stand-in ad network: consent first, one reward per watched
## ad from the catalog, view limits that survive a restart and a clock turned back.

const DIR: String = "user://monetization-test"
const ACCOUNT: String = "account-hash"
const PLACEMENT: String = "daily_coins"
const COOLDOWN: int = 60
const START_UNIX: int = 1700000000
const STARTED: RewardedAdService.Show = RewardedAdService.Show.STARTED

var network: FakeAdBackend
var service: RewardedAdService
var vault: RewardVault
var catalog: MonetizationCatalog
var now: float = 0.0
var unix: int = START_UNIX
var clean: bool = true
var rewards: Array[int] = []
var closed: Array[bool] = []
var refusals: Array[String] = []


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(file))
	catalog = MonetizationCatalog.parse(
		JSON.stringify(
			{
				"version": 1,
				"placements":
				[
					{
						"id": PLACEMENT,
						"grant": {"kind": "currency", "id": "coins", "amount": 50},
						"cooldown_seconds": COOLDOWN,
						"daily_limit": 2,
						"android_unit": "ca-app-pub-1234567890123456/1234567890",
					},
				],
			}
		)
	)
	assert_empty(catalog.errors)
	_build()


func _build() -> void:
	vault = RewardVault.open(DIR.path_join("rewards.json"), DIR.path_join("journal.json"))
	network = FakeAdBackend.new()
	service = RewardedAdService.new(network, catalog, vault)
	service.account = ACCOUNT
	service.use_test_ads = true
	service.clock = func() -> float: return now
	service.wall_clock = func() -> int: return unix
	service.integrity_ok = func() -> bool: return clean
	service.rewarded.connect(
		func(_placement: String, grant: Dictionary) -> void:
			rewards.append(DataConvert.to_int(grant["amount"]))
	)
	service.finished.connect(
		func(_placement: String, watched: bool) -> void: closed.append(watched)
	)
	service.refused.connect(func(_placement: String, why: String) -> void: refusals.append(why))


## Waits out the cooldown on both clocks.
func _wait_cooldown() -> void:
	now += COOLDOWN + 1
	unix += COOLDOWN + 1


func test_no_consent_no_ads() -> void:
	network.consent_allowed = false
	service.start()
	assert_eq(service.state, RewardedAdService.State.BLOCKED)
	assert_true(network.load_requests.is_empty(), "nothing is requested without consent")
	assert_eq(service.check(PLACEMENT), RewardedAdService.Show.NO_CONSENT)
	network.consent_allowed = true
	service.show_privacy_options()
	assert_eq(service.state, RewardedAdService.State.READY, "the player may change their mind")
	assert_true(service.is_available(PLACEMENT))


func test_watched_ad_gives_the_catalog_reward_once() -> void:
	service.start()
	assert_eq(network.units, PackedStringArray([AdBackend.TEST_UNIT_ANDROID]), "test ads")
	assert_eq(service.show(PLACEMENT), STARTED)
	assert_eq(network.verification.get("user_id"), ACCOUNT)
	var key := str(network.verification.get("custom_data"))
	assert_eq(key.length(), 64, "a fresh random key goes to server-side verification")
	network.earned.emit(PLACEMENT, "coins", 999)
	network.earned.emit(PLACEMENT, "coins", 999)
	network.dismissed.emit(PLACEMENT)
	assert_eq(rewards, [50] as Array[int], "once, and the catalog's amount, not the network's")
	assert_eq(vault.balance("coins"), 50)
	assert_true(vault.has_claim(key))
	assert_eq(closed, [true] as Array[bool])
	assert_eq(network.load_requests.size(), 2, "the next ad is loaded at once")


func test_skipped_ad_gives_nothing() -> void:
	service.start()
	service.show(PLACEMENT)
	network.dismissed.emit(PLACEMENT)
	assert_eq(vault.balance("coins"), 0)
	assert_eq(closed, [false] as Array[bool])
	network.earned.emit(PLACEMENT, "coins", 1)
	assert_eq(vault.balance("coins"), 0, "a late reward event for a closed ad is ignored")


func test_cooldown_and_daily_limit() -> void:
	service.start()
	service.show(PLACEMENT)
	network.watch(PLACEMENT)
	assert_eq(service.check(PLACEMENT), RewardedAdService.Show.COOLDOWN)
	_wait_cooldown()
	assert_eq(service.show(PLACEMENT), STARTED)
	network.watch(PLACEMENT)
	_wait_cooldown()
	assert_eq(service.check(PLACEMENT), RewardedAdService.Show.DAILY_LIMIT)
	assert_eq(service.views_left_today(PLACEMENT), 0)
	unix += 86400
	assert_eq(service.check(PLACEMENT), STARTED, "a new day")
	assert_eq(service.views_left_today(PLACEMENT), 2)


func test_limits_survive_a_restart_and_a_clock_turned_back() -> void:
	service.start()
	service.show(PLACEMENT)
	network.watch(PLACEMENT)
	_build()
	service.start()
	assert_eq(service.check(PLACEMENT), RewardedAdService.Show.COOLDOWN, "saved with the reward")
	unix -= 3600
	now += 3600
	assert_eq(service.check(PLACEMENT), RewardedAdService.Show.COOLDOWN, "clock turned back")
	unix += 3600 + COOLDOWN + 1
	assert_eq(service.check(PLACEMENT), STARTED)


func test_clock_moved_forward_does_not_skip_the_cooldown_in_a_session() -> void:
	service.start()
	service.show(PLACEMENT)
	network.watch(PLACEMENT)
	unix += 86400 * 2
	assert_eq(service.check(PLACEMENT), RewardedAdService.Show.COOLDOWN)
	now += COOLDOWN + 1
	assert_eq(service.check(PLACEMENT), STARTED)


func test_cheat_tool_or_edited_vault_blocks_ads() -> void:
	service.start()
	clean = false
	assert_eq(service.show(PLACEMENT), RewardedAdService.Show.UNTRUSTED)
	clean = true
	service.show(PLACEMENT)
	clean = false
	network.watch(PLACEMENT)
	assert_eq(vault.balance("coins"), 0, "a cheat tool started during the ad")
	assert_eq(refusals, ["integrity"] as Array[String])


func test_server_confirmation() -> void:
	var asked: Array[Callable] = []
	service.server_confirm = func(_placement: String, _key: String, done: Callable) -> void:
		asked.append(done)
	service.start()
	service.show(PLACEMENT)
	network.watch(PLACEMENT)
	assert_eq(vault.balance("coins"), 0, "waits for the server")
	asked[0].call(false, "no callback from AdMob")
	assert_eq(vault.balance("coins"), 0)
	_wait_cooldown()
	service.show(PLACEMENT)
	network.watch(PLACEMENT)
	asked[1].call(true, "")
	assert_eq(vault.balance("coins"), 50)


func test_failed_load_is_retried_later() -> void:
	network.auto_load = false
	service.start()
	assert_eq(network.load_requests.size(), 1)
	network.load_failed.emit(PLACEMENT, 3, "no fill")
	assert_eq(service.check(PLACEMENT), RewardedAdService.Show.NOT_READY)
	now += 4.0
	service.poll()
	assert_eq(network.load_requests.size(), 1, "waits before loading again")
	now += 2.0
	service.poll()
	assert_eq(network.load_requests.size(), 2)


func test_release_build_uses_the_catalog_unit_and_needs_one() -> void:
	service.use_test_ads = false
	service.start()
	assert_eq(network.units, PackedStringArray(["ca-app-pub-1234567890123456/1234567890"]))
	var empty := MonetizationCatalog.parse(
		'{"version": 1, "placements": [{"id": "x", "grant": {"kind": "currency", '
		+ '"id": "coins", "amount": 1}}]}'
	)
	var other := FakeAdBackend.new()
	var release := RewardedAdService.new(other, empty, vault)
	release.use_test_ads = false
	release.start()
	assert_true(other.load_requests.is_empty(), "no unit, no ad in a release build")


func test_stuck_ad_is_released() -> void:
	service.start()
	service.show(PLACEMENT)
	assert_eq(service.check(PLACEMENT), RewardedAdService.Show.BUSY)
	now += RewardedAdService.SHOW_TIMEOUT_SECONDS + 1.0
	service.poll()
	assert_eq(closed, [false] as Array[bool])


func test_hub_stays_off_with_an_empty_catalog() -> void:
	var hub := MonetizationHub.new()
	var store := FakeBillingBackend.new()
	var ads := FakeAdBackend.new()
	hub.setup(MonetizationCatalog.parse('{"version": 1}'), vault, ACCOUNT, store, ads)
	hub.start()
	assert_eq(store.starts, 0, "no connection to Play")
	assert_true(ads.load_requests.is_empty(), "no ad SDK")
	hub.free()
	var shop := MonetizationHub.new()
	shop.setup(catalog, vault, ACCOUNT, store, ads)
	shop.start()
	assert_eq(store.starts, 0, "no products: Play is not contacted for ads alone")
	assert_eq(ads.load_requests.size(), 1)
	shop.free()
