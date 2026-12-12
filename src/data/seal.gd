class_name Seal
extends RefCounted
## Signs local files (campaign saves, story profiles, achievements, records) with
## HMAC-SHA256 so that hand edits are detected. The key ships inside the game, so this stops
## casual editing (a text editor or a checksum recalculator), not a determined reverse
## engineer: the economy ledger (CampaignState.audit) and replay-verified records
## (RecordBook) bound what even a forged file can claim.

## Changing the key invalidates every signed file: keep it stable between releases. It is kept
## as two masks whose XOR is the key, so a search of the game files for a readable key string
## finds nothing (the key value is the one of 0.25: old files stay valid).
const _MASK_A: PackedStringArray = [
	"c4a99a8c5263f19fb6b797ec7e1cc53645571fcda2a5cde661",
	"8725b0af72ec94de7a7d50724a8efb8301ed60ed6047f0882a",
]
const _MASK_B: PackedStringArray = [
	"a6c5fbef394e95fecf98e4891f70ea40747828ab91c6f48750",
	"e210d29d16d8a4e64c1c61117debc2e5318f53895526c7eb18",
]

static var _key: PackedByteArray


## Unmasks the key once, when the class loads (before any thread can sign).
static func _static_init() -> void:
	var a := "".join(_MASK_A).hex_decode()
	var b := "".join(_MASK_B).hex_decode()
	for i in a.size():
		a[i] = a[i] ^ b[i]
	_key = a


static func signature_of(payload: String) -> String:
	var crypto := Crypto.new()
	var digest := crypto.hmac_digest(HashingContext.HASH_SHA256, _key, payload.to_utf8_buffer())
	return digest.hex_encode()


## Constant-time comparison of [param signature] with the payload's signature.
static func verify(payload: String, signature: Variant) -> bool:
	if not signature is String:
		return false
	var expected := signature_of(payload)
	var given: String = signature
	if given.length() != expected.length():
		return false
	var difference := 0
	for i in expected.length():
		difference |= expected.unicode_at(i) ^ given.unicode_at(i)
	return difference == 0
