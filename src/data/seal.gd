class_name Seal
extends RefCounted
## Signs local files (campaign saves, story profiles, achievements, records) with
## HMAC-SHA256 so that hand edits are detected. The key ships inside the game, so this stops
## casual editing (a text editor or a checksum recalculator), not a determined reverse
## engineer: the economy ledger (CampaignState.audit) and replay-verified records
## (RecordBook) bound what even a forged file can claim.

## Changing the key invalidates every signed file: keep it stable between releases.
const KEY: String = "black-day/seal/v1/7f3c9a1e5b2d4086a1c7e9f0b3d5a7c2"


static func signature_of(payload: String) -> String:
	var crypto := Crypto.new()
	var digest := crypto.hmac_digest(
		HashingContext.HASH_SHA256, KEY.to_utf8_buffer(), payload.to_utf8_buffer()
	)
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
