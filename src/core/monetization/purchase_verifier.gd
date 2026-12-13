class_name PurchaseVerifier
extends RefCounted
## Checks a purchase on the device before anything is granted:
## - the purchase data is signed by Google Play: its RSA signature is checked against the
##   app's Play licensing key (Play Console > Monetization setup), so a purchase made up by
##   a patched store app (Lucky Patcher and the like) is refused;
## - the signed data says the same as the fields (package, product, token, account), so the
##   fields cannot be swapped under a genuine signature;
## - the package is this game's and the product is in the catalog.
## Without a key nothing passes: an unconfigured build grants nothing. A device check cannot
## stop everything (a rooted phone can patch this code too): the server check in
## MONETIZATION.md is the next layer, and PurchaseService takes it as [member
## PurchaseService.server_check].

enum Verdict { VALID, INVALID }

const KEY_SETTING: String = "black_day/store/play_public_key"
const PACKAGE_SETTING: String = "black_day/integrity/android_package"
## Purchase state in the signed JSON: 0 purchased, 4 pending (Play's purchase data format).
const JSON_PURCHASED: int = 0

## Why the last check failed (for the log).
var reason: String = ""
var package: String = ""
## SHA-256 of the install id, the obfuscated account id sent with every purchase.
var account: String = ""

var _key: CryptoKey


## A verifier from the project settings (the key and the package name).
static func from_settings(p_account: String) -> PurchaseVerifier:
	var verifier := PurchaseVerifier.new()
	verifier.package = str(ProjectSettings.get_setting(PACKAGE_SETTING, ""))
	verifier.account = p_account
	verifier.set_key(str(ProjectSettings.get_setting(KEY_SETTING, "")))
	return verifier


## Takes the Play licensing key as Play Console shows it (base64) or as PEM text.
func set_key(text: String) -> bool:
	_key = null
	var body := text.strip_edges()
	if body.is_empty():
		return false
	if not body.begins_with("-----BEGIN"):
		var lines := PackedStringArray()
		for i in range(0, body.length(), 64):
			lines.append(body.substr(i, 64))
		body = "-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----\n" % "\n".join(lines)
	var key := CryptoKey.new()
	if key.load_from_string(body, true) != OK:
		return false
	_key = key
	return true


func is_configured() -> bool:
	return _key != null


func check(purchase: PlayPurchase, product: Dictionary) -> Verdict:
	reason = _problem(purchase, product)
	return Verdict.VALID if reason.is_empty() else Verdict.INVALID


func _problem(purchase: PlayPurchase, product: Dictionary) -> String:
	if _key == null:
		return "no Play licensing key in %s" % KEY_SETTING
	if product.is_empty() or purchase.product_id().is_empty():
		return "not a product of this game"
	if not package.is_empty() and purchase.package != package:
		return "another package (%s)" % purchase.package
	if not _signed(purchase):
		return "the signature of the purchase data does not match"
	return _data_problem(purchase)


func _data_problem(purchase: PlayPurchase) -> String:
	var parsed: Variant = DataConvert.parse_json(purchase.original_json)
	if not parsed is Dictionary:
		return "unreadable purchase data"
	var data: Dictionary = parsed
	var products := PackedStringArray([str(data.get("productId", ""))])
	if data.get("productIds") is Array:
		products = PackedStringArray()
		for item: Variant in data["productIds"] as Array:
			products.append(str(item))
	var signed_account := str(data.get("obfuscatedAccountId", ""))
	var signed_state := DataConvert.to_int(data.get("purchaseState"), JSON_PURCHASED)
	var problems := {
		"package differs": str(data.get("packageName", "")) != purchase.package,
		"token differs": str(data.get("purchaseToken", "")) != purchase.token,
		"product differs": products != purchase.product_ids,
		"not purchased": signed_state != JSON_PURCHASED,
		"another account": not signed_account.is_empty() and signed_account != account,
	}
	for problem: String in problems:
		if DataConvert.to_bool(problems[problem]):
			return "signed data: %s" % problem
	return ""


## RSA (SHA1withRSA, as Play signs) over the exact purchase JSON text.
func _signed(purchase: PlayPurchase) -> bool:
	if purchase.original_json.is_empty() or purchase.signature.is_empty():
		return false
	var signature := Marshalls.base64_to_raw(purchase.signature)
	if signature.is_empty():
		return false
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA1)
	context.update(purchase.original_json.to_utf8_buffer())
	return Crypto.new().verify(HashingContext.HASH_SHA1, context.finish(), signature, _key)
