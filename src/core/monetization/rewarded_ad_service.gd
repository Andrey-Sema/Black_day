class_name RewardedAdService
extends RefCounted
## Rewarded ads: the player chooses to watch an ad and gets a reward from the catalog.
## Order on Google Play: consent (UMP, GDPR) first, then the ad SDK, then ads are loaded.
## Without consent where it is needed nothing is requested (state BLOCKED).
## Reliability:
## - Every placement keeps one ad loaded; a failed load is retried with growing pauses.
## - A shown ad is destroyed after it closes and the next one is loaded at once.
## - An ad that never reports closing frees the service after SHOW_TIMEOUT_SECONDS.
## Protection:
## - The reward comes only from the network's "earned" event of the ad this service showed,
##   once per show, and its size comes from the catalog, never from the network.
## - Every show has a fresh random key: the reward is claimed in RewardVault under it (once),
##   and it is passed to AdMob as server-side verification data, so a server can confirm the
##   view through [member server_confirm] before anything is given.
## - Cooldown and daily limit are kept in the signed vault, written in the same file write as
##   the reward. A clock turned back does not reset them (the ad waits until the clock is
##   past the last reward again), and within a session a monotonic clock is used too.
## - While IntegrityGuard sees a cheat tool, or the vault was edited, no ad is offered.
## - Debug builds always use Google's test ad unit: real ads are never clicked by us.
## Logging: channel "ads"; a show appears by its key's first characters only.

## The service as a whole: OFF (no network or nothing to show), CONSENT (asking the player),
## STARTING (ad SDK starting), READY, BLOCKED (the player did not allow ads where needed).
signal state_changed(state: State)
## An ad for [param placement] is (or is no longer) ready to show.
signal availability_changed(placement: String, available: bool)
## The ad closed; [param watched]: the network reported it watched to the end.
signal finished(placement: String, watched: bool)
signal rewarded(placement: String, grant: Dictionary)
## A watched ad gave nothing ([param reason] is for the log and support, not the player).
signal refused(placement: String, reason: String)

enum State { OFF, CONSENT, STARTING, READY, BLOCKED }
enum Show {
	STARTED,
	NOT_READY,
	NO_CONSENT,
	COOLDOWN,
	DAILY_LIMIT,
	BUSY,
	UNKNOWN_PLACEMENT,
	UNTRUSTED,
	FAILED,
}

## Pauses before loading again after a failed load, one after another; the last repeats.
const RETRY_SECONDS: PackedFloat32Array = [5.0, 15.0, 60.0, 300.0, 900.0]
## An ad on screen with no "closed" event for this long no longer blocks the next one.
const SHOW_TIMEOUT_SECONDS: float = 180.0
const COUNTER_PREFIX: String = "ad."
const SECONDS_PER_DAY: int = 86400

var state: State = State.OFF
var backend: AdBackend
var catalog: MonetizationCatalog
var vault: RewardVault
## Sent to AdMob as the server-side verification user id (a hash, never personal data).
var account: String = ""
## Debug builds show Google's test ads only.
var use_test_ads: bool = OS.is_debug_build()
## Optional server confirmation of a view (AdMob server-side verification):
## func(placement: String, key: String, done: Callable) that later calls
## done.call(valid: bool, reason: String). Unset: the device decides.
var server_confirm: Callable
## func() -> bool: false while a cheat tool is seen (IntegrityGuard.is_clean).
var integrity_ok: Callable
## func() -> float: seconds, monotonic (tests drive it by hand).
var clock: Callable
## func() -> int: unix time (limits and claim records).
var wall_clock: Callable

var _initialized: bool = false
var _loading: Dictionary[String, bool] = {}
var _attempts: Dictionary[String, int] = {}
var _retry_at: Dictionary[String, float] = {}
var _missing_unit: Dictionary[String, bool] = {}
## Monotonic time of the last reward per placement in this session.
var _session_last: Dictionary[String, float] = {}
var _showing: String = ""
var _show_key: String = ""
var _show_until: float = 0.0
var _earned: bool = false


func _init(p_backend: AdBackend, p_catalog: MonetizationCatalog, p_vault: RewardVault) -> void:
	backend = p_backend
	catalog = p_catalog
	vault = p_vault
	integrity_ok = func() -> bool: return true
	clock = func() -> float: return Time.get_ticks_msec() / 1000.0
	wall_clock = func() -> int: return int(Time.get_unix_time_from_system())
	backend.consent_finished.connect(_on_consent)
	backend.initialized.connect(_on_initialized)
	backend.loaded.connect(_on_loaded)
	backend.load_failed.connect(_on_load_failed)
	backend.shown.connect(_on_shown)
	backend.show_failed.connect(_on_show_failed)
	backend.dismissed.connect(_on_dismissed)
	backend.earned.connect(_on_earned)


## Asks for consent and starts the ad SDK. Does nothing without placements or a network.
func start() -> void:
	if catalog.placements.is_empty():
		Log.info("ads", "no rewarded ad placements: ads stay off")
		return
	if not backend.is_available():
		Log.info("ads", "no ad network on this platform: ads stay off")
		return
	Log.info("ads", "starting with %s" % backend.describe())
	_set_state(State.CONSENT)
	backend.gather_consent()


## Call every frame (or often): retries loads and frees a stuck show.
func poll() -> void:
	var now := _now()
	for placement: String in _retry_at.keys():
		if now >= _retry_at[placement]:
			_retry_at.erase(placement)
			_load(placement)
	if not _showing.is_empty() and now >= _show_until:
		Log.warn("ads", "%s never reported closing; freeing it" % _showing)
		_end_show(false)


## Why [param placement] cannot be shown now, or STARTED when it can.
func check(placement: String) -> Show:
	var limit := _limit_problem(placement)
	var checks: Array = [
		[not catalog.placements.has(placement), Show.UNKNOWN_PLACEMENT],
		[state == State.BLOCKED, Show.NO_CONSENT],
		[state != State.READY, Show.NOT_READY],
		[not _showing.is_empty(), Show.BUSY],
		[not _clean(), Show.UNTRUSTED],
		[limit != Show.STARTED, limit],
		[not backend.is_loaded(placement), Show.NOT_READY],
	]
	for pair: Variant in checks:
		var entry: Array = pair
		if DataConvert.to_bool(entry[0]):
			var verdict := DataConvert.to_int(entry[1])
			return verdict as Show
	return Show.STARTED


func is_available(placement: String) -> bool:
	return check(placement) == Show.STARTED


## Rewards [param placement] can still give today (0 when its daily limit is reached).
func views_left_today(placement: String) -> int:
	var limit := DataConvert.to_int(catalog.placement(placement).get("daily_limit", 0))
	return maxi(limit - _views_today(placement), 0)


## Shows the ad of [param placement]; the outcome arrives as finished / rewarded / refused.
func show(placement: String) -> Show:
	var problem := check(placement)
	if problem != Show.STARTED:
		Log.info("ads", "%s not shown: %s" % [placement, Show.keys()[problem]])
		return problem
	_show_key = Crypto.new().generate_random_bytes(32).hex_encode()
	_showing = placement
	_earned = false
	_show_until = _now() + SHOW_TIMEOUT_SECONDS
	backend.set_verification(placement, account, _show_key)
	if not backend.show_ad(placement):
		Log.warn("ads", "%s could not be shown" % placement)
		_showing = ""
		_show_key = ""
		_load(placement)
		return Show.FAILED
	Log.info("ads", "showing %s #%s" % [placement, _show_key.left(10)])
	availability_changed.emit(placement, false)
	return Show.STARTED


## True when the law where the player is requires a way to change the ad consent; the game's
## settings then show a button that calls show_privacy_options().
func privacy_options_required() -> bool:
	return backend.privacy_options_required()


func show_privacy_options() -> void:
	backend.show_privacy_options()


func _on_consent(can_request: bool, error: String) -> void:
	if not error.is_empty():
		Log.warn("ads", "consent: %s" % error)
	if not can_request:
		Log.info("ads", "ads are not allowed by the player's consent")
		_set_state(State.BLOCKED)
		return
	if _initialized:
		_set_state(State.READY)
		_load_all()
		return
	_set_state(State.STARTING)
	backend.initialize()


func _on_initialized() -> void:
	_initialized = true
	if state != State.STARTING:
		return
	Log.info("ads", "ad network ready")
	_set_state(State.READY)
	_load_all()


func _load_all() -> void:
	for placement: String in catalog.placements:
		_load(placement)


func _load(placement: String) -> void:
	if state != State.READY or _loading.has(placement) or backend.is_loaded(placement):
		return
	var unit := _unit_of(placement)
	if unit.is_empty():
		if not _missing_unit.has(placement):
			_missing_unit[placement] = true
			Log.warn("ads", "%s has no ad unit for a release build: it stays off" % placement)
		return
	_loading[placement] = true
	backend.load_ad(placement, unit)


func _unit_of(placement: String) -> String:
	if use_test_ads:
		return AdBackend.TEST_UNIT_ANDROID
	return str(catalog.placement(placement).get("android_unit", ""))


func _on_loaded(placement: String) -> void:
	_loading.erase(placement)
	_attempts.erase(placement)
	Log.debug("ads", "%s loaded" % placement)
	availability_changed.emit(placement, true)


func _on_load_failed(placement: String, code: int, message: String) -> void:
	_loading.erase(placement)
	var attempt := DataConvert.to_int(_attempts.get(placement, 0))
	var pause := RETRY_SECONDS[mini(attempt, RETRY_SECONDS.size() - 1)]
	_attempts[placement] = attempt + 1
	_retry_at[placement] = _now() + pause
	Log.warn("ads", "%s failed to load (%d %s), again in %ds" % [placement, code, message, pause])


func _on_shown(placement: String) -> void:
	Log.debug("ads", "%s on screen" % placement)


func _on_show_failed(placement: String, code: int, message: String) -> void:
	if placement != _showing:
		return
	Log.warn("ads", "%s failed to show (%d %s)" % [placement, code, message])
	_end_show(false)


func _on_earned(placement: String, kind: String, amount: int) -> void:
	if placement != _showing or _earned:
		Log.warn("ads", "ignored a reward event for %s that no shown ad expects" % placement)
		return
	_earned = true
	Log.debug("ads", "%s earned (network: %d %s; the catalog decides)" % [placement, amount, kind])
	var key := _show_key
	if server_confirm.is_valid():
		server_confirm.call(placement, key, _on_confirmed.bind(placement, key))
	else:
		_reward(placement, key)


func _on_confirmed(valid: bool, reason: String, placement: String, key: String) -> void:
	if valid:
		_reward(placement, key)
	else:
		_refuse(placement, "server: %s" % reason)


func _reward(placement: String, key: String) -> void:
	if not _clean():
		_refuse(placement, "integrity")
		return
	var grant: Dictionary = catalog.placement(placement).get("grant", {})
	var now := _unix()
	var record := {"day": _day(now), "count": _views_today(placement) + 1, "last": now}
	var result := vault.claim(key, "ad", placement, grant, now, COUNTER_PREFIX + placement, record)
	if result == RewardVault.Claim.GRANTED:
		_session_last[placement] = _now()
		Log.info("ads", "%s #%s rewarded" % [placement, key.left(10)])
		rewarded.emit(placement, grant)
	elif result == RewardVault.Claim.DUPLICATE:
		Log.warn("ads", "%s #%s was already rewarded" % [placement, key.left(10)])
	elif result == RewardVault.Claim.WRITE_FAILED:
		Log.error("ads", "could not save the reward of %s" % placement)
		_refuse(placement, "write")
	else:
		_refuse(placement, "invalid grant")


func _refuse(placement: String, reason: String) -> void:
	Log.warn("ads", "%s gave nothing: %s" % [placement, reason])
	refused.emit(placement, reason)


func _on_dismissed(placement: String) -> void:
	if placement != _showing:
		return
	_end_show(_earned)


func _end_show(watched: bool) -> void:
	var placement := _showing
	_showing = ""
	_show_key = ""
	_earned = false
	finished.emit(placement, watched)
	_load(placement)


func _limit_problem(placement: String) -> Show:
	var rules := catalog.placement(placement)
	var cooldown := DataConvert.to_int(rules.get("cooldown_seconds", 0))
	var last := DataConvert.to_int(_counter(placement).get("last", 0))
	var now := _unix()
	var session_wait := (
		_session_last.has(placement) and (_now() - _session_last[placement] < cooldown)
	)
	if now < last or now < last + cooldown or session_wait:
		return Show.COOLDOWN
	if _views_today(placement) >= DataConvert.to_int(rules.get("daily_limit", 0)):
		return Show.DAILY_LIMIT
	return Show.STARTED


func _views_today(placement: String) -> int:
	var record := _counter(placement)
	if DataConvert.to_int(record.get("day", -1)) != _day(_unix()):
		return 0
	return DataConvert.to_int(record.get("count", 0))


func _counter(placement: String) -> Dictionary:
	return vault.counter(COUNTER_PREFIX + placement)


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


## UTC day number of [param unix].
static func _day(unix: int) -> int:
	return floori(unix / float(SECONDS_PER_DAY))
