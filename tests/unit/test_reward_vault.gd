extends TestCase
## RewardVault: what purchases and ads gave the player, granted exactly once, signed, and
## refused when the file was edited or an older copy was put back.

const DIR: String = "user://monetization-test"
const GEMS: Dictionary = {"kind": "currency", "id": "gems", "amount": 100}
const BANNERS: Dictionary = {"kind": "item", "id": "banners"}
const GRANTED: RewardVault.Claim = RewardVault.Claim.GRANTED
const DUPLICATE: RewardVault.Claim = RewardVault.Claim.DUPLICATE


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(file))


func _open() -> RewardVault:
	return RewardVault.open(DIR.path_join("rewards.json"), DIR.path_join("journal.json"))


static func _key(text: String) -> String:
	return text.sha256_text()


func test_grants_once_and_survives_a_restart() -> void:
	var vault := _open()
	assert_true(vault.trusted, "a missing file is a fresh, trusted vault")
	assert_eq(vault.claim(_key("a"), "purchase", "gems.small", GEMS, 100), GRANTED)
	assert_eq(vault.claim(_key("a"), "purchase", "gems.small", GEMS, 101), DUPLICATE)
	assert_eq(vault.claim(_key("b"), "purchase", "banner_pack", BANNERS, 102), GRANTED)
	assert_eq(vault.balance("gems"), 100)
	var again := _open()
	assert_true(again.trusted)
	assert_eq(again.balance("gems"), 100)
	assert_true(again.owns("banners"))
	assert_true(again.has_claim(_key("a")))
	assert_eq(again.claim(_key("a"), "purchase", "gems.small", GEMS, 103), DUPLICATE)


func test_refuses_bad_keys_and_grants() -> void:
	var vault := _open()
	assert_eq(vault.claim("short", "ad", "x", GEMS, 1), RewardVault.Claim.INVALID)
	var huge := {"kind": "currency", "id": "gems", "amount": RewardVault.MAX_AMOUNT + 1}
	assert_eq(vault.claim(_key("c"), "ad", "x", huge, 1), RewardVault.Claim.INVALID)
	var negative := {"kind": "currency", "id": "gems", "amount": -5}
	assert_eq(vault.claim(_key("d"), "ad", "x", negative, 1), RewardVault.Claim.INVALID)
	assert_eq(vault.claim(_key("e"), "", "x", GEMS, 1), RewardVault.Claim.INVALID)
	assert_eq(vault.balance("gems"), 0)


func test_edited_file_is_refused() -> void:
	var vault := _open()
	vault.claim(_key("a"), "purchase", "gems.small", GEMS, 1)
	var path := DIR.path_join("rewards.json")
	var text := FileAccess.get_file_as_string(path).replace("100", "999999")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	var edited := _open()
	assert_false(edited.trusted, "a changed number breaks the signature")
	assert_eq(edited.balance("gems"), 0, "nothing from an edited file is used")


func test_older_copy_put_back_is_untrusted() -> void:
	var vault := _open()
	vault.claim(_key("a"), "purchase", "gems.small", GEMS, 1)
	var path := DIR.path_join("rewards.json")
	var old_copy := FileAccess.get_file_as_string(path)
	vault.spend("gems", 60, "test")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(old_copy)
	file.close()
	var restored := _open()
	assert_false(restored.trusted, "spending cannot be undone by restoring a backup")


func test_spend_takes_only_what_is_there() -> void:
	var vault := _open()
	vault.claim(_key("a"), "purchase", "gems.small", GEMS, 1)
	assert_false(vault.spend("gems", 101, "too much"))
	assert_false(vault.spend("gems", 0, "nothing"))
	assert_true(vault.spend("gems", 40, "a banner"))
	assert_eq(vault.balance("gems"), 60)
	assert_eq(_open().balance("gems"), 60, "spending is saved")


func test_memory_edit_of_a_balance_is_noticed() -> void:
	var vault := _open()
	vault.claim(_key("a"), "purchase", "gems.small", GEMS, 1)
	assert_false(vault.tampered())
	var balances: Dictionary = vault.get("_balances")
	var guarded: GuardedInt = balances["gems"]
	guarded.set("_masked", 123456)
	assert_true(vault.tampered(), "a value changed behind the vault's back")


func test_counter_is_saved_with_the_reward() -> void:
	var vault := _open()
	var record := {"day": 3, "count": 1, "last": 50}
	var result := vault.claim(_key("a"), "ad", "daily", GEMS, 50, "ad.daily", record)
	assert_eq(result, GRANTED)
	assert_eq(_open().counter("ad.daily"), record)
	assert_eq(vault.set_counter("ad.other", {"count": 2}), OK)
	assert_eq(_open().counter("ad.other"), {"count": 2})
	assert_eq(_open().counter("ad.none"), {})
