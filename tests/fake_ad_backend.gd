class_name FakeAdBackend
extends AdBackend
## An ad network stand-in for tests: consent, start and loading answer at once; showing an ad
## waits for the test to emit earned / dismissed. Never shipped (tests/ is not exported).

var consent_allowed: bool = true
var auto_load: bool = true
var load_requests: PackedStringArray = []
var units: PackedStringArray = []
var shown_ads: PackedStringArray = []
var verification: Dictionary = {}
var privacy_required: bool = false
var _loaded: Dictionary[String, bool] = {}


func is_available() -> bool:
	return true


func describe() -> String:
	return "fake ads"


func gather_consent() -> void:
	consent_finished.emit(consent_allowed, "")


func initialize() -> void:
	initialized.emit()


func privacy_options_required() -> bool:
	return privacy_required


func show_privacy_options() -> void:
	consent_finished.emit(consent_allowed, "")


func load_ad(placement: String, unit: String) -> void:
	load_requests.append(placement)
	units.append(unit)
	if auto_load:
		_loaded[placement] = true
		loaded.emit(placement)


func is_loaded(placement: String) -> bool:
	return _loaded.has(placement)


func set_verification(placement: String, user_id: String, custom_data: String) -> void:
	verification = {"placement": placement, "user_id": user_id, "custom_data": custom_data}


func show_ad(placement: String) -> bool:
	if not _loaded.has(placement):
		return false
	_loaded.erase(placement)
	shown_ads.append(placement)
	shown.emit(placement)
	return true


## The player watched to the end and closed the ad.
func watch(placement: String) -> void:
	earned.emit(placement, "coins", 999)
	dismissed.emit(placement)
