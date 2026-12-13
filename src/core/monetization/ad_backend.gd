class_name AdBackend
extends RefCounted
## The ad network RewardedAdService talks to. This base class is the network that is not there
## (desktop, a phone without the AdMob plugin): never available, does nothing. AdMobBackend
## talks to Google AdMob; tests use a fake from tests/.
## Order required by Google: consent first (UMP), then initialize the SDK, then load ads.

## The consent step ended; [param can_request] is true when ads may be requested now.
signal consent_finished(can_request: bool, error: String)
signal initialized
signal loaded(placement: String)
signal load_failed(placement: String, code: int, message: String)
signal shown(placement: String)
signal show_failed(placement: String, code: int, message: String)
signal dismissed(placement: String)
## The network says the player watched enough; [param amount] and [param kind] are the
## network's own reward settings, logged only (the catalog decides what is given).
signal earned(placement: String, kind: String, amount: int)

## AdMob's own test rewarded ad unit for Android: always safe to request, never paid.
const TEST_UNIT_ANDROID: String = "ca-app-pub-3940256099942544/5224354917"


func is_available() -> bool:
	return false


func describe() -> String:
	return "no ad network"


## Asks for consent where the law needs it (EEA, UK, Switzerland, some US states).
func gather_consent() -> void:
	consent_finished.emit(false, "no ad network")


func initialize() -> void:
	pass


## True when the player's region needs a way to change the consent choice later (the game must
## then show a "Privacy options" button that calls show_privacy_options()).
func privacy_options_required() -> bool:
	return false


func show_privacy_options() -> void:
	pass


func load_ad(_placement: String, _unit: String) -> void:
	pass


func is_loaded(_placement: String) -> bool:
	return false


## Server-side verification data for the next show of [param placement]: AdMob passes it to
## the reward callback URL, so a server can match the reward to this exact view.
func set_verification(_placement: String, _user_id: String, _custom_data: String) -> void:
	pass


## Shows a loaded ad; false when it could not start.
func show_ad(_placement: String) -> bool:
	return false
