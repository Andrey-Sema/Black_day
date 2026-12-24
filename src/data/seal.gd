class_name Seal
extends RefCounted
## Signs local files (campaign saves, story profiles, achievements, records) with
## HMAC-SHA256 so that hand edits are detected. The key is in the native library
## (native/src/native_seal.cpp): scripts are read out of the game's package in a minute, a
## library has to be reverse engineered. The economy ledger (CampaignState.audit) and
## replay-verified records (RecordBook) bound what even a forged file can claim.

const CLASS: StringName = &"NativeSeal"
## Signs where there is no library (a developer's machine without a compiler): such files and
## those of the released game do not open each other.
const OPEN_KEY: String = "black-day-without-the-native-library"

static var _native: Object


## Before any thread can sign.
static func _static_init() -> void:
	if ClassDB.class_exists(CLASS):
		_native = ClassDB.instantiate(CLASS)


static func signature_of(payload: String) -> String:
	var bytes := payload.to_utf8_buffer()
	if _native != null:
		return str(_native.call(&"signature", bytes))
	return _open_signature(bytes)


static func _open_signature(bytes: PackedByteArray) -> String:
	var key := OPEN_KEY.to_utf8_buffer()
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key, bytes).hex_encode()


## Constant-time comparison of [param signature] with the payload's signature.
static func verify(payload: String, signature: Variant) -> bool:
	if not signature is String:
		return false
	var given: String = signature
	if _same(signature_of(payload), given):
		return true
	# The saves of the tests carry the open signature; "editor" is never true in a built game.
	return OS.has_feature("editor") and _same(_open_signature(payload.to_utf8_buffer()), given)


static func _same(expected: String, given: String) -> bool:
	if given.length() != expected.length():
		return false
	var difference := 0
	for i in expected.length():
		difference |= expected.unicode_at(i) ^ given.unicode_at(i)
	return difference == 0
