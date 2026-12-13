class_name AdMobBackend
extends AdBackend
## Google AdMob rewarded ads and the User Messaging Platform (consent) through the Poing Studios
## plugin (godot-admob-plugin 5.x, installed into addons/ for a store build; MONETIZATION.md).
## Its classes are found by name (PluginClass): without the plugin, or with one whose API
## differs, this backend is simply not available. Plugin objects (loaders, callbacks, ads) are
## kept referenced until they finish: a freed callback would never be called.

const CLASSES: Dictionary = {
	"MobileAds": ["initialize", "set_request_configuration"],
	"UserMessagingPlatform": ["load_consent_form", "show_privacy_options_form"],
	"ConsentInformation":
	["update", "get_consent_status", "get_privacy_options_requirement_status"],
	"ConsentRequestParameters": [],
	"RequestConfiguration": [],
	"RewardedAdLoader": ["load"],
	"RewardedAd": ["show", "destroy", "set_server_side_verification_options"],
	"RewardedAdLoadCallback": [],
	"FullScreenContentCallback": [],
	"OnUserEarnedRewardListener": [],
	"ServerSideVerificationOptions": [],
	"AdRequest": [],
}
## Ads no stronger than "teen": the game is a war game, the ads should not be more.
const MAX_RATING: String = "T"

var _classes: Dictionary[String, GDScript] = {}
var _consent: Object
var _ads: Dictionary[String, Object] = {}
## Plugin objects of loads and shows in progress, by placement.
var _keep: Dictionary[String, Array] = {}


## The backend, or null when the plugin is missing or not the expected version.
static func create() -> AdMobBackend:
	if OS.get_name() != "Android":
		return null
	var backend := AdMobBackend.new()
	for class_id: String in CLASSES:
		var script := PluginClass.find(class_id)
		var functions := PackedStringArray(CLASSES[class_id] as Array)
		if script == null:
			return null
		if not PluginClass.has_functions(script, functions):
			Log.error("ads", "the AdMob plugin's %s is not the expected one (5.x)" % class_id)
			return null
		backend.add_class(class_id, script)
	return backend


func add_class(class_id: String, script: GDScript) -> void:
	_classes[class_id] = script


func is_available() -> bool:
	return _classes.size() == CLASSES.size()


func describe() -> String:
	return "AdMob"


func gather_consent() -> void:
	_consent = _classes["UserMessagingPlatform"].get("consent_information")
	if _consent == null:
		_consent = _classes["ConsentInformation"].new()
	var request := PluginClass.make(_classes["ConsentRequestParameters"])
	if "tag_for_under_age_of_consent" in request:
		request.set("tag_for_under_age_of_consent", false)
	_consent.call("update", request, _on_consent_updated, _on_consent_error)


func initialize() -> void:
	var settings: GDScript = _classes["RequestConfiguration"]
	var configuration := PluginClass.make(settings)
	var rating: Variant = settings.get_script_constant_map().get("MAX_AD_CONTENT_RATING_T")
	if "max_ad_content_rating" in configuration:
		configuration.set("max_ad_content_rating", str(rating) if rating != null else MAX_RATING)
	_classes["MobileAds"].call("set_request_configuration", configuration)
	var listener_script := PluginClass.find("OnInitializationCompleteListener")
	var done := func(_status: Variant) -> void: initialized.emit()
	var listener := PluginClass.make(listener_script, {"on_initialization_complete": done})
	if listener != null:
		_classes["MobileAds"].call("initialize", listener)
	else:
		_classes["MobileAds"].call("initialize")
		initialized.emit.call_deferred()


func privacy_options_required() -> bool:
	if _consent == null:
		return false
	var required := PluginClass.enum_value(
		_classes["ConsentInformation"], "PrivacyOptionsRequirementStatus", "REQUIRED", 2
	)
	return DataConvert.to_int(_consent.call("get_privacy_options_requirement_status")) == required


func show_privacy_options() -> void:
	var done := func(error: Variant) -> void:
		if error != null:
			Log.warn("ads", "privacy options form: %s" % _error_text(error))
		_report_consent("")
	_classes["UserMessagingPlatform"].call("show_privacy_options_form", done)


func load_ad(placement: String, unit: String) -> void:
	var handlers := {
		"on_ad_loaded": _on_loaded.bind(placement),
		"on_ad_failed_to_load": _on_load_failed.bind(placement),
	}
	var callback := PluginClass.make(_classes["RewardedAdLoadCallback"], handlers)
	if callback == null:
		load_failed.emit(placement, -1, "the plugin's load callback differs")
		return
	var loader: Object = _classes["RewardedAdLoader"].new()
	_keep[placement] = [loader, callback]
	loader.call("load", unit, _classes["AdRequest"].new(), callback)


func is_loaded(placement: String) -> bool:
	return _ads.has(placement)


func set_verification(placement: String, user_id: String, custom_data: String) -> void:
	if not _ads.has(placement):
		return
	var options := PluginClass.make(
		_classes["ServerSideVerificationOptions"], {"user_id": user_id, "custom_data": custom_data}
	)
	if options != null:
		_ads[placement].call("set_server_side_verification_options", options)


func show_ad(placement: String) -> bool:
	if not _ads.has(placement):
		return false
	var screen := PluginClass.make(
		_classes["FullScreenContentCallback"],
		{
			"on_ad_showed_full_screen_content": func() -> void: shown.emit(placement),
			"on_ad_dismissed_full_screen_content": _on_dismissed.bind(placement),
			"on_ad_failed_to_show_full_screen_content": _on_show_failed.bind(placement),
		}
	)
	var reward := PluginClass.make(
		_classes["OnUserEarnedRewardListener"],
		{"on_user_earned_reward": _on_earned.bind(placement)}
	)
	if screen == null or reward == null:
		Log.error("ads", "the AdMob plugin's show callbacks are not the expected ones")
		return false
	var ad := _ads[placement]
	ad.set("full_screen_content_callback", screen)
	_keep[placement] = [ad, screen, reward]
	ad.call("show", reward)
	return true


func _on_consent_updated() -> void:
	var status := DataConvert.to_int(_consent.call("get_consent_status"))
	var required := PluginClass.enum_value(
		_classes["ConsentInformation"], "ConsentStatus", "REQUIRED", 2
	)
	var available := true
	if _consent.has_method("get_is_consent_form_available"):
		available = DataConvert.to_bool(_consent.call("get_is_consent_form_available"))
	if status != required or not available:
		_report_consent("")
		return
	_classes["UserMessagingPlatform"].call("load_consent_form", _on_form_loaded, _on_form_error)


func _on_consent_error(error: Variant) -> void:
	# The choice from an earlier session still holds: report what is known.
	_report_consent(_error_text(error))


func _on_form_loaded(form: Variant) -> void:
	if form is Object and (form as Object).has_method("show"):
		(form as Object).call("show", _on_form_dismissed)
	else:
		_report_consent("the consent form could not be shown")


func _on_form_dismissed(error: Variant) -> void:
	_report_consent(_error_text(error) if error != null else "")


func _on_form_error(error: Variant) -> void:
	_report_consent(_error_text(error))


## Google's canRequestAds(): consent obtained, or not needed where the player is.
func _report_consent(error: String) -> void:
	var script: GDScript = _classes["ConsentInformation"]
	var status := DataConvert.to_int(_consent.call("get_consent_status"))
	var obtained := PluginClass.enum_value(script, "ConsentStatus", "OBTAINED", 3)
	var not_required := PluginClass.enum_value(script, "ConsentStatus", "NOT_REQUIRED", 1)
	consent_finished.emit(status == obtained or status == not_required, error)


func _on_loaded(ad: Variant, placement: String) -> void:
	_keep.erase(placement)
	if ad is Object:
		_ads[placement] = ad
		loaded.emit(placement)
	else:
		load_failed.emit(placement, -1, "the plugin returned no ad")


func _on_load_failed(error: Variant, placement: String) -> void:
	_keep.erase(placement)
	load_failed.emit(placement, _error_code(error), _error_text(error))


func _on_show_failed(error: Variant, placement: String) -> void:
	_forget(placement)
	show_failed.emit(placement, _error_code(error), _error_text(error))


func _on_dismissed(placement: String) -> void:
	_forget(placement)
	dismissed.emit(placement)


func _on_earned(item: Variant, placement: String) -> void:
	var kind := ""
	var amount := 0
	if item is Object:
		kind = str((item as Object).get("type"))
		amount = DataConvert.to_int((item as Object).get("amount"))
	earned.emit(placement, kind, amount)


## An ad is shown once: it is destroyed after it closes, the next one is loaded anew.
func _forget(placement: String) -> void:
	if _ads.has(placement):
		_ads[placement].call("destroy")
		_ads.erase(placement)
	_keep.erase(placement)


static func _error_code(error: Variant) -> int:
	return DataConvert.to_int((error as Object).get("code"), -1) if error is Object else -1


static func _error_text(error: Variant) -> String:
	return str((error as Object).get("message")) if error is Object else str(error)
