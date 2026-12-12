class_name ApkSignature
extends RefCounted
## Reads who signed an installed APK: the SHA-256 of the first certificate in its APK Signature
## Scheme v3 block (v2 when there is no v3). A repackaged game (a "mod APK" with cheats baked in)
## must be signed again with the modder's key, so its fingerprint differs from the release one.
## Only the signing block is read (seeks near the end of the file), never the whole APK.

const EOCD_MAGIC: int = 0x06054B50
const BLOCK_MAGIC: String = "APK Sig Block 42"
const V2_ID: int = 0x7109871A
const V3_ID: int = 0xF05368C0
const MAX_BLOCK_BYTES: int = 16 * 1024 * 1024
## End of central directory record: 22 bytes plus a comment of up to 65535.
const EOCD_SEARCH_BYTES: int = 65557


## Hex SHA-256 of the signing certificate, or "" when the file has no readable v2/v3 block.
static func fingerprint(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var block := _signing_block(file)
	if block.is_empty():
		return ""
	var v2 := ""
	var v3 := ""
	var at := 0
	while at + 12 <= block.size():
		var length := block.decode_u64(at)
		var id := block.decode_u32(at + 8)
		var end := at + 8 + length
		if length < 4 or end > block.size():
			return ""
		if id == V2_ID or id == V3_ID:
			var digest := _first_certificate(block.slice(at + 12, end))
			if id == V3_ID:
				v3 = digest
			else:
				v2 = digest
		at = end
	return v3 if not v3.is_empty() else v2


## The id-value pairs of the APK Signing Block (between its two size fields), or empty.
static func _signing_block(file: FileAccess) -> PackedByteArray:
	var directory := _directory_offset(file)
	if directory < 32:
		return PackedByteArray()
	file.seek(directory - 24)
	var block_size := file.get_64()
	var magic := file.get_buffer(16).get_string_from_ascii()
	if (
		magic != BLOCK_MAGIC
		or block_size < 24
		or block_size > MAX_BLOCK_BYTES
		or block_size + 8 > directory
	):
		return PackedByteArray()
	file.seek(directory - block_size - 8)
	if file.get_64() != block_size:
		return PackedByteArray()
	return file.get_buffer(block_size - 24)


## Where the central directory starts, from the end of central directory record; -1 if none.
static func _directory_offset(file: FileAccess) -> int:
	var size := file.get_length()
	if size < 22 + 32:
		return -1
	var tail_bytes := mini(size, EOCD_SEARCH_BYTES)
	file.seek(size - tail_bytes)
	var tail := file.get_buffer(tail_bytes)
	for i in range(tail_bytes - 22, -1, -1):
		if tail.decode_u32(i) == EOCD_MAGIC:
			var directory := tail.decode_u32(i + 16)
			return directory if directory <= size else -1
	return -1


## signers > first signer > signed data > (digests, certificates) > first certificate.
static func _first_certificate(value: PackedByteArray) -> String:
	var signers := _inner(value, 0)
	var signer := _inner(value, signers.x) if signers.x >= 0 else signers
	var signed := _inner(value, signer.x) if signer.x >= 0 else signer
	var digests := _inner(value, signed.x) if signed.x >= 0 else signed
	var certificates := _inner(value, digests.y) if digests.x >= 0 else digests
	var certificate := _inner(value, certificates.x) if certificates.x >= 0 else certificates
	if certificate.x < 0 or certificate.y <= certificate.x:
		return ""
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(value.slice(certificate.x, certificate.y))
	return context.finish().hex_encode()


## The span (start, end) of the length-prefixed item at [param at], or (-1, -1).
static func _inner(data: PackedByteArray, at: int) -> Vector2i:
	if at < 0 or at + 4 > data.size():
		return Vector2i(-1, -1)
	var start := at + 4
	var end := start + data.decode_u32(at)
	if end > data.size():
		return Vector2i(-1, -1)
	return Vector2i(start, end)
