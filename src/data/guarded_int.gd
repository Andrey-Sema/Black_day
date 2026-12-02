class_name GuardedInt
extends RefCounted
## An integer kept out of plain sight in memory. Memory editors (Cheat Engine, GameGuardian)
## find a value by searching for the number on screen, then for it again after it changed, and
## rewrite the address left. Here the number is never stored as is: it is XOR-masked with a key
## that changes on every write, beside a second copy masked another way. Searching finds
## nothing, and an edit to either copy breaks the pair: [member tampered] turns true and the
## owner (CampaignState.check_integrity) marks the campaign unverified.
## The key comes from the object's id, not a random generator: the simulation stays
## deterministic, only the bytes in memory differ between runs.

## True once the two copies disagreed (a memory edit).
var tampered: bool = false
var _key: int = 0
var _masked: int = 0
var _check: int = 0


func _init(initial: int = 0) -> void:
	_key = _mix(get_instance_id())
	store(initial)


func value() -> int:
	var plain := _masked ^ _key
	if _check != ~plain ^ _mix(_key):
		tampered = true
	return plain


## Writes [param amount] under a new key, so even an unchanged sum moves in memory.
func store(amount: int) -> void:
	_key = _mix(_key + 1)
	_masked = amount ^ _key
	_check = ~amount ^ _mix(_key)


## Xorshift: a cheap, well spread step from one key to the next.
static func _mix(seed_value: int) -> int:
	var x := seed_value if seed_value != 0 else 0x5DEECE66D
	x ^= x << 13
	x ^= x >> 7
	x ^= x << 17
	return x
