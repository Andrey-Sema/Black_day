extends TestCase
## Bug reports that leave the device (ReportBundle, ReportSender, ReportDialog): what goes in,
## how big a report may get and what waits in the outbox. No network: sending stays off without
## an https relay address, so nothing here reaches the internet.

const DIR: String = "user://report-test"


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR.path_join("logs"))
	DirAccess.make_dir_recursive_absolute("user://reports")


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _report() -> String:
	var path := "user://reports/report_unit_test.json"
	_write(path, JSON.stringify({"problems": ["manual"], "tick": 5, "log_tail": "tail"}))
	return path


func test_bundle_holds_report_logs_and_device_without_home_folder() -> void:
	var home := OS.get_environment("HOME")
	_write(DIR.path_join("logs/black_day_1.log"), "old session\n")
	_write(DIR.path_join("logs/black_day_2.log"), "opened %s/.local/share/godot\n" % home)
	_write(DIR.path_join("logs/notes.txt"), "not a log")
	var bundle := ReportBundle.build(_report(), DIR.path_join("logs"))
	assert_eq(bundle.get("schema"), ReportBundle.SCHEMA)
	assert_eq(bundle.get("summary"), "manual")
	var logs: Dictionary = bundle.get("logs", {})
	assert_eq(logs.size(), 2, "only .log files go")
	var report: Dictionary = bundle.get("report", {})
	assert_false(report.has("log_tail"), "the log tail is not sent twice")
	if home.length() > 3:
		assert_false(str(logs.get("black_day_2.log")).contains(home), "home folder scrubbed")
	var device: Dictionary = bundle.get("device", {})
	assert_eq(device.get("os"), OS.get_name())
	assert_eq(str(bundle.get("install")).length(), 32)
	assert_eq(bundle.get("install"), ReportBundle.install_id(), "one id per installation")
	assert_true(ReportBundle.build("user://reports/missing.json").is_empty())


func test_logs_are_cut_on_a_line_start() -> void:
	_write(DIR.path_join("logs/black_day_3.log"), "first line\nsecond line\nthird line\n")
	var logs := ReportBundle.read_logs(DIR.path_join("logs"), 1, 16)
	assert_eq(str(logs.get("black_day_3.log")), "third line\n")
	assert_true(ReportBundle.read_logs("user://no-such-folder", 5, 100).is_empty())


func test_scrub_hides_account_folders() -> void:
	var account := OS.get_environment("USER")
	if account.length() > 1:
		var text := ReportBundle.scrub("/home/%s/game and C:\\Users\\%s\\x" % [account, account])
		assert_false(text.contains("/" + account + "/"), text)
		assert_false(text.contains("\\" + account + "\\"), text)
	assert_eq(ReportBundle.scrub("tick 5"), "tick 5")


func test_pack_fits_the_limit_by_dropping_old_logs() -> void:
	var noise := PackedStringArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for _i in 6000:
		noise.append(str(rng.randi()))
	var text := " ".join(noise)  # digits that gzip cannot shrink much
	var bundle := {"schema": 1, "report": {}, "logs": {"a.log": text, "b.log": text, "c.log": text}}
	var full := ReportBundle.pack(bundle, 1 << 30)
	var limit := full.size() >> 1
	var packed := ReportBundle.pack(bundle, limit)
	assert_false(packed.is_empty(), "fits after dropping logs")
	assert_true(packed.size() <= limit)
	var raw := packed.decompress_dynamic(16 * 1024 * 1024, FileAccess.COMPRESSION_GZIP)
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	assert_true(parsed is Dictionary)
	if parsed is Dictionary:
		var data: Dictionary = parsed
		var logs: Dictionary = data.get("logs", {})
		assert_false(logs.has("a.log"), "the oldest log goes first")
		assert_true(logs.has("c.log"), "the newest log stays")
	assert_true(ReportBundle.pack(bundle, 10).is_empty(), "nothing fits ten bytes")
	assert_true(ReportBundle.pack({}).is_empty())


func test_sender_queue_outbox_and_answers() -> void:
	var sender := ReportSender.new()
	sender.outbox_path = DIR.path_join("outbox.json")
	var report := _report()
	sender.send(report)
	sender.send(report)
	assert_eq(sender.pending(), PackedStringArray([report]), "queued once; no relay, not sent")
	assert_eq(sender.take_notice(), "Sending report…")
	assert_eq(sender.notice, "")
	sender.send("user://reports/missing.json")
	assert_eq(sender.pending().size(), 1, "a missing file is not queued")
	var again := ReportSender.new()
	again.outbox_path = sender.outbox_path
	again.load_outbox()
	assert_eq(again.pending(), PackedStringArray([report]), "the outbox survives a restart")
	again.forget_stale(Time.get_unix_time_from_system() + 15 * 86400)
	assert_true(again.pending().is_empty(), "two weeks later the report is forgotten")
	sender.endpoint = "https://relay.invalid/report"
	sender._day = Time.get_date_string_from_system(true)
	sender._sent_today = ReportSender.DAILY_LIMIT
	sender.pump()
	assert_eq(sender.take_notice(), "Daily report limit reached: the report will be sent tomorrow")
	assert_eq(sender.pending().size(), 1, "the report still waits")
	sender.free()
	again.free()


func test_relay_answers() -> void:
	assert_eq(ReportSender.classify(HTTPRequest.RESULT_SUCCESS, 201), &"sent")
	assert_eq(ReportSender.classify(HTTPRequest.RESULT_SUCCESS, 429), &"later")
	assert_eq(ReportSender.classify(HTTPRequest.RESULT_SUCCESS, 503), &"later")
	assert_eq(ReportSender.classify(HTTPRequest.RESULT_SUCCESS, 413), &"refused")
	assert_eq(ReportSender.classify(HTTPRequest.RESULT_CANT_CONNECT, 0), &"later")
	assert_eq(ReportSender.classify(HTTPRequest.RESULT_TIMEOUT, 0), &"later")


func test_dialog_hands_the_report_to_the_outbox() -> void:
	var dialog := ReportDialog.new()
	tree.root.add_child(dialog)
	var report := _report()
	dialog.offer(report)
	assert_true(dialog.visible, "the dialog asks first")
	dialog.confirmed.emit()
	assert_true(Reports.pending().has(report), "Send queues the report")
	assert_false(Reports.is_configured(), "the test build has no relay")
	Reports._queue.clear()
	Reports.save_outbox()
	Reports.take_notice()
	dialog.queue_free()
	await frames(1)
